import 'dart:async';
import 'dart:io';

import 'package:riverpod/riverpod.dart';

import '../core/http/jenkins_http_client.dart';
import '../features/jenkins/data/jenkins_repository.dart';
import '../features/jenkins/domain/jenkins_tree_transform.dart';
import '../features/settings/data/jenkins_accounts_bulk_export.dart';
import '../features/settings/data/jenkins_accounts_repository.dart';
import '../features/settings/domain/jenkins_account.dart';
import '../features/settings/domain/jenkins_config.dart';
import '../plug/mcp_server/application/mcp_server_state_provider.dart';
import '../plug/mcp_server/application/mcp_server_status_provider.dart';
import '../plug/mcp_server/core/mcp_server_config.dart';
import '../plug/mcp_server/core/mcp_token.dart';
import 'admin_commands.dart';
import 'admin_protocol.dart';
import 'headless_paths.dart';

/// 服务端执行管理指令：读写与桌面端同一套 Provider（账号、MCP 配置），
/// 改动立即生效（MCP 绑定监听配置变化自动重新监听）。
class HeadlessAdminExecutor {
  HeadlessAdminExecutor({
    required this.container,
    required this.paths,
    required this.log,
  }) : _startedAt = DateTime.now();

  final ProviderContainer container;
  final HeadlessPaths paths;
  final void Function(String) log;
  final DateTime _startedAt;

  Future<AdminResult> execute(String cmd, Map<String, dynamic> args) async {
    switch (cmd) {
      case AdminCmd.accountProjects:
        return _accountProjects(args);
      case AdminCmd.dataAccounts:
        return _dataAccounts();
      case AdminCmd.dataToken:
        return _dataToken(args);
    }
    return AdminResult(await _executeText(cmd, args));
  }

  Future<String> _executeText(String cmd, Map<String, dynamic> args) {
    switch (cmd) {
      case AdminCmd.accountList:
        return _accountList();
      case AdminCmd.accountAdd:
        return _accountAdd(args);
      case AdminCmd.accountRemove:
        return _accountRemove(args);
      case AdminCmd.accountTest:
        return _accountTest(args);
      case AdminCmd.accountImport:
        return _accountImport(args);
      case AdminCmd.tokenList:
        return _tokenList();
      case AdminCmd.tokenAdd:
        return _tokenAdd(args);
      case AdminCmd.tokenEdit:
        return _tokenEdit(args);
      case AdminCmd.tokenRemove:
        return _tokenRemove(args);
      case AdminCmd.mcpEnable:
        return _mcpEnable();
      case AdminCmd.mcpDisable:
        return _mcpDisable();
      case AdminCmd.mcpSetPort:
        return _mcpSetPort(args);
      case AdminCmd.mcpSetListen:
        return _mcpSetListen(args);
      case AdminCmd.status:
        return _status();
      default:
        throw AdminCommandError('服务端不支持指令「$cmd」');
    }
  }

  // ---------------- 账号 ----------------

  Future<List<JenkinsAccount>> _accounts() async =>
      (await container.read(jenkinsAccountsProvider.future)).accounts;

  JenkinsAccountsController get _accountsCtl =>
      container.read(jenkinsAccountsProvider.notifier);

  Future<String> _accountList() async {
    final list = await _accounts();
    if (list.isEmpty) return '还没有账号，用 account add 或 account import 添加';
    return formatTable(
      ['名称', '地址', '用户名', '鉴权', 'id'],
      [
        for (final a in list)
          [
            a.displayName,
            a.config.baseUrl,
            a.config.username,
            _authLabel(a.config.authKind),
            a.id,
          ],
      ],
    );
  }

