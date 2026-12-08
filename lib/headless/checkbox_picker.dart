import 'dart:io';
import 'dart:math';

import 'admin_protocol.dart';
import 'terminal_input.dart';

/// 勾选列表的一行：[value] 为 null 时是分组标题（不可勾选，光标跳过）。
class PickItem {
  const PickItem(this.value, this.label, {this.hint});

  const PickItem.header(this.label)
      : value = null,
        hint = null;

  final String? value;
  final String label;
  final String? hint;

  bool get isHeader => value == null;
}

/// 勾选状态与光标移动（不涉及终端，便于测试）。
class PickerState {
  PickerState(this.items, Set<String> initial) : selected = {...initial} {
    cursor = _nextSelectable(-1, 1) ?? 0;
  }

  final List<PickItem> items;
  final Set<String> selected;
  late int cursor;

  Iterable<String> get _values => items.where((i) => !i.isHeader).map((i) => i.value!);

  int? _nextSelectable(int from, int step) {
    for (var i = from + step; i >= 0 && i < items.length; i += step) {
      if (!items[i].isHeader) return i;
    }
    return null;
  }

  void move(int step) => cursor = _nextSelectable(cursor, step) ?? cursor;

  void toggleCurrent() {
    final v = items[cursor].value;
    if (v == null) return;
    if (!selected.remove(v)) selected.add(v);
  }

  /// 全部已勾选时全不选，否则全选。
  void toggleAll() {
    final all = _values.toSet();
    if (all.every(selected.contains)) {
      selected.removeAll(all);
    } else {
      selected.addAll(all);
    }
  }

  /// 按列表顺序返回勾选的值（去重）。
  List<String> result() {
    final out = <String>[];
    for (final v in _values) {
      if (selected.contains(v) && !out.contains(v)) out.add(v);
    }
    return out;
  }
}

/// 在终端里多选：↑↓ 移动、空格勾选、a 全选 / 全不选、回车确认、Esc 取消（返回 null）。
/// 列表超出屏幕时滚动显示；结束后擦掉列表，只留一行结果。
Future<List<String>?> pickMany({
  required TerminalInput input,
  required String title,
  required String subtitle,
  required List<PickItem> items,
  Set<String> initial = const {},
}) async {
  final state = PickerState(items, initial);
  var drawn = 0;
  var offset = 0;

  void draw() {
    final cols = max(20, stdout.terminalColumns - 1);
    final room = max(3, stdout.terminalLines - 6);
    final height = min(room, items.length);
    if (state.cursor < offset) offset = state.cursor;
    if (state.cursor >= offset + height) offset = state.cursor - height + 1;
    // 光标停在第一个可选项时把它上面的分组标题也露出来。
    if (offset > 0 && items[offset - 1].isHeader && state.cursor == offset) offset--;

    final lines = <String>[
      '\x1B[1m${_fit(title, cols)}\x1B[0m',
      '\x1B[2m${_fit(subtitle, cols)}\x1B[0m',
      '\x1B[2m${_fit('↑↓ 移动  空格 勾选  a 全选/全不选  回车 确认  Esc 取消', cols)}\x1B[0m',
    ];
    for (var i = offset; i < offset + height; i++) {
      final it = items[i];
      if (it.isHeader) {
        lines.add('\x1B[1;2m${_fit('  ${it.label}', cols)}\x1B[0m');
        continue;
      }
      final on = state.selected.contains(it.value);
      final mark = i == state.cursor ? '\x1B[36m❯\x1B[0m' : ' ';
      final box = on ? '\x1B[36m[x]\x1B[0m' : '[ ]';
      final label = _fit(it.label, cols - 6);
      final room = cols - 6 - displayWidth(label) - 2;
      final hint = it.hint == null || room < 4 ? '' : '  \x1B[2m${_fit(it.hint!, room)}\x1B[0m';
      lines.add('$mark $box $label$hint');
    }
    final total = items.where((i) => !i.isHeader).length;
    final more = items.length > height ? '  ·  ${offset + 1}-${offset + height} / ${items.length} 行' : '';
    lines.add('\x1B[2m已选 ${state.result().length} / $total$more\x1B[0m');

    final b = StringBuffer();
    if (drawn > 0) b.write('\x1B[${drawn}F');
    b.write('\x1B[J');
    for (final l in lines) {
      b.write('$l\n');
    }
    stdout.write(b);
    drawn = lines.length;
  }

  void clear() {
    if (drawn > 0) stdout.write('\x1B[${drawn}F\x1B[J');
    drawn = 0;
  }

  return input.withRawKeys(() async {
    stdout.write('\x1B[?25l');
    draw();
    while (true) {
      switch (await input.readKey()) {
        case TermKey.up:
          state.move(-1);
        case TermKey.down:
          state.move(1);
        case TermKey.space:
          state.toggleCurrent();
        case TermKey.toggleAll:
          state.toggleAll();
        case TermKey.enter:
          clear();
          final picked = state.result();
          stdout.writeln('$title：${picked.isEmpty ? '全部（未勾选）' : '已选 ${picked.length} 个'}');
          return picked;
        case TermKey.cancel:
          clear();
          return null;
        case TermKey.other:
          continue;
      }
      draw();
    }
  });
}

/// 截断到 [width] 个显示宽度，超出用 … 结尾。
String _fit(String s, int width) {
  if (displayWidth(s) <= width) return s;
  final b = StringBuffer();
  var w = 0;
  for (final r in s.runes) {
    final ch = String.fromCharCode(r);
    final cw = displayWidth(ch);
    if (w + cw > width - 1) break;
    b.write(ch);
    w += cw;
  }
  return '$b…';
}
