import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:dango/core/update_service.dart';

List<int> _bytes(String s) => s.codeUnits;

Archive _sampleArchive() {
  final archive = Archive()
    ..addFile(ArchiveFile('bundle/dango', 5, _bytes('dango')))
    ..addFile(ArchiveFile('bundle/lib/libsame.so', 4, _bytes('same')))
    ..addFile(
      ArchiveFile('bundle/server_bundle/dist/server.js', 7, _bytes('new srv')),
    )
    ..addFile(ArchiveFile('bundle/added.txt', 3, _bytes('add')));
  return archive;
}

void main() {
  late Directory temp;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('dango-update-test');
  });

  tearDown(() {
    try {
      temp.deleteSync(recursive: true);
    } catch (_) {}
  });

  void checkExtracted(Directory dest) {
    expect(
      File(p.join(dest.path, 'bundle', 'dango')).readAsStringSync(),
      'dango',
    );
    expect(
      File(p.join(dest.path, 'bundle', 'server_bundle', 'dist', 'server.js'))
          .readAsStringSync(),
      'new srv',
    );
    final root = UpdateService.findBundleRoot(dest, 'dango');
    expect(root, isNotNull);
    expect(p.basename(root!), 'bundle');
  }

  test('extracts zip archives', () {
    final file = File(p.join(temp.path, 'update.zip'));
    file.writeAsBytesSync(ZipEncoder().encode(_sampleArchive())!);
    final dest = Directory(p.join(temp.path, 'zip-out'))
      ..createSync(recursive: true);
    UpdateService.extractArchive(file.path, dest);
    checkExtracted(dest);
  });

  test('extracts tar.gz archives', () {
    final file = File(p.join(temp.path, 'update.tar.gz'));
    file.writeAsBytesSync(
      GZipEncoder().encode(TarEncoder().encode(_sampleArchive()))!,
    );
    final dest = Directory(p.join(temp.path, 'tar-out'))
      ..createSync(recursive: true);
    UpdateService.extractArchive(file.path, dest);
    checkExtracted(dest);
  });

  test('diffFiles reports only changed, new and removed files', () {
    final source = Directory(p.join(temp.path, 'source', 'bundle'))
      ..createSync(recursive: true);
    final target = Directory(p.join(temp.path, 'target'))..createSync();

    File(p.join(source.path, 'same.txt'))
      ..createSync(recursive: true)
      ..writeAsStringSync('unchanged');
    File(p.join(target.path, 'same.txt')).writeAsStringSync('unchanged');

    File(p.join(source.path, 'size.txt')).writeAsStringSync('longer value');
    File(p.join(target.path, 'size.txt')).writeAsStringSync('short');

    File(p.join(source.path, 'content.txt')).writeAsStringSync('aaaa');
    File(p.join(target.path, 'content.txt')).writeAsStringSync('bbbb');

    File(p.join(source.path, 'nested', 'new.txt')).createSync(recursive: true);
    File(p.join(source.path, 'nested', 'new.txt')).writeAsStringSync('new');

    final changed = UpdateService.diffFiles(source, target.path);
    expect(changed, ['content.txt', 'nested/new.txt', 'size.txt']);
  });
}