  Future<String> _accountAdd(Map<String, dynamic> args) async {
    final name = _requireStr(args, '名称');
    final url = _requireStr(args, 'url').replaceFirst(RegExp(r'/+$'), '');
    final user = _requireStr(args, 'user');
    final secret = _requireStr(args, 'secret', label: 'API Token / 密码');
    final usePassword = args['password'] == true;
    final skipTest = args['skip-test'] == true;

    final uri = Uri.tryParse(url);
    if (uri == null || !(uri.isScheme('http') || uri.isScheme('https')) || uri.host.isEmpty) {
      throw AdminCommandError('地址要以 http:// 或 https:// 开头，如 https://jenkins.example.com');
    }
    final list = await _accounts();
    if (list.any((a) => a.displayName == name)) {
      throw AdminCommandError('已有名为「$name」的账号，换个名称，或先 account remove $name');
    }

    final cfg = JenkinsConfig(
      baseUrl: url,
      username: user,
      secret: secret,
      authKind: usePassword ? JenkinsAuthKind.password : JenkinsAuthKind.token,
    );
    var tested = '';
    if (!skipTest) {
      tested = '，${await _testConfig(cfg, failPrefix: '连接测试未通过，账号没有保存')}';
    }
    final account = JenkinsAccount(id: JenkinsAccount.generateId(cfg), name: name, config: cfg);
    await _accountsCtl.upsert(account);
    log('管理端：新增账号「$name」（${cfg.displayHost}）');
    return '已保存账号「$name」$tested';
  }

  Future<String> _accountRemove(Map<String, dynamic> args) async {
    final account = await _resolveAccount(_requireStr(args, '名称'));
    await _accountsCtl.remove(account.id);
    log('管理端：删除账号「${account.displayName}」');
    return '已删除账号「${account.displayName}」';
  }

  Future<String> _accountTest(Map<String, dynamic> args) async {
    final account = await _resolveAccount(_requireStr(args, '名称'));
    final res = await _testConfig(account.config, failPrefix: '连接失败');
    return '「${account.displayName}」$res';
  }

  Future<String> _accountImport(Map<String, dynamic> args) async {
    final content = _requireStr(args, 'content', label: '文件内容');
    final password = (args['import-password'] as String?) ?? '';
    final List<JenkinsAccount> imported;
    try {
      imported = await decodeJenkinsAccountsExport(content, password);
    } on JenkinsBulkImportDecodeException catch (e) {
      throw AdminCommandError(switch (e.failure) {
        JenkinsBulkImportFailure.emptyPayload => '文件是空的',
        JenkinsBulkImportFailure.unrecognizedFormat => '不是桌面端「批量导出」的文件，或文件已损坏',
        JenkinsBulkImportFailure.encryptedNeedsPassword => '这个文件导出时设了密码，需要输入导出密码',
        JenkinsBulkImportFailure.wrongPasswordOrCorrupt => '导出密码不对，或文件已损坏',
        JenkinsBulkImportFailure.noValidAccounts => '文件里没有可用的账号',
      });
    }
    final before = {for (final a in await _accounts()) a.id};
    await _accountsCtl.mergeImportedAccounts(imported);
    final added = imported.where((a) => !before.contains(a.id)).length;
    final replaced = imported.length - added;
    log('管理端：导入 ${imported.length} 个账号');
    return [
      '已导入 ${imported.length} 个账号（新增 $added，覆盖 $replaced）：',
      for (final a in imported) '  ${a.displayName}（${a.config.displayHost}）',
    ].join('\n');
  }

  /// 从 Jenkins 现拉项目列表，与 MCP 的 list_projects、桌面端令牌对话框同一套筛选。
  Future<AdminResult> _accountProjects(Map<String, dynamic> args) async {
    final account = await _resolveAccount(_requireStr(args, '名称'));
    final names = await _fetchProjects(account);
    final output = names.isEmpty
        ? '「${account.displayName}」下没有可发版的项目'
        : ['「${account.displayName}」共 ${names.length} 个项目：', for (final n in names) '  $n'].join('\n');
    return AdminResult(output, data: {'projects': names});
  }

  Future<List<String>> _fetchProjects(JenkinsAccount account) async {
    final repo = container.read(jenkinsRepositoryForAccountProvider(account.id));
    if (repo == null) throw AdminCommandError('账号「${account.displayName}」配置不完整');
    try {
      final roots = await repo.fetchTree();
      return collectSidebarProjectNodes(roots).map((n) => n.fullName).toList(growable: false);
    } catch (e) {
      final msg = e is JenkinsException ? e.message : e.toString();
      throw AdminCommandError('拉取「${account.displayName}」的项目列表失败：$msg');
    }
  }

