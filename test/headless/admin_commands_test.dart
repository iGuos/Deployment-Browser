import 'package:deployment/headless/admin_commands.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('tokenizeCommandLine', () {
    test('按空白切词，支持引号和转义', () {
      expect(
        tokenizeCommandLine(r'token add "all access" --projects a/b,c\ d'),
        ['token', 'add', 'all access', '--projects', 'a/b,c d'],
      );
      expect(tokenizeCommandLine("account add '演示 环境'"), ['account', 'add', '演示 环境']);
      expect(tokenizeCommandLine('   '), isEmpty);
    });

    test('引号不闭合报错', () {
      expect(() => tokenizeCommandLine('token add "x'), throwsA(isA<CommandParseException>()));
    });
  });

  group('parseAdminCommand', () {
    test('解析位置参数、带值选项和开关', () {
      final c = parseAdminCommand([
        'account', 'add', 'prod', '--url=https://j.example.com', '--user', 'alice', '--password',
      ]);
      expect(c.spec.name, AdminCmd.accountAdd);
      expect(c.args, {'名称': 'prod'});
      expect(c.options, {'url': 'https://j.example.com', 'user': 'alice', 'password': true});
    });

    test('按最长前缀匹配多段指令', () {
      final c = parseAdminCommand(['mcp', 'set', 'port', '8765']);
      expect(c.spec.name, AdminCmd.mcpSetPort);
      expect(c.args, {'端口': '8765'});
    });

    test('缺必填选项、缺参数、多余参数、未知选项都报错并带上用法', () {
      for (final tokens in [
        ['account', 'add', 'prod', '--url', 'x'],
        ['account', 'remove'],
        ['account', 'remove', 'a', 'b'],
        ['account', 'list', '--all'],
      ]) {
        expect(
          () => parseAdminCommand(tokens),
          throwsA(isA<CommandParseException>().having((e) => e.spec, 'spec', isNotNull)),
          reason: tokens.join(' '),
        );
      }
    });

    test('开关不能带值，带值选项不能缺值', () {
      expect(() => parseAdminCommand(['account', 'add', 'p', '--url', 'u', '--user', 'x', '--password=1']),
          throwsA(isA<CommandParseException>()));
      expect(() => parseAdminCommand(['account', 'add', 'p', '--user', 'x', '--url']),
          throwsA(isA<CommandParseException>()));
    });

    test('只输入分组名时列出该组指令；未知指令提示 help', () {
      expect(
        () => parseAdminCommand(['token']),
        throwsA(isA<CommandParseException>().having((e) => e.message, 'message', contains('token add'))),
      );
      expect(
        () => parseAdminCommand(['foo']),
        throwsA(isA<CommandParseException>().having((e) => e.message, 'message', contains('help'))),
      );
    });

    test('help 带任意指令路径；quit 等同 exit', () {
      expect(parseAdminCommand(['help', 'account', 'add']).args, {'指令': 'account add'});
      expect(parseAdminCommand(['help']).args, isEmpty);
      expect(parseAdminCommand(['quit']).spec.name, AdminCmd.exit);
    });
  });

  test('帮助覆盖每一条指令', () {
    final overview = adminHelpOverview();
    for (final c in kAdminCommands) {
      expect(overview, contains(c.name));
      expect(adminHelpFor(c.name), contains('用法：${c.usage}'));
    }
    expect(adminHelpFor('account'), contains('account import'));
    expect(adminHelpFor('nope'), contains('没有'));
  });
}
