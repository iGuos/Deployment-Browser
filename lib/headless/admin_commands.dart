/// 管理端指令表：deployment-cli 用它解析输入、打印帮助，
/// deployment-server 用指令名分派执行。两边共用这一份，避免用法说明和实际行为对不上。
library;

import 'admin_protocol.dart';

/// 指令名（空格分隔的路径），也是管理端请求里的 `cmd`。
abstract final class AdminCmd {
  static const accountList = 'account list';
  static const accountAdd = 'account add';
  static const accountRemove = 'account remove';
  static const accountTest = 'account test';
  static const accountImport = 'account import';
  static const accountProjects = 'account projects';
  static const tokenList = 'token list';
  static const tokenAdd = 'token add';
  static const tokenEdit = 'token edit';
  static const tokenRemove = 'token remove';
  static const mcpEnable = 'mcp enable';
  static const mcpDisable = 'mcp disable';
  static const mcpSetPort = 'mcp set port';
  static const mcpSetListen = 'mcp set listen';
  static const status = 'status';
  static const help = 'help';
  static const exit = 'exit';

  /// 管理端勾选界面内部使用，不出现在 help 里。
  static const dataAccounts = '_data accounts';
  static const dataToken = '_data token';
}

class ArgSpec {
  const ArgSpec(this.name, this.description, {this.optional = false});

  final String name;
  final String description;

  /// 仅 help 的参数可省略（help 单独解析）。
  final bool optional;

  String get usage => optional ? '[<$name>]' : '<$name>';
}

class OptionSpec {
  const OptionSpec(
    this.name, {
    this.valueName,
    required this.description,
    this.required = false,
  });

  /// 不带 `--` 的选项名。
  final String name;

  /// 取值占位名；null 表示开关（不带值）。
  final String? valueName;
  final String description;
  final bool required;

  bool get isFlag => valueName == null;

  String get usage => isFlag ? '--$name' : '--$name <$valueName>';
}

class CommandSpec {
  const CommandSpec({
    required this.name,
    required this.group,
    required this.summary,
    this.args = const [],
    this.options = const [],
    this.notes = const [],
    this.examples = const [],
    this.local = false,
  });

  /// 指令路径，如 `account add`。
  final String name;
  final String group;
  final String summary;
  final List<ArgSpec> args;
  final List<OptionSpec> options;
  final List<String> notes;
  final List<String> examples;

  /// 只在管理端本地处理（help / exit），不发给服务端。
  final bool local;

  List<String> get path => name.split(' ');

  String get usage {
    final parts = <String>[
      name,
      for (final a in args) a.usage,
      for (final o in options) o.required ? o.usage : '[${o.usage}]',
    ];
    return parts.join(' ');
  }
}

