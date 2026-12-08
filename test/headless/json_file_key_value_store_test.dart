import 'dart:io';

import 'package:deployment/core/storage/json_file_key_value_store.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory dir;
  late File file;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('kv_test');
    file = File('${dir.path}/sub/config.json');
  });

  tearDown(() => dir.delete(recursive: true));

  test('写入后重新打开能读到，删除生效', () async {
    final s = await JsonFileKeyValueStore.open(file);
    expect(s.getString('a'), isNull);
    await s.setString('a', '1');
    await s.setString('b', '中文');
    await s.remove('a');

    final again = await JsonFileKeyValueStore.open(file);
    expect(again.getString('a'), isNull);
    expect(again.getString('b'), '中文');
  });

  test('并发写入按顺序落盘，最终内容完整', () async {
    final s = await JsonFileKeyValueStore.open(file);
    await Future.wait([for (var i = 0; i < 20; i++) s.setString('k$i', '$i')]);
    final again = await JsonFileKeyValueStore.open(file);
    for (var i = 0; i < 20; i++) {
      expect(again.getString('k$i'), '$i');
    }
    expect(File('${file.path}.tmp').existsSync(), isFalse);
  });

  test('文件仅属主可读写', () async {
    final s = await JsonFileKeyValueStore.open(file);
    await s.setString('a', '1');
    final mode = file.statSync().mode & 0x1FF;
    expect(mode, 0x180); // 0600
  }, skip: Platform.isWindows ? 'Windows 无 POSIX 权限' : null);

  test('文件内容损坏时拒绝打开，不当成空配置', () async {
    await file.parent.create(recursive: true);
    await file.writeAsString('[1,2]');
    expect(JsonFileKeyValueStore.open(file), throwsA(isA<FormatException>()));
  });
}
