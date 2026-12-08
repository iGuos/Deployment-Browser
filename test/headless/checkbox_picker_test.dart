import 'package:deployment/headless/checkbox_picker.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const items = [
    PickItem.header('账号 A'),
    PickItem('a/1', 'a/1'),
    PickItem('a/2', 'a/2'),
    PickItem.header('账号 B'),
    PickItem('b/1', 'b/1'),
    PickItem('a/1', 'a/1'), // 两个账号下同名项目
  ];

  test('光标从第一个可选项开始，移动时跳过分组标题，到头不越界', () {
    final s = PickerState(items, {});
    expect(s.cursor, 1);
    s.move(-1);
    expect(s.cursor, 1);
    s.move(1);
    s.move(1);
    expect(s.cursor, 4);
    s.move(1);
    s.move(1);
    expect(s.cursor, 5);
  });

  test('空格勾选 / 取消；同名项目共享勾选状态；结果按列表顺序去重', () {
    final s = PickerState(items, {'b/1'});
    s.toggleCurrent(); // a/1
    expect(s.result(), ['a/1', 'b/1']);
    s.move(1);
    s.move(1);
    s.move(1); // 第二个 a/1
    s.toggleCurrent();
    expect(s.result(), ['b/1']);
  });

  test('a：未全选时全选，已全选时全不选', () {
    final s = PickerState(items, {'a/2'});
    s.toggleAll();
    expect(s.result(), ['a/1', 'a/2', 'b/1']);
    s.toggleAll();
    expect(s.result(), isEmpty);
  });

  test('预先勾选编辑前的范围', () {
    expect(PickerState(items, {'a/2', 'b/1'}).result(), ['a/2', 'b/1']);
  });
}