const kAdminCommands = <CommandSpec>[
  CommandSpec(
    name: AdminCmd.accountList,
    group: '账号',
    summary: '列出所有 Jenkins 账号',
  ),
  CommandSpec(
    name: AdminCmd.accountAdd,
    group: '账号',
    summary: '新增账号（先测试连接，通过才保存）',
    args: [ArgSpec('名称', '账号名称，后续指令用它指定账号，不能重名')],
    options: [
      OptionSpec('url', valueName: '地址', description: 'Jenkins 地址，如 https://jenkins.example.com', required: true),
      OptionSpec('user', valueName: '用户名', description: 'Jenkins 用户名', required: true),
      OptionSpec('password', description: '用登录密码鉴权；不加则用 API Token'),
      OptionSpec('skip-test', description: '不测试连接，直接保存'),
    ],
    notes: [
      'API Token（或密码）随后隐藏输入，不会出现在命令行和 shell 历史里。',
      '单条执行且不在终端里时，从标准输入读第一行作为 API Token（或密码）。',
    ],
    examples: [
      'account add prod --url https://jenkins.example.com --user alice',
      'echo "\$JENKINS_TOKEN" | deployment-cli account add prod --url https://jenkins.example.com --user alice',
    ],
  ),
  CommandSpec(
    name: AdminCmd.accountRemove,
    group: '账号',
    summary: '删除账号',
    args: [ArgSpec('名称', '账号名称或 id')],
    notes: ['限定了这个账号的令牌不会因此变成「全部账号可用」，在 token list 里显示为已删除。'],
  ),
  CommandSpec(
    name: AdminCmd.accountTest,
    group: '账号',
    summary: '测试连接',
    args: [ArgSpec('名称', '账号名称或 id')],
  ),
  CommandSpec(
    name: AdminCmd.accountImport,
    group: '账号',
    summary: '导入桌面端「批量导出」的文件',
    args: [ArgSpec('文件', '导出文件路径')],
    notes: [
      '导出时设了密码的，随后隐藏输入导出密码。',
      'id 相同的账号会被覆盖，其余追加。',
    ],
    examples: ['account import /home/alice/accounts.export'],
  ),
  CommandSpec(
    name: AdminCmd.accountProjects,
    group: '账号',
    summary: '列出账号下的全部 Jenkins 项目（fullName）',
    args: [ArgSpec('名称', '账号名称或 id')],
    notes: ['每次都从 Jenkins 现拉。'],
  ),
  CommandSpec(
    name: AdminCmd.tokenList,
    group: 'MCP 令牌',
    summary: '列出令牌（不显示令牌内容）',
  ),
  CommandSpec(
    name: AdminCmd.tokenAdd,
    group: 'MCP 令牌',
    summary: '新建令牌，令牌内容只显示这一次',
    args: [ArgSpec('备注名', '令牌备注，方便区分给谁用')],
    options: [
      OptionSpec('accounts', valueName: '账号,...', description: '允许使用的账号（名称或 id，逗号分隔）；不填为全部账号'),
      OptionSpec('projects', valueName: '项目,...', description: '允许使用的项目（Jenkins fullName，逗号分隔）；不填为所选账号的全部项目，须同时指定 --accounts'),
    ],
    notes: [
      '在终端里执行且没带 --accounts / --projects 时，进入勾选界面：先勾账号，再勾项目；不勾 = 全部。',
      '勾选界面：↑↓ 移动，空格 勾选 / 取消，a 全选 / 全不选，回车 确认，Esc 取消。',
    ],
    examples: [
      'token add agent-a',
      'token add agent-a --accounts prod --projects backend/order-service,backend/user-service',
    ],
  ),
  CommandSpec(
    name: AdminCmd.tokenEdit,
    group: 'MCP 令牌',
    summary: '修改令牌的备注和范围，令牌内容不变',
    args: [ArgSpec('id', '令牌 id（token list 里查看）')],
    options: [
      OptionSpec('label', valueName: '备注名', description: '新的备注名'),
      OptionSpec('accounts', valueName: '账号,...', description: '允许使用的账号（名称或 id，逗号分隔）；* 为全部账号'),
      OptionSpec('projects', valueName: '项目,...', description: '允许使用的项目（Jenkins fullName，逗号分隔）；* 为全部项目'),
    ],
    notes: [
      '在终端里执行且没带 --accounts / --projects 时，进入勾选界面，当前范围已预先勾上。',
      '账号改为全部时，项目范围一并改为全部（与桌面端一致）。',
    ],
    examples: [
      'token edit tok_1796712577970843',
      'token edit tok_1796712577970843 --label agent-b --accounts prod --projects "*"',
    ],
  ),
  CommandSpec(
    name: AdminCmd.tokenRemove,
    group: 'MCP 令牌',
    summary: '删除令牌，使用它的客户端立即无法访问',
    args: [ArgSpec('id', '令牌 id（token list 里查看）')],
  ),
  CommandSpec(
    name: AdminCmd.mcpEnable,
    group: 'MCP 服务',
    summary: '开启 MCP 接口（需先设置端口）',
  ),
  CommandSpec(
    name: AdminCmd.mcpDisable,
    group: 'MCP 服务',
    summary: '关闭 MCP 接口',
  ),
  CommandSpec(
    name: AdminCmd.mcpSetPort,
    group: 'MCP 服务',
    summary: '设置监听端口，立即生效',
    args: [ArgSpec('端口', '1–65535，建议 1024 以上')],
    examples: ['mcp set port 8765'],
  ),
  CommandSpec(
    name: AdminCmd.mcpSetListen,
    group: 'MCP 服务',
    summary: '只监听本机 / 允许其他机器访问，立即生效',
    args: [ArgSpec('范围', 'local（仅 127.0.0.1）或 all（0.0.0.0，其他机器可访问）')],
    notes: ['设为 all 后，MCP 请求和令牌以明文 HTTP 传输，跨公网使用请自行加 TLS 反向代理或走 ssh 隧道。'],
  ),
  CommandSpec(
    name: AdminCmd.status,
    group: '其他',
    summary: '服务状态、MCP 监听地址、账号数、令牌数',
  ),
  CommandSpec(
    name: AdminCmd.help,
    group: '其他',
    summary: '查看全部指令，或某条指令的用法',
    args: [ArgSpec('指令', '要查看的指令，如 help account add', optional: true)],
    local: true,
  ),
  CommandSpec(
    name: AdminCmd.exit,
    group: '其他',
    summary: '退出（也可以用 quit 或 Ctrl+D）',
    local: true,
  ),
];

