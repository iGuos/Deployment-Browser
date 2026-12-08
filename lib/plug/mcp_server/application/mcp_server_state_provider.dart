import 'package:riverpod/riverpod.dart';

import '../../../core/storage/key_value_store.dart';
import '../core/mcp_server_config.dart';
import '../core/mcp_server_state_codec.dart';

/// 内嵌 MCP 服务器配置（持久化于 [keyValueStoreProvider]）。
///
/// 桌面端由应用内对话框修改，无 GUI 服务端由管理端指令修改；同一进程内
/// 写入即生效，无需跨窗口 reload 轮询。
class McpServerConfigController extends Notifier<McpServerConfig> {
  @override
  McpServerConfig build() {
    final prefs = ref.watch(keyValueStoreProvider);
    return McpServerStateCodec.decode(
      prefs.getString(McpServerStateCodec.preferenceKey),
    );
  }

  Future<void> persist(McpServerConfig value) async {
    final prefs = ref.read(keyValueStoreProvider);
    await prefs.setString(
      McpServerStateCodec.preferenceKey,
      McpServerStateCodec.encode(value),
    );
    state = value;
  }

  Future<void> update(
    McpServerConfig Function(McpServerConfig current) mutate,
  ) =>
      persist(mutate(state));
}

final mcpServerConfigProvider =
    NotifierProvider<McpServerConfigController, McpServerConfig>(
  McpServerConfigController.new,
);
