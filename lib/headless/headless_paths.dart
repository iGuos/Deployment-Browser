import 'dart:io';

/// 无 GUI 版的配置目录与文件位置。
///
/// 默认 `~/.config/deployment-browser`，环境变量 `DEPLOYMENT_CONFIG_DIR` 可整体改到别处。
/// 不跟随 `XDG_CONFIG_HOME`：systemd 服务和登录 shell 的 XDG 设置常常不同，
/// 跟随会让服务端和管理端各找各的目录。
class HeadlessPaths {
  HeadlessPaths(this.configDir);

  /// 按环境变量解析默认目录。
  factory HeadlessPaths.fromEnvironment([Map<String, String>? env]) {
    final e = env ?? Platform.environment;
    final explicit = e[configDirEnv]?.trim() ?? '';
    if (explicit.isNotEmpty) return HeadlessPaths(explicit);
    final home = e['HOME']?.trim() ?? '';
    if (home.isEmpty) {
      throw StateError('找不到用户目录（HOME 未设置），请用 $configDirEnv 指定配置目录');
    }
    return HeadlessPaths('$home/.config/$dirName');
  }

  static const configDirEnv = 'DEPLOYMENT_CONFIG_DIR';
  static const dirName = 'deployment-browser';

  final String configDir;

  /// 账号、加密凭证、MCP 配置都在这一个文件里。
  File get storeFile => File('$configDir/config.json');

  /// 管理端连接用的 Unix socket。
  String get socketPath => '$configDir/admin.sock';
}
