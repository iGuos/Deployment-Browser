import 'dart:io';

/// `deployment-server service install | uninstall | status`：
/// 把服务端注册成 systemd 服务，实现开机自启动、异常退出后自动重启。
abstract final class HeadlessService {
  static const name = 'deployment-browser';
  static const unitPath = '/etc/systemd/system/$name.service';

  static const usage = '''用法：
  sudo deployment-server service install [--user <用户>]   注册开机自启动并立即启动
  sudo deployment-server service uninstall                 停止并取消开机自启动
  deployment-server service status                         查看服务状态

install 默认以执行 sudo 的那个用户身份运行服务（配置在该用户的 ~/.config/deployment-browser），
--user 可指定其他用户。服务异常退出 5 秒后自动重启；日志用 journalctl -u $name -f 查看。''';

  static Future<int> run(List<String> args) async {
    if (args.isEmpty || args.first == 'help' || args.contains('--help') || args.contains('-h')) {
      stdout.writeln(usage);
      return args.isEmpty ? 2 : 0;
    }
    final sub = args.first;
    final rest = args.sublist(1);
    try {
      await _requireSystemd();
      switch (sub) {
        case 'install':
          return await _install(rest);
        case 'uninstall':
          return await _uninstall(rest);
        case 'status':
          return await _status(rest);
        default:
          stderr.writeln('未知的 service 指令「$sub」\n\n$usage');
          return 2;
      }
    } on _ServiceError catch (e) {
      stderr.writeln(e.message);
      return 1;
    }
  }

  static Future<int> _install(List<String> args) async {
    String? user;
    for (var i = 0; i < args.length; i++) {
      if (args[i] == '--user' && i + 1 < args.length) {
        user = args[++i];
      } else if (args[i].startsWith('--user=')) {
        user = args[i].substring('--user='.length);
      } else {
        throw _ServiceError('不支持的参数「${args[i]}」\n\n$usage');
      }
    }
    await _requireRoot('install');

    final exe = File(Platform.resolvedExecutable).absolute.path;
    final base = exe.split('/').last;
    if (base == 'dart' || base == 'dart.exe') {
      throw _ServiceError('请用编译好的 deployment-server 程序执行 service install（不要通过 dart run）。');
    }

    user ??= Platform.environment['SUDO_USER'];
    if (user == null || user.isEmpty) {
      throw _ServiceError('不知道以哪个用户运行服务：请用 sudo 执行，或用 --user <用户> 指定。');
    }
    final idRes = await Process.run('id', ['-u', user]);
    if (idRes.exitCode != 0) throw _ServiceError('系统里没有用户「$user」。');

    await File(unitPath).writeAsString(_unit(exe: exe, user: user));
    await _systemctl(['daemon-reload']);
    await _systemctl(['enable', name]);
    // restart：已安装过时也能换上新的程序文件。
    await _systemctl(['restart', name]);
    final active = await Process.run('systemctl', ['is-active', name]);
    final state = '${active.stdout}'.trim();

    stdout.writeln('已注册开机自启动：$unitPath');
    stdout.writeln('运行用户：$user；程序：$exe');
    if (state == 'active') {
      stdout.writeln('服务已启动。');
    } else {
      stdout.writeln('服务状态：$state，用 journalctl -u $name -n 50 查看原因。');
    }
    stdout.writeln('管理：以 $user 身份执行 deployment-cli；日志：journalctl -u $name -f');
    return state == 'active' ? 0 : 1;
  }

  static Future<int> _uninstall(List<String> args) async {
    if (args.isNotEmpty) throw _ServiceError('uninstall 不带参数\n\n$usage');
    await _requireRoot('uninstall');
    if (!await File(unitPath).exists()) {
      stdout.writeln('没有注册开机自启动，无需取消。');
      return 0;
    }
    await _systemctl(['disable', '--now', name]);
    await File(unitPath).delete();
    await _systemctl(['daemon-reload']);
    stdout.writeln('已停止服务并取消开机自启动（配置文件保留不动）。');
    return 0;
  }

  static Future<int> _status(List<String> args) async {
    if (args.isNotEmpty) throw _ServiceError('status 不带参数\n\n$usage');
    if (!await File(unitPath).exists()) {
      stdout.writeln('没有注册开机自启动。用 sudo deployment-server service install 注册。');
      return 0;
    }
    final res = await Process.run('systemctl', ['status', name, '--no-pager']);
    stdout.write(res.stdout);
    stderr.write(res.stderr);
    // systemctl status 对未运行的服务返回 3，属于正常查询结果；其余非 0 是查询本身失败。
    return res.exitCode == 3 ? 0 : res.exitCode;
  }

  static String _unit({required String exe, required String user}) {
    final execStart = exe.contains(' ') ? '"$exe"' : exe;
    return '''[Unit]
Description=Deployment Browser 无 GUI 服务（MCP 接口）
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=$user
ExecStart=$execStart
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
''';
  }

  static Future<void> _requireSystemd() async {
    if (!Platform.isLinux) {
      throw _ServiceError('开机自启动目前只支持 Linux（systemd）。');
    }
    if (!await Directory('/run/systemd/system').exists()) {
      throw _ServiceError('这台机器没有在用 systemd，无法注册开机自启动。');
    }
  }

  static Future<void> _requireRoot(String sub) async {
    final res = await Process.run('id', ['-u']);
    if ('${res.stdout}'.trim() != '0') {
      throw _ServiceError('需要 root 权限，请执行：sudo deployment-server service $sub');
    }
  }

  static Future<void> _systemctl(List<String> args) async {
    final res = await Process.run('systemctl', args);
    if (res.exitCode != 0) {
      throw _ServiceError('systemctl ${args.join(' ')} 失败：${'${res.stderr}'.trim()}');
    }
  }
}

class _ServiceError implements Exception {
  _ServiceError(this.message);

  final String message;
}