  /// 管理端勾选界面用：账号清单。
  Future<AdminResult> _dataAccounts() async {
    final list = await _accounts();
    return AdminResult('', data: {
      'accounts': [
        for (final a in list) {'id': a.id, 'name': a.displayName, 'host': a.config.displayHost},
      ],
    });
  }

  /// 管理端勾选界面用：令牌当前的范围（不含令牌内容）。
  Future<AdminResult> _dataToken(Map<String, dynamic> args) async {
    final t = _requireToken(_requireStr(args, 'id'));
    return AdminResult('', data: {
      'id': t.id,
      'label': t.label,
      'accounts': t.allowedAccountIds,
      'projects': t.allowedProjectFullNames,
    });
  }

  Future<String> _testConfig(JenkinsConfig cfg, {required String failPrefix}) async {
    try {
      final res = await testJenkinsConnection(cfg);
      return res.version.isEmpty ? '连接正常' : '连接正常（Jenkins ${res.version}）';
    } catch (e) {
      final msg = e is JenkinsException ? e.message : e.toString();
      throw AdminCommandError('$failPrefix：$msg');
    }
  }

  /// 按 id 或名称找账号；名称重复时要求改用 id。
  Future<JenkinsAccount> _resolveAccount(String key) async {
    final list = await _accounts();
    for (final a in list) {
      if (a.id == key) return a;
    }
    final byName = list.where((a) => a.displayName == key).toList();
    if (byName.length == 1) return byName.single;
    if (byName.isEmpty) {
      throw AdminCommandError('找不到账号「$key」，用 account list 查看');
    }
    throw AdminCommandError(
      '有 ${byName.length} 个账号都叫「$key」，请改用 id：\n'
      '${byName.map((a) => '  ${a.id}（${a.config.displayHost}）').join('\n')}',
    );
  }

  // ---------------- MCP 令牌 ----------------

  McpServerConfig get _mcpConfig => container.read(mcpServerConfigProvider);

  McpServerConfigController get _mcpCtl =>
      container.read(mcpServerConfigProvider.notifier);

  Future<String> _tokenList() async {
    final tokens = _mcpConfig.tokens;
    if (tokens.isEmpty) return '还没有令牌，用 token add 新建';
    final names = {for (final a in await _accounts()) a.id: a.displayName};
    return formatTable(
      ['id', '备注', '账号范围', '项目范围', '创建时间'],
      [
        for (final t in tokens)
          [
            t.id,
            t.label.isEmpty ? '-' : t.label,
            t.scopesAllAccounts
                ? '全部'
                : t.allowedAccountIds.map((id) => names[id] ?? '$id（已删除）').join(', '),
            t.scopesAllProjects ? '全部' : t.allowedProjectFullNames.join(', '),
            _formatTime(DateTime.fromMillisecondsSinceEpoch(t.createdAtMs)),
          ],
      ],
    );
  }

