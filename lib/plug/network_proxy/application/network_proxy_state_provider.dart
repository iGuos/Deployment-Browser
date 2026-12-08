import 'package:riverpod/riverpod.dart';

import '../../../core/storage/key_value_store.dart';
import '../network_proxy.dart';

class NetworkProxyStateController extends Notifier<NetworkProxyState> {
  @override
  NetworkProxyState build() {
    final prefs = ref.watch(keyValueStoreProvider);
    return _read(prefs);
  }

  NetworkProxyState _read(KeyValueStore prefs) {
    return NetworkProxyStateCodec.decode(
      prefs.getString(NetworkProxyStateCodec.preferenceKey),
    );
  }

  Future<void> persist(NetworkProxyState value) async {
    final prefs = ref.read(keyValueStoreProvider);
    await prefs.setString(
      NetworkProxyStateCodec.preferenceKey,
      NetworkProxyStateCodec.encode(value),
    );
    state = value;
  }

  /// 从磁盘重新加载（例如独立代理窗口写入后，主进程回到前台时）。
  ///
  /// 多进程/多引擎下各进程自有存储内存缓存，必须先 [KeyValueStore.reload]
  /// 才能读到其它窗口写入的键。
  Future<void> reloadFromDisk() async {
    final prefs = ref.read(keyValueStoreProvider);
    await prefs.reload();
    final next = _read(prefs);
    if (NetworkProxyStateCodec.encode(next) ==
        NetworkProxyStateCodec.encode(state)) {
      return;
    }
    state = next;
  }
}

final networkProxyStateProvider =
    NotifierProvider<NetworkProxyStateController, NetworkProxyState>(
      NetworkProxyStateController.new,
    );
