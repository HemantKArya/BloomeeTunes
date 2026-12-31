import 'dart:io';

import 'package:Bloomee/core/utils/app_distribution.dart';
import 'package:Bloomee/services/bloomee_updater_tools.dart';
import 'package:Bloomee/services/db/db_provider.dart';
import 'package:Bloomee/services/db/global_db.dart';
import 'package:Bloomee/services/windows_profile_migration.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:path/path.dart' as p;
import 'support/isar_test_support.dart';

void main() {
  test('only an explicit no-package result enables portable updates', () {
    expect(UpdateChannel.fromWindowsIdentity(15700), UpdateChannel.direct);
    for (final code in [0, 122]) {
      expect(UpdateChannel.fromWindowsIdentity(code).updatesUrl,
          'ms-windows-store://downloadsandupdates');
    }
    expect(UpdateChannel.fromWindowsIdentity(5), UpdateChannel.unknownPackage);
  });

  test('forced checks never bypass store policy', () async {
    var calls = 0;
    Future<Map<String, dynamic>> lookup() async => {'calls': ++calls};
    for (final channel in [
      UpdateChannel.microsoftStore,
      UpdateChannel.unknownPackage
    ]) {
      final session = UpdateSession(channel, lookup,
          storeCheck: () async => throw StateError('offline'));
      expect((await session.check())['results'], false);
      expect((await session.check(force: true))['results'], false);
    }
    expect(calls, 0);
    final portable = UpdateSession(UpdateChannel.direct, lookup);
    await portable.check();
    await portable.check();
    expect(calls, 1);
    await portable.check(force: true);
    expect(calls, 2);
  });

  late Directory root, old, current;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('bloomee-profile-');
    old = Directory(p.join(root.path, 'Bloomee', 'bloomee'));
    current = await Directory(p.join(root.path, 'BloomeeX', 'Bloomee'))
        .create(recursive: true);
  });
  tearDown(() => root.delete(recursive: true));

  test('waits for the old database to close and imports a readable playlist',
      () async {
    await initializeTestIsar();
    await old.create(recursive: true);
    Future<Isar> open(Directory dir) => Isar.open(DBProvider.schemas,
        directory: dir.path, name: 'dbv3', inspector: false);
    final original = await open(old);
    try {
      original.writeTxnSync(
          () => original.playlistDBs.putSync(PlaylistDB(name: 'Road trip')));
      await expectLater(
          migrateWindowsProfile(current), throwsA(isA<FileSystemException>()));
      expect(await current.list().isEmpty, isTrue);
    } finally {
      await original.close();
    }
    await migrateWindowsProfile(current);
    final imported = await open(current);
    try {
      expect(
          imported.playlistDBs.where().findAllSync().single.name, 'Road trip');
    } finally {
      await imported.close();
    }
  }, skip: !Platform.isWindows);

  test('fresh install leaves the new directory empty', () async {
    await migrateWindowsProfile(current);
    expect(await current.list().isEmpty, isTrue);
  });

  test(
      'imports nested data once, preserving originals and skipping transient state',
      () async {
    await old.create(recursive: true);
    final files = [
      'dbv3.isar',
      'default.isar.migrated',
      'feed_cache.json',
      'plugins/example/data.bin',
      'download_manager/queue'
    ];
    for (final name in [...files, 'dbv3.isar-lck', 'reset_requested']) {
      final file = File(p.join(old.path, name));
      await file.parent.create(recursive: true);
      await file.writeAsBytes([0, 255, 42]);
    }
    await Directory(p.join(old.path, 'empty')).create();
    await migrateWindowsProfile(current);
    for (final name in files) {
      expect(
          await File(p.join(current.path, name)).readAsBytes(), [0, 255, 42]);
      expect(await File(p.join(old.path, name)).readAsBytes(), [0, 255, 42]);
    }
    expect(await Directory(p.join(current.path, 'empty')).exists(), isTrue);
    for (final name in ['dbv3.isar-lck', 'reset_requested']) {
      expect(await File(p.join(current.path, name)).exists(), isFalse);
    }
    final db = File(p.join(current.path, 'dbv3.isar'));
    await db.writeAsString('new');
    await File(p.join(old.path, 'late')).create();
    await migrateWindowsProfile(current);
    expect(await db.readAsString(), 'new');
    expect(await File(p.join(current.path, 'late')).exists(), isFalse);
  });

  test('locked file leaves no partial profile and can be retried', () async {
    await old.create(recursive: true);
    final db = File(p.join(old.path, 'dbv3.isar'));
    await db.writeAsString('original');
    final handle = await db.open(mode: FileMode.append);
    try {
      await handle.lock(FileLock.exclusive, 0, 8);
      await expectLater(
          migrateWindowsProfile(current), throwsA(isA<FileSystemException>()));
      expect(await current.list().isEmpty, isTrue);
      expect(await current.parent.list().length, 1);
    } finally {
      await handle.close();
    }
    await migrateWindowsProfile(current);
    expect(await File(p.join(current.path, 'dbv3.isar')).readAsString(),
        'original');
  }, skip: !Platform.isWindows);

  test('never follows nested directory links', () async {
    await old.create(recursive: true);
    await Link(p.join(old.path, 'loop')).create(old.path);
    await migrateWindowsProfile(current);
    expect(await current.list().isEmpty, isTrue);
  });
}
