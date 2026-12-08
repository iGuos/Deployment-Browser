import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'key_value_store.dart';

/// 无 GUI 服务端的 [KeyValueStore]：整份键值存为一个 JSON 文件。
///
/// - 只有服务端进程写它（管理端通过 socket 让服务端改），内存里的 map 即为准；
/// - 写入先落临时文件再 rename，进程被杀也不会留下半份文件；
/// - POSIX 系统上文件权限收紧为 0600（其中有加密主密钥和凭证密文）。
class JsonFileKeyValueStore implements KeyValueStore {
  JsonFileKeyValueStore._(this.file, this._data);

  final File file;
  final Map<String, String> _data;
  Future<void> _writeTail = Future.value();

  /// 打开（不存在则视为空）。文件内容不是合法 JSON 对象时抛 [FormatException]，
  /// 不静默当空处理，避免下一次写入把原有账号覆盖掉。
  static Future<JsonFileKeyValueStore> open(File file) async {
    return JsonFileKeyValueStore._(file, await _load(file));
  }

  static Future<Map<String, String>> _load(File file) async {
    if (!await file.exists()) return <String, String>{};
    final raw = await file.readAsString();
    if (raw.trim().isEmpty) return <String, String>{};
    final decoded = jsonDecode(raw);
    if (decoded is! Map) {
      throw FormatException('配置文件不是 JSON 对象：${file.path}');
    }
    return {
      for (final e in decoded.entries)
        if (e.value is String) e.key.toString(): e.value as String,
    };
  }

  @override
  String? getString(String key) => _data[key];

  @override
  Future<void> setString(String key, String value) {
    _data[key] = value;
    return _flush();
  }

  @override
  Future<void> remove(String key) {
    if (_data.remove(key) == null) return Future.value();
    return _flush();
  }

  @override
  Future<void> reload() async {
    await _writeTail;
    final fresh = await _load(file);
    _data
      ..clear()
      ..addAll(fresh);
  }

  /// 串行写盘：并发的多次 set 按调用顺序依次落盘，最后一次写入的就是完整最新状态。
  Future<void> _flush() {
    final snapshot = const JsonEncoder.withIndent('  ').convert(_data);
    final next = _writeTail.then((_) => _writeAtomically(snapshot));
    _writeTail = next.catchError((Object _) {});
    return next;
  }

  Future<void> _writeAtomically(String content) async {
    await file.parent.create(recursive: true);
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(content, flush: true);
    await restrictToOwner(tmp.path);
    await tmp.rename(file.path);
  }
}

/// 把文件 / 目录权限收紧为仅属主可读写（POSIX：文件 0600、目录 0700）。
/// Windows 不支持 chmod，直接跳过。
Future<void> restrictToOwner(String path, {bool directory = false}) async {
  if (Platform.isWindows) return;
  final res = await Process.run('chmod', [directory ? '700' : '600', path]);
  if (res.exitCode != 0) {
    throw FileSystemException('无法修改权限：${res.stderr}'.trim(), path);
  }
}
