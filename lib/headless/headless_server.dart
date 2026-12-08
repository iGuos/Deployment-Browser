import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:riverpod/riverpod.dart';

import '../core/storage/json_file_key_value_store.dart';
import '../core/storage/key_value_store.dart';
import '../plug/mcp_server/application/mcp_server_binding.dart';
import '../plug/mcp_server/application/mcp_server_log_provider.dart';
import '../plug/mcp_server/application/mcp_server_state_provider.dart';
import 'admin_executor.dart';
import 'admin_protocol.dart';
import 'headless_paths.dart';

/// 服务端日志：带时间戳打到标准输出（systemd 下进 journal）。
void headlessLog(String message) {
  final t = DateTime.now();
  String two(int n) => n.toString().padLeft(2, '0');
  stdout.writeln(
    '${t.year}-${two(t.month)}-${two(t.day)} '
    '${two(t.hour)}:${two(t.minute)}:${two(t.second)}  $message',
  );
}

/// MCP 的运行日志除了留在内存环形缓冲，也同步打到标准输出。
class _StdoutMcpLogNotifier extends McpServerLogNotifier {
  @override
  void add(String line) {
    if (line.trim().isNotEmpty) headlessLog(line.trim());
    super.add(line);
  }
}

/// 启动无 GUI 服务端：加载配置、按配置开启 MCP、在 [HeadlessPaths.socketPath]
/// 上接受管理端连接，直到收到 SIGINT / SIGTERM。返回进程退出码。
Future<int> runHeadlessServer(HeadlessPaths paths) async {
  if (Platform.isWindows) {
    stderr.writeln('deployment-server 暂不支持 Windows（管理端依赖 Unix socket）。');
    return 1;
  }

  final dir = Directory(paths.configDir);
  try {
    await dir.create(recursive: true);
    await restrictToOwner(dir.path, directory: true);
  } on FileSystemException catch (e) {
    stderr.writeln('配置目录 ${paths.configDir} 无法创建或设为仅本人可访问：${e.message}');
    stderr.writeln('请换一个属于当前用户的目录（环境变量 ${HeadlessPaths.configDirEnv}）。');
    return 1;
  }

  final JsonFileKeyValueStore store;
  try {
    store = await JsonFileKeyValueStore.open(paths.storeFile);
  } on FormatException catch (e) {
    stderr.writeln('配置文件读取失败：${e.message}');
    stderr.writeln('请检查或移走 ${paths.storeFile.path} 后再启动。');
    return 1;
  }

  final ServerSocket admin;
  try {
    admin = await _bindAdminSocket(paths.socketPath);
  } on _AlreadyRunning {
    stderr.writeln('已有 deployment-server 在使用 ${paths.configDir}，不能重复启动。');
    return 1;
  }

  final container = ProviderContainer(
    overrides: [
      keyValueStoreProvider.overrideWithValue(store),
      mcpServerLogProvider.overrideWith(_StdoutMcpLogNotifier.new),
    ],
  );
  final executor = HeadlessAdminExecutor(
    container: container,
    paths: paths,
    log: headlessLog,
  );

  headlessLog('deployment-server 已启动（pid $pid）');
  headlessLog('配置目录：${paths.configDir}');
  headlessLog('管理端：deployment-cli（socket ${paths.socketPath}）');
  final mcp = container.read(mcpServerConfigProvider);
  if (!mcp.shouldRun) {
    headlessLog('MCP 接口未开启，用 deployment-cli 执行 mcp set port <端口> 和 mcp enable 开启');
  }
  // 挂载 MCP 生命周期：按配置监听，配置变化时自动重新监听。
  container.read(mcpServerBindingProvider);

  admin.listen(
    (client) => unawaited(_serveClient(client, executor)),
    onError: (Object e) => headlessLog('管理端连接出错：$e'),
  );

  final stop = Completer<String>();
  final subs = [
    ProcessSignal.sigint.watch().listen((_) {
      if (!stop.isCompleted) stop.complete('SIGINT');
    }),
    ProcessSignal.sigterm.watch().listen((_) {
      if (!stop.isCompleted) stop.complete('SIGTERM');
    }),
  ];
  final signal = await stop.future;
  headlessLog('收到 $signal，正在退出');
  for (final s in subs) {
    await s.cancel();
  }
  await admin.close();
  await _deleteIfExists(paths.socketPath);
  // MCP 的监听端口随进程退出由系统回收。
  container.dispose();
  return 0;
}

class _AlreadyRunning implements Exception {}

/// 绑定管理 socket。残留的 socket 文件（上次异常退出）先确认没人在用再删掉。
Future<ServerSocket> _bindAdminSocket(String path) async {
  final address = InternetAddress(path, type: InternetAddressType.unix);
  if (await FileSystemEntity.type(path, followLinks: false) != FileSystemEntityType.notFound) {
    try {
      final probe = await Socket.connect(address, 0, timeout: const Duration(seconds: 1));
      probe.destroy();
      throw _AlreadyRunning();
    } on SocketException {
      await File(path).delete();
    }
  }
  final server = await ServerSocket.bind(address, 0);
  // 目录已是 0700，这里再收紧 socket 本身。
  await restrictToOwner(path);
  return server;
}

Future<void> _deleteIfExists(String path) async {
  try {
    await File(path).delete();
  } on FileSystemException {
    // 已不存在。
  }
}

/// 一条管理端连接：逐行读请求，按顺序执行并回一行响应。
Future<void> _serveClient(Socket client, HeadlessAdminExecutor executor) async {
  try {
    final lines = utf8.decoder.bind(client).transform(const LineSplitter());
    await for (final line in lines) {
      if (line.trim().isEmpty) continue;
      client.writeln(await _handleLine(line, executor));
      await client.flush();
    }
  } catch (e) {
    headlessLog('管理端连接异常断开：$e');
  } finally {
    client.destroy();
  }
}

Future<String> _handleLine(String line, HeadlessAdminExecutor executor) async {
  Object? id;
  try {
    final req = jsonDecode(line);
    if (req is! Map) throw const FormatException();
    id = req['id'];
    final cmd = req['cmd'];
    final args = req['args'];
    if (cmd is! String) throw const FormatException();
    final result = await executor.execute(
      cmd,
      args is Map ? Map<String, dynamic>.from(args) : <String, dynamic>{},
    );
    return AdminWire.response(id, ok: true, output: result.output, data: result.data);
  } on FormatException {
    return AdminWire.response(id, ok: false, output: '请求格式不对（管理端和服务端版本不一致？）');
  } on AdminCommandError catch (e) {
    return AdminWire.response(id, ok: false, output: e.message);
  } catch (e, st) {
    headlessLog('执行管理指令出错：$e\n$st');
    return AdminWire.response(id, ok: false, output: '执行失败：$e');
  }
}
