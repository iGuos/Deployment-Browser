import 'dart:io';

import 'package:deployment/headless/headless_paths.dart';
import 'package:deployment/headless/headless_server.dart';
import 'package:deployment/headless/service_installer.dart';

const _usage = '''用法：
  deployment-server                 在前台启动服务（MCP 接口 + 管理 socket）
  deployment-server service ...     开机自启动：install / uninstall / status
  deployment-server --help

配置目录默认 ~/.config/deployment-browser，可用环境变量 DEPLOYMENT_CONFIG_DIR 修改。
服务启动后用 deployment-cli 连接管理（账号、MCP 令牌、监听端口）。''';

Future<void> main(List<String> args) async {
  final int code;
  if (args.isEmpty) {
    code = await runHeadlessServer(HeadlessPaths.fromEnvironment());
  } else if (args.first == 'service') {
    code = await HeadlessService.run(args.sublist(1));
  } else if (args.first == '--help' || args.first == '-h' || args.first == 'help') {
    stdout.writeln(_usage);
    code = 0;
  } else {
    stderr.writeln('不支持的参数「${args.join(' ')}」\n\n$_usage');
    code = 2;
  }
  await stdout.flush();
  exit(code);
}
