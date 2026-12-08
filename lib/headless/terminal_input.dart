import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// 标准输入和输出都连着终端（可以交互：提示符、勾选界面）。
///
/// 只看 `stdin.hasTerminal` 不够：输入重定向自 /dev/null 时它也返回 true。
bool get isInteractiveTerminal => stdin.hasTerminal && stdout.hasTerminal;

/// 勾选界面识别的按键。
enum TermKey { up, down, space, enter, toggleAll, cancel, other }

/// 标准输入的统一读取：按行读（指令、隐藏输入）和按键读（勾选界面）共用同一个底层流，
/// 不会出现两个订阅抢输入。全程异步读取，Ctrl+C 的处理不会被阻塞。
class TerminalInput {
  TerminalInput() : _chunks = StreamIterator<List<int>>(stdin);

  final StreamIterator<List<int>> _chunks;
  final List<int> _pending = [];

  /// 等待中的一次读取（[_fillWithin] 超时后保留，下次接着等，不丢输入）。
  Future<bool>? _inflight;

  Future<bool> _fill() async {
    final next = _inflight ?? _chunks.moveNext();
    _inflight = null;
    if (!await next) return false;
    _pending.addAll(_chunks.current);
    return true;
  }

  /// 最多等 [timeout] 读到更多输入；超时返回 false（读取仍在进行，不会丢）。
  Future<bool> _fillWithin(Duration timeout) async {
    final next = _inflight ??= _chunks.moveNext();
    final arrived = await Future.any([
      next.then((_) => true),
      Future<bool>.delayed(timeout, () => false),
    ]);
    if (!arrived) return false;
    return _fill();
  }

  /// 读一行；输入结束（Ctrl+D / 管道读完）返回 null。
  Future<String?> readLine() async {
    while (true) {
      final nl = _pending.indexOf(0x0A);
      if (nl >= 0) {
        var line = utf8.decode(_pending.sublist(0, nl), allowMalformed: true);
        _pending.removeRange(0, nl + 1);
        if (line.endsWith('\r')) line = line.substring(0, line.length - 1);
        return line;
      }
      if (!await _fill()) {
        if (_pending.isEmpty) return null;
        final rest = utf8.decode(_pending, allowMalformed: true);
        _pending.clear();
        return rest;
      }
    }
  }

  /// 读一行不回显的输入（终端里关闭回显）。
  Future<String?> readSecret(String prompt) async {
    if (!stdin.hasTerminal) return readLine();
    try {
      stdin.echoMode = false;
    } on StdinException {
      // 不是真正的终端（如 /dev/null），按普通输入读。
      return readLine();
    }
    stdout.write(prompt);
    try {
      return await readLine();
    } finally {
      stdin.echoMode = true;
      stdout.writeln();
    }
  }

  /// 进入按键模式（不回显、不等回车），[body] 结束后恢复。仅在终端里使用。
  Future<T> withRawKeys<T>(Future<T> Function() body) async {
    stdin.echoMode = false;
    stdin.lineMode = false;
    try {
      return await body();
    } finally {
      restoreTerminal();
    }
  }

  /// 读一个按键；输入结束返回 [TermKey.cancel]。
  Future<TermKey> readKey() async {
    if (_pending.isEmpty && !await _fill()) return TermKey.cancel;
    final b = _pending.first;
    if (b == 0x1B) {
      // 方向键是 ESC [ A / ESC O A；经 ssh 等慢链路可能分几次到达，稍等一下再判断。
      // 等不到后续字节的单独 ESC 就是 Esc 键。
      while (_pending.length < 3 &&
          (_pending.length == 1 || _pending[1] == 0x5B || _pending[1] == 0x4F)) {
        if (!await _fillWithin(const Duration(milliseconds: 80))) break;
      }
      if (_pending.length == 1) {
        _pending.removeAt(0);
        return TermKey.cancel;
      }
      final kind = _pending[1];
      if ((kind == 0x5B || kind == 0x4F) && _pending.length >= 3) {
        var end = 2;
        while (end < _pending.length && (_pending[end] < 0x40 || _pending[end] > 0x7E)) {
          end++;
        }
        final last = end < _pending.length ? _pending[end] : 0;
        _pending.removeRange(0, end < _pending.length ? end + 1 : _pending.length);
        if (last == 0x41) return TermKey.up;
        if (last == 0x42) return TermKey.down;
        return TermKey.other;
      }
      _pending.removeAt(0);
      return TermKey.cancel;
    }
    _pending.removeAt(0);
    switch (b) {
      case 0x20:
        return TermKey.space;
      case 0x0D:
      case 0x0A:
        return TermKey.enter;
      case 0x61: // a
      case 0x41: // A
        return TermKey.toggleAll;
      case 0x6B: // k
        return TermKey.up;
      case 0x6A: // j
        return TermKey.down;
      case 0x04: // Ctrl+D
      case 0x71: // q
        return TermKey.cancel;
    }
    // 多字节 UTF-8 字符：把后续的续字节一起丢掉。
    while (_pending.isNotEmpty && (_pending.first & 0xC0) == 0x80) {
      _pending.removeAt(0);
    }
    return TermKey.other;
  }
}

/// 把终端恢复成正常的行输入 + 回显，并显示光标（退出、Ctrl+C 时也调用）。
void restoreTerminal() {
  if (!isInteractiveTerminal) return;
  try {
    stdin.lineMode = true;
    stdin.echoMode = true;
  } on StdinException {
    return;
  }
  stdout.write('\x1B[?25h');
}