CommandSpec? adminCommandByName(String name) {
  for (final c in kAdminCommands) {
    if (c.name == name) return c;
  }
  return null;
}

/// 解析好的一条指令。
class ParsedCommand {
  ParsedCommand(this.spec, this.args, this.options);

  final CommandSpec spec;

  /// 位置参数，按 [CommandSpec.args] 的名字索引。
  final Map<String, String> args;

  /// 选项：带值的是字符串，开关为 `true`。
  final Map<String, Object> options;

  /// 发给服务端的参数（位置参数 + 选项）。
  Map<String, Object> toWireArgs() => {...args, ...options};
}

class CommandParseException implements Exception {
  CommandParseException(this.message, {this.spec});

  final String message;

  /// 已识别出的指令；用于在报错后附上它的用法。
  final CommandSpec? spec;

  @override
  String toString() => message;
}

/// 按最长前缀匹配指令，再解析位置参数和选项。
///
/// `help` 的参数是任意指令路径，单独处理：剩余全部词作为一个参数。
ParsedCommand parseAdminCommand(List<String> tokens) {
  if (tokens.isEmpty) throw CommandParseException('请输入指令，输入 help 查看全部指令');
  final head = tokens.first.toLowerCase();
  if (head == 'quit') {
    return ParsedCommand(adminCommandByName(AdminCmd.exit)!, const {}, const {});
  }

  CommandSpec? spec;
  for (final c in kAdminCommands) {
    final p = c.path;
    if (p.length > tokens.length) continue;
    var match = true;
    for (var i = 0; i < p.length; i++) {
      if (tokens[i].toLowerCase() != p[i]) {
        match = false;
        break;
      }
    }
    if (match && (spec == null || p.length > spec.path.length)) spec = c;
  }
  if (spec == null) {
    final group = kAdminCommands.where((c) => c.path.first == head).toList();
    if (group.isNotEmpty) {
      throw CommandParseException(
        '「${tokens.join(' ')}」不完整，可用的指令：\n'
        '${group.map((c) => '  ${c.usage}').join('\n')}',
      );
    }
    throw CommandParseException('未知指令「${tokens.first}」，输入 help 查看全部指令');
  }

  final rest = tokens.sublist(spec.path.length);
  if (spec.name == AdminCmd.help) {
    return ParsedCommand(
      spec,
      rest.isEmpty ? const {} : {'指令': rest.join(' ')},
      const {},
    );
  }

  final positionals = <String>[];
  final options = <String, Object>{};
  for (var i = 0; i < rest.length; i++) {
    final t = rest[i];
    if (!t.startsWith('--') || t == '--') {
      positionals.add(t);
      continue;
    }
    var name = t.substring(2);
    String? inlineValue;
    final eq = name.indexOf('=');
    if (eq >= 0) {
      inlineValue = name.substring(eq + 1);
      name = name.substring(0, eq);
    }
    final opt = spec.options.where((o) => o.name == name).firstOrNull;
    if (opt == null) {
      throw CommandParseException('不支持的选项 --$name', spec: spec);
    }
    if (opt.isFlag) {
      if (inlineValue != null) {
        throw CommandParseException('选项 --$name 不带值', spec: spec);
      }
      options[name] = true;
      continue;
    }
    final value = inlineValue ?? (i + 1 < rest.length ? rest[++i] : null);
    if (value == null || value.isEmpty) {
      throw CommandParseException('选项 --$name 缺少取值 <${opt.valueName}>', spec: spec);
    }
    options[name] = value;
  }

  final required = spec.args.length;
  if (positionals.length != required) {
    final msg = positionals.length < required
        ? '缺少参数 <${spec.args[positionals.length].name}>'
        : '多余的参数「${positionals.sublist(required).join(' ')}」';
    throw CommandParseException(msg, spec: spec);
  }
  for (final o in spec.options) {
    if (o.required && !options.containsKey(o.name)) {
      throw CommandParseException('缺少选项 ${o.usage}', spec: spec);
    }
  }
  return ParsedCommand(
    spec,
    {for (var i = 0; i < required; i++) spec.args[i].name: positionals[i]},
    options,
  );
}

