import 'package:shared_preferences/shared_preferences.dart';

import 'key_value_store.dart';

/// 桌面 / 移动 / Web 端的 [KeyValueStore]：直接落在 SharedPreferences，
/// 键名与改造前完全一致，已保存的账号和配置原样可读。
class SharedPreferencesKeyValueStore implements KeyValueStore {
  SharedPreferencesKeyValueStore(this._prefs);

  final SharedPreferences _prefs;

  @override
  String? getString(String key) => _prefs.getString(key);

  @override
  Future<void> setString(String key, String value) async {
    await _prefs.setString(key, value);
  }

  @override
  Future<void> remove(String key) async {
    await _prefs.remove(key);
  }

  @override
  Future<void> reload() => _prefs.reload();
}
