import 'package:riverpod/riverpod.dart';

/// 字符串键值持久化接口：账号、凭证、MCP 配置、代理配置都经它读写。
///
/// 桌面 / 移动端由 SharedPreferences 实现（`SharedPreferencesKeyValueStore`），
/// 无 GUI 服务端由本地 JSON 文件实现（`JsonFileKeyValueStore`）。
/// 本文件不依赖 Flutter，服务端可直接引用。
abstract interface class KeyValueStore {
  String? getString(String key);

  Future<void> setString(String key, String value);

  Future<void> remove(String key);

  /// 重新从磁盘加载（其他进程 / 引擎写入后用）。
  Future<void> reload();
}

/// 全局键值存储；宿主启动时通过 `overrideWithValue` 注入实际实现。
final keyValueStoreProvider = Provider<KeyValueStore>((ref) {
  throw UnimplementedError(
    'keyValueStoreProvider 必须在启动时通过 overrideWithValue 注入',
  );
});
