import 'dart:convert';

/// 管理端 ↔ 服务端协议：经 Unix socket，一行一个 JSON。
///
/// 请求 `{"id": 1, "cmd": "account add", "args": {...}}`
/// 响应 `{"id": 1, "ok": true, "output": "多行文本"}`
abstract final class AdminWire {
  static String request(int id, String cmd, Map<String, Object?> args) =>
      jsonEncode({'id': id, 'cmd': cmd, 'args': args});

  static String response(
    Object? id, {
    required bool ok,
    required String output,
    Map<String, Object?>? data,
  }) =>
      jsonEncode({'id': id, 'ok': ok, 'output': output, 'data': ?data});
}

/// 一条指令的执行结果：给人看的 [output]，以及管理端勾选界面要用的结构化 [data]。
class AdminResult {
  const AdminResult(this.output, {this.data});

  final String output;
  final Map<String, Object?>? data;
}

/// 服务端执行指令时的预期内错误（参数不对、账号不存在等），原样回给管理端。
class AdminCommandError implements Exception {
  AdminCommandError(this.message);

  final String message;

  @override
  String toString() => message;
}

/// 按终端显示宽度对齐的简单表格（中日韩字符占两格）。
String formatTable(List<String> header, List<List<String>> rows) {
  final widths = List<int>.generate(header.length, (i) {
    var w = displayWidth(header[i]);
    for (final r in rows) {
      final cw = displayWidth(r[i]);
      if (cw > w) w = cw;
    }
    return w;
  });
  String line(List<String> cells) {
    final b = StringBuffer();
    for (var i = 0; i < cells.length; i++) {
      final isLast = i == cells.length - 1;
      b.write(cells[i]);
      if (!isLast) b.write(' ' * (widths[i] - displayWidth(cells[i]) + 2));
    }
    return b.toString();
  }

  return [line(header), ...rows.map(line)].join('\n');
}

/// 按显示宽度在右侧补空格到 [width]。
String padDisplay(String s, int width) {
  final w = displayWidth(s);
  return w >= width ? s : s + ' ' * (width - w);
}

int displayWidth(String s) {
  var w = 0;
  for (final r in s.runes) {
    w += _isWide(r) ? 2 : 1;
  }
  return w;
}

bool _isWide(int r) =>
    (r >= 0x1100 && r <= 0x115F) ||
    (r >= 0x2E80 && r <= 0xA4CF) ||
    (r >= 0xAC00 && r <= 0xD7A3) ||
    (r >= 0xF900 && r <= 0xFAFF) ||
    (r >= 0xFE30 && r <= 0xFE4F) ||
    (r >= 0xFF00 && r <= 0xFF60) ||
    (r >= 0xFFE0 && r <= 0xFFE6);
