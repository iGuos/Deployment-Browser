import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'admin_commands.dart';
import 'admin_protocol.dart';
import 'headless_paths.dart';

/// deployment-cli 的退出码。
abstract final class CliExit {
  static const ok = 0;
  static const commandFailed = 1;
  static const usage = 2;
  static const cannotConnect = 3;
  static const interrupted = 130;
}

const _cliUsage = '''用法：
  deployment-cli [-s <socket>]              连上服务端，进入交互模式
  deployment-cli [-s <socket>] <指令> ...    执行一条指令后退出
  deployment-cli help [指令]                 查看指令用法（不需要连接服务端）

-s, --socket  服务端管理 socket，默认 ~/.config/deployment-browser/admin.sock
              （环境变量 DEPLOYMENT_CONFIG_DIR 可改配置目录）''';

/// 一条到服务端的管理连接。
class AdminClient {
  AdminClient._(this._socket)
      : _responses = StreamIterator(
          utf8.decoder.bind(_socket).transform(const LineSplitter()),
        );

  final Socket _socket;
  final StreamIterator<String> _responses;
  var _nextId = 1;

  static Future<AdminClient> connect(String socketPath) async {
    final socket = await Socket.connect(
      InternetAddress(socketPath, type: InternetAddressType.unix),
      0,
      timeout: const Duration(seconds: 3),
    );
    return AdminClient._(socket);
  }

  /// 发一条指令并等它的响应；连接断开时抛 [SocketException]。
  Future<({bool ok, String output})> send(String cmd, Map<String, Object> args) async {
    final id = _nextId++;
    _socket.writeln(AdminWire.request(id, cmd, args));
    await _socket.flush();
    if (!await _responses.moveNext()) {
      throw const SocketException('服务端断开了连接');
    }
    final res = jsonDecode(_responses.current) as Map<String, dynamic>;
    return (ok: res['ok'] == true, output: (res['output'] as String?) ?? '');
  }

  Future<void> close() async {
    await _responses.cancel();
    _socket.destroy();
  }
}

/// 逐行读标准输入（异步读，Ctrl+C 的处理不会被阻塞）。
class _Input {
  _Input() : _lines = StreamIterator(utf8.decoder.bind(stdin).transform(const LineSplitter()));

  final StreamIterator<String> _lines;

  /// 读一行；输入结束（Ctrl+D / 管道读完）返回 null。
  Future<String?> readLine() async => await _lines.moveNext() ? _lines.current : null;

  /// 读一行不回显的输入（终端里关闭回显）。
  Future<String?> readSecret(String prompt) async {
    if (!stdin.hasTerminal) return readLine();
    stdout.write(prompt);
    stdin.echoMode = false;
    try {
      return await readLine();
    } finally {
      stdin.echoMode = true;
      stdout.writeln();
    }
  }
}

Future<int> runAdminCli(List<String> argv) async {
  String? socketPath;
  final rest = <String>[];
  for (var i = 0; i < argv.length; i++) {
    final a = argv[i];
    if (rest.isEmpty && (a == '-s' || a == '--socket')) {
      if (i + 1 >= argv.length) {
        stderr.writeln('$a 缺少 socket 路径\n\n$_cliUsage');
        return CliExit.usage;
      }
      socketPath = argv[++i];
    } else if (rest.isEmpty && a.startsWith('--socket=')) {
      socketPath = a.substring('--socket='.length);
    } else if (rest.isEmpty && (a == '-h' || a == '--help')) {
      stdout.writeln('$_cliUsage\n\n${adminHelpOverview()}');
      return CliExit.ok;
    } else {
      rest.add(a);
    }
  }

  final input = _Input();
  // Ctrl+C：恢复终端回显后退出（输入密码时按下也不会让终端一直不回显）。
  final sigint = ProcessSignal.sigint.watch().listen((_) {
    if (stdin.hasTerminal) stdin.echoMode = true;
    stdout.writeln();
    exit(CliExit.interrupted);
  });
  try {
    if (rest.isNotEmpty) {
      return await _runOnce(rest, socketPath, input);
    }
    return await _runInteractive(socketPath, input);
  } finally {
    await sigint.cancel();
  }
}

String _resolveSocket(String? explicit) =>
    explicit ?? HeadlessPaths.fromEnvironment().socketPath;

Future<AdminClient?> _connect(String? explicit) async {
  final path = _resolveSocket(explicit);
  try {
    return await AdminClient.connect(path);
  } on SocketException {
    stderr.writeln(
      '连不上 deployment-server（$path）。\n'
      '请确认服务已启动，且当前用户就是运行服务的用户（或用 -s 指定 socket）。',
    );
    return null;
  }
}