/// 把一行输入切成词：支持单 / 双引号和反斜杠转义（与 shell 习惯一致）。
List<String> tokenizeCommandLine(String line) {
  final out = <String>[];
  final buf = StringBuffer();
  var inToken = false;
  String? quote;
  for (var i = 0; i < line.length; i++) {
    final ch = line[i];
    if (quote != null) {
      if (ch == quote) {
        quote = null;
      } else if (ch == r'\' && quote == '"' && i + 1 < line.length) {
        buf.write(line[++i]);
      } else {
        buf.write(ch);
      }
      continue;
    }
    if (ch == '"' || ch == "'") {
      quote = ch;
      inToken = true;
    } else if (ch == r'\' && i + 1 < line.length) {
      buf.write(line[++i]);
      inToken = true;
    } else if (ch.trim().isEmpty) {
      if (inToken) {
        out.add(buf.toString());
        buf.clear();
        inToken = false;
      }
    } else {
      buf.write(ch);
      inToken = true;
    }
  }
  if (quote != null) throw CommandParseException('引号没有闭合');
  if (inToken) out.add(buf.toString());
  return out;
}

/// 全部指令的帮助（按分组）。
String adminHelpOverview() {
  final groups = <String, List<CommandSpec>>{};
  for (final c in kAdminCommands) {
    (groups[c.group] ??= []).add(c);
  }
  final b = StringBuffer();
  for (final e in groups.entries) {
    b.writeln(e.key);
    for (final c in e.value) {
      final usage = c.usage;
      if (displayWidth(usage) <= 34) {
        b.writeln('  ${padDisplay(usage, 36)}${c.summary}');
      } else {
        b.writeln('  $usage');
        b.writeln('  ${''.padRight(36)}${c.summary}');
      }
    }
  }
  b.write('输入 help <指令> 查看某条指令的完整用法，如 help account add');
  return b.toString();
}

/// 单条指令的完整帮助；[query] 可以是指令名或它的前缀（如 `account`）。
String adminHelpFor(String query) {
  final q = query.trim().toLowerCase();
  final exact = adminCommandByName(q);
  if (exact != null) return adminCommandUsage(exact);
  final prefix = kAdminCommands.where((c) => c.name.startsWith('$q ')).toList();
  if (prefix.isNotEmpty) {
    return prefix.map(adminCommandUsage).join('\n\n');
  }
  return '没有「$query」这条指令，输入 help 查看全部指令';
}

String adminCommandUsage(CommandSpec c) {
  final b = StringBuffer()
    ..writeln('用法：${c.usage}')
    ..write('  ${c.summary}');
  if (c.args.isNotEmpty) {
    b.write('\n参数：');
    for (final a in c.args) {
      b.write('\n  ${a.usage}  ${a.description}');
    }
  }
  if (c.options.isNotEmpty) {
    b.write('\n选项：');
    for (final o in c.options) {
      b.write('\n  ${padDisplay(o.usage, 24)}${o.description}${o.required ? '（必填）' : ''}');
    }
  }
  for (final n in c.notes) {
    b.write('\n说明：$n');
  }
  if (c.examples.isNotEmpty) {
    b.write('\n示例：');
    for (final e in c.examples) {
      b.write('\n  $e');
    }
  }
  return b.toString();
}