  Future<String> _tokenAdd(Map<String, dynamic> args) async {
    final label = _requireStr(args, '备注名');
    final (accountIds, projects) = await _scope(args, accounts: const [], projects: const []);
    final token = McpToken(
      id: McpToken.generateId(),
      label: label,
      secret: McpToken.generateSecret(),
      allowedAccountIds: accountIds,
      allowedProjectFullNames: projects,
      createdAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    await _mcpCtl.update((c) => c.copyWith(tokens: [...c.tokens, token]));
    log('管理端：新建令牌「$label」（${token.id}）');
    final cfg = _mcpConfig;
    return [
      '已新建令牌「$label」（id ${token.id}）',
      '令牌（只显示这一次，请立即保存）：',
      '  ${token.secret}',
      'Agent 请求时带上请求头：Authorization: Bearer <令牌>',
      if (!cfg.shouldRun) '提示：MCP 接口还没开启，用 mcp set port <端口> 和 mcp enable 开启',
    ].join('\n');
  }

  /// 修改备注和范围；令牌内容不变，正在使用的客户端不受影响。
  Future<String> _tokenEdit(Map<String, dynamic> args) async {
    final cur = _requireToken(_requireStr(args, 'id'));
    final label = args['label'] is String ? (args['label'] as String).trim() : cur.label;
    if (label.isEmpty) throw AdminCommandError('备注不能为空');
    if (!args.containsKey('label') && !args.containsKey('accounts') && !args.containsKey('projects')) {
      throw AdminCommandError('没有要修改的内容：用 --label / --accounts / --projects 指定，或在终端里执行进入勾选');
    }
    final (accountIds, projects) = await _scope(
      args,
      accounts: cur.allowedAccountIds,
      projects: cur.allowedProjectFullNames,
    );
    final next = cur.copyWith(
      label: label,
      allowedAccountIds: accountIds,
      allowedProjectFullNames: projects,
    );
    await _mcpCtl.update(
      (c) => c.copyWith(tokens: [for (final t in c.tokens) t.id == cur.id ? next : t]),
    );
    log('管理端：修改令牌「$label」（${cur.id}）');
    final names = {for (final a in await _accounts()) a.id: a.displayName};
    return [
      '已更新令牌「$label」（${cur.id}），令牌内容不变',
      '账号范围：${accountIds.isEmpty ? '全部' : accountIds.map((id) => names[id] ?? '$id（已删除）').join(', ')}',
      '项目范围：${projects.isEmpty ? '全部' : '${projects.length} 个'}',
    ].join('\n');
  }

  /// 解析请求里的范围。`accounts` / `projects` 缺省时沿用传入的当前值；
  /// 字符串为逗号分隔（`*` 表示全部），列表为勾选结果（空列表表示全部）。
  /// 账号为全部时项目范围无意义，一律清空（与桌面端一致）。
  Future<(List<String>, List<String>)> _scope(
    Map<String, dynamic> args, {
    required List<String> accounts,
    required List<String> projects,
  }) async {
    var accountIds = accounts;
    if (args.containsKey('accounts')) {
      accountIds = [];
      for (final k in _parseList(args['accounts'])) {
        final id = (await _resolveAccount(k)).id;
        if (!accountIds.contains(id)) accountIds.add(id);
      }
    }
    var projectNames = projects;
    if (args.containsKey('projects')) {
      projectNames = _parseList(args['projects']);
      if (projectNames.isNotEmpty && accountIds.isEmpty) {
        throw AdminCommandError('限定项目时要同时用 --accounts 指定账号');
      }
    }
    if (accountIds.isEmpty) projectNames = const [];
    return (accountIds, projectNames);
  }

  McpToken _requireToken(String id) {
    final hit = _mcpConfig.tokens.where((t) => t.id == id).firstOrNull;
    if (hit == null) throw AdminCommandError('找不到令牌「$id」，用 token list 查看 id');
    return hit;
  }

  Future<String> _tokenRemove(Map<String, dynamic> args) async {
    final key = _requireStr(args, 'id');
    final hit = _requireToken(key);
    await _mcpCtl.update(
      (c) => c.copyWith(tokens: c.tokens.where((t) => t.id != key).toList(growable: false)),
    );
    log('管理端：删除令牌「${hit.label}」（${hit.id}）');
    return '已删除令牌「${hit.label}」（${hit.id}），使用它的客户端已无法访问';
  }

  // ---------------- MCP 服务 ----------------

  Future<String> _mcpEnable() async {
    if (!_mcpConfig.isListenConfigured) {
      throw AdminCommandError('还没有设置端口，先执行 mcp set port <端口>');
    }
    await _applyMcp((c) => c.copyWith(enabled: true));
    log('管理端：开启 MCP 接口');
    return [
      _mcpStatusLine(),
      if (_mcpConfig.tokens.isEmpty) '提示：还没有令牌，所有请求都会被拒绝，用 token add 新建',
    ].join('\n');
  }

  Future<String> _mcpDisable() async {
    await _applyMcp((c) => c.copyWith(enabled: false));
    log('管理端：关闭 MCP 接口');
    return _mcpStatusLine();
  }

  Future<String> _mcpSetPort(Map<String, dynamic> args) async {
    final raw = _requireStr(args, '端口');
    final port = int.tryParse(raw);
    if (port == null || port < 1 || port > 65535) {
      throw AdminCommandError('端口要是 1–65535 之间的数字');
    }
    await _applyMcp((c) => c.copyWith(port: port));
    log('管理端：MCP 端口设为 $port');
    return _mcpConfig.enabled ? _mcpStatusLine() : '端口已设为 $port；MCP 接口未开启，用 mcp enable 开启';
  }

  Future<String> _mcpSetListen(Map<String, dynamic> args) async {
    final v = _requireStr(args, '范围').toLowerCase();
    if (v != 'local' && v != 'all') {
      throw AdminCommandError('范围只能是 local（仅本机）或 all（其他机器可访问）');
    }
    await _applyMcp((c) => c.copyWith(listenOnLoopbackOnly: v == 'local'));
    log('管理端：MCP 监听范围设为 $v');
    final scope = v == 'local' ? '只监听本机' : '允许其他机器访问';
    return _mcpConfig.enabled ? _mcpStatusLine() : '已设为$scope；MCP 接口未开启，用 mcp enable 开启';
  }

  /// 写入新配置；需要监听时等这一次重新绑定出结果再返回，回给用户的状态才是真实的。
  Future<void> _applyMcp(McpServerConfig Function(McpServerConfig) mutate) async {
    final next = mutate(_mcpConfig);
    if (!next.shouldRun) {
      await _mcpCtl.persist(next);
      return;
    }
    final settled = Completer<void>();
    final sub = container.listen(mcpServerStatusProvider, (_, _) {
      if (!settled.isCompleted) settled.complete();
    });
    try {
      await _mcpCtl.persist(next);
      await settled.future.timeout(const Duration(seconds: 5), onTimeout: () {});
    } finally {
      sub.close();
    }
  }

  String _mcpStatusLine() {
    final cfg = _mcpConfig;
    final st = container.read(mcpServerStatusProvider);
    if (!cfg.enabled) return 'MCP 接口：已关闭';
    if (!cfg.isListenConfigured) return 'MCP 接口：已开启，但还没有设置端口（mcp set port <端口>）';
    if (st.hasError) return 'MCP 接口：监听失败，${st.error}';
    if (!st.listening) return 'MCP 接口：正在启动';
    final host = cfg.listenOnLoopbackOnly ? '127.0.0.1' : '0.0.0.0';
    final scope = cfg.listenOnLoopbackOnly ? '只有本机能访问' : '其他机器可通过本机 IP 访问';
    return 'MCP 接口：监听中 http://$host:${cfg.port}/mcp（$scope）';
  }

  Future<String> _status() async {
    final up = DateTime.now().difference(_startedAt);
    return [
      '服务：运行中（pid $pid，已运行 ${_formatDuration(up)}）',
      '配置目录：${paths.configDir}',
      _mcpStatusLine(),
      '账号：${(await _accounts()).length} 个',
      '令牌：${_mcpConfig.tokens.length} 个',
    ].join('\n');
  }

  // ---------------- 工具 ----------------

  static String _requireStr(Map<String, dynamic> args, String key, {String? label}) {
    final v = args[key];
    final s = v is String ? v.trim() : '';
    if (s.isEmpty) throw AdminCommandError('缺少 ${label ?? key}');
    return s;
  }

  static List<String> _parseList(Object? raw) {
    final Iterable<String> items;
    if (raw is List) {
      items = raw.map((e) => e.toString());
    } else if (raw is String) {
      if (raw.trim() == '*') return const [];
      items = raw.split(',');
    } else {
      return const [];
    }
    return items.map((e) => e.trim()).where((e) => e.isNotEmpty).toSet().toList(growable: false);
  }

  static String _authLabel(JenkinsAuthKind k) =>
      k == JenkinsAuthKind.password ? '密码' : 'API Token';

  static String _two(int n) => n.toString().padLeft(2, '0');

  static String _formatTime(DateTime t) =>
      '${t.year}-${_two(t.month)}-${_two(t.day)} ${_two(t.hour)}:${_two(t.minute)}';

  static String _formatDuration(Duration d) {
    if (d.inDays > 0) return '${d.inDays} 天 ${d.inHours % 24} 小时';
    if (d.inHours > 0) return '${d.inHours} 小时 ${d.inMinutes % 60} 分';
    if (d.inMinutes > 0) return '${d.inMinutes} 分';
    return '${d.inSeconds} 秒';
  }
}