Future<int> _runOnce(List<String> tokens, String? socketPath, _Input input) async {
  final ParsedCommand cmd;
  try {
    cmd = parseAdminCommand(tokens);
  } on CommandParseException catch (e) {
    stderr.writeln(_parseErrorText(e));
    return CliExit.usage;
  }
  if (cmd.spec.local) {
    if (cmd.spec.name == AdminCmd.help) stdout.writeln(_helpText(cmd));
    return CliExit.ok;
  }
  final client = await _connect(socketPath);
  if (client == null) return CliExit.cannotConnect;
  try {
    return await _execute(client, cmd, input);
  } on SocketException catch (e) {
    stderr.writeln('与服务端的连接断开了：${e.message}');
    return CliExit.cannotConnect;
  } finally {
    await client.close();
  }
}

Future<int> _runInteractive(String? socketPath, _Input input) async {
  final client = await _connect(socketPath);
  if (client == null) return CliExit.cannotConnect;
  final tty = stdin.hasTerminal;
  if (tty) {
    stdout.writeln('已连接 deployment-server（${_resolveSocket(socketPath)}）');
    stdout.writeln('输入 help 查看全部指令，exit 退出。');
  }
  var last = CliExit.ok;
  try {
    while (true) {
      if (tty) stdout.write('deployment> ');
      final line = await input.readLine();
      if (line == null) {
        if (tty) stdout.writeln();
        break;
      }
      final List<String> tokens;
      try {
        tokens = tokenizeCommandLine(line);
      } on CommandParseException catch (e) {
        stderr.writeln(e.message);
        last = CliExit.usage;
        continue;
      }
      if (tokens.isEmpty) continue;
      final ParsedCommand cmd;
      try {
        cmd = parseAdminCommand(tokens);
      } on CommandParseException catch (e) {
        stderr.writeln(_parseErrorText(e));
        last = CliExit.usage;
        continue;
      }
      if (cmd.spec.name == AdminCmd.exit) break;
      if (cmd.spec.name == AdminCmd.help) {
        stdout.writeln(_helpText(cmd));
        continue;
      }
      last = await _execute(client, cmd, input);
    }
  } on SocketException catch (e) {
    stderr.writeln('与服务端的连接断开了：${e.message}');
    return CliExit.cannotConnect;
  } finally {
    await client.close();
  }
  return last;
}

/// 补齐需要在本机读取的内容（隐藏输入的凭证、导入文件），发给服务端执行并打印结果。
Future<int> _execute(AdminClient client, ParsedCommand cmd, _Input input) async {
  final args = cmd.toWireArgs();
  switch (cmd.spec.name) {
    case AdminCmd.accountAdd:
      final label = args['password'] == true ? '密码' : 'API Token';
      final secret = (await input.readSecret('$label：'))?.trim() ?? '';
      if (secret.isEmpty) {
        stderr.writeln('没有输入 $label，已取消');
        return CliExit.usage;
      }
      args['secret'] = secret;
    case AdminCmd.accountImport:
      final path = _expandHome(args['文件']! as String);
      final String content;
      try {
        content = await File(path).readAsString();
      } on FileSystemException catch (e) {
        stderr.writeln('读不了文件 $path：${e.osError?.message ?? e.message}');
        return CliExit.commandFailed;
      }
      args['content'] = content;
      if (content.trimLeft().startsWith('dep:bulk:v2:')) {
        final pwd = (await input.readSecret('导出密码：'))?.trim() ?? '';
        if (pwd.isEmpty) {
          stderr.writeln('这个文件导出时设了密码，没有输入密码，已取消');
          return CliExit.usage;
        }
        args['import-password'] = pwd;
      }
  }
  final res = await client.send(cmd.spec.name, args);
  if (res.ok) {
    if (res.output.isNotEmpty) stdout.writeln(res.output);
    return CliExit.ok;
  }
  stderr.writeln(res.output);
  return CliExit.commandFailed;
}

String _helpText(ParsedCommand cmd) {
  final q = cmd.args['指令'];
  return q == null ? adminHelpOverview() : adminHelpFor(q);
}

String _parseErrorText(CommandParseException e) {
  final spec = e.spec;
  return spec == null ? e.message : '${e.message}\n\n${adminCommandUsage(spec)}';
}

String _expandHome(String path) {
  if (path == '~' || path.startsWith('~/')) {
    final home = Platform.environment['HOME'] ?? '';
    return '$home${path.substring(1)}';
  }
  return path;
}
