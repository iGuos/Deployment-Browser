import 'dart:io';

import 'package:deployment/headless/admin_cli.dart';

Future<void> main(List<String> args) async {
  final code = await runAdminCli(args);
  await stdout.flush();
  exit(code);
}
