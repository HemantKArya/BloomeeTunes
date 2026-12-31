import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as p;

// Isar uses memory-mapped writes. Size and modification time alone cannot
// establish that a live database is safe to copy. Keep FILE_SHARE_READ
// handles until publication so older runners cannot reopen it for writing.
final _kernel = DynamicLibrary.open('kernel32.dll');
final _openFile = _kernel.lookupFunction<
    IntPtr Function(
        Pointer<Utf16>, Uint32, Uint32, Pointer<Void>, Uint32, Uint32, IntPtr),
    int Function(
        Pointer<Utf16>, int, int, Pointer<Void>, int, int, int)>('CreateFileW');
final _closeFile = _kernel
    .lookupFunction<Int32 Function(IntPtr), int Function(int)>('CloseHandle');

int _guardDatabase(File database) => using((arena) {
      const genericRead = 0x80000000;
      const shareRead = 1;
      const openExisting = 3;
      final handle = _openFile(
          database.absolute.path.toNativeUtf16(allocator: arena),
          genericRead,
          shareRead,
          nullptr,
          openExisting,
          0,
          0);
      if (handle == -1) {
        throw FileSystemException(
            'Cannot safely read the old database. Close the old Bloomee '
            'including its tray icon, check file permissions and retry.',
            database.path);
      }
      return handle;
    });

/// The Windows runner serializes launches. Run before opening Isar or
/// initializing plugins. path_provider creates an empty destination on lookup.
Future<void> migrateWindowsProfile(Directory destination) async {
  if (p.basename(destination.path).toLowerCase() != 'bloomee' ||
      p.basename(destination.parent.path).toLowerCase() != 'bloomeex') {
    return;
  }
  if (await Link(destination.path).exists() ||
      await Link(destination.parent.path).exists() ||
      !await destination.list().isEmpty) {
    return;
  }

  // Derive the sibling from the known folder so redirected Roaming and
  // Local AppData work without guessing a user name or package family.
  final vendor = Directory(p.join(destination.parent.parent.path, 'Bloomee'));
  final source = Directory(p.join(vendor.path, 'bloomee'));
  if (await Link(vendor.path).exists() ||
      await Link(source.path).exists() ||
      !await source.exists()) {
    return;
  }

  // Publish the complete tree in one same-volume rename. A failed import
  // must not let bootstrap create an empty dbv3 that masks the old library.
  final stage = await destination.parent.createTemp('.bloomee-import-');
  final handles = <int>[];
  try {
    if (Platform.isWindows) {
      for (final name in ['dbv3.isar', 'default.isar']) {
        final database = File(p.join(source.path, name));
        if (await FileSystemEntity.type(database.path, followLinks: false) ==
            FileSystemEntityType.file) {
          handles.add(_guardDatabase(database));
        }
      }
    }
    await for (final entry
        in source.list(recursive: true, followLinks: false)) {
      final relative = p.relative(entry.path, from: source.path);
      final target = p.join(stage.path, relative);
      if (entry is Directory) {
        await Directory(target).create(recursive: true);
      } else if (entry is File) {
        if (relative.endsWith('.isar-lck') || relative == 'reset_requested') {
          continue;
        }
        final file = File(target);
        await file.parent.create(recursive: true);
        final before = await entry.stat();
        await entry.copy(target);
        final after = await entry.stat();
        if (before.size != await file.length() ||
            before.modified != after.modified ||
            before.size != after.size) {
          throw FileSystemException(
              'Close the old Bloomee and retry the import', entry.path);
        }
      }
    }
    // Non-recursive deletion also guards against new files appearing
    // during the copy. path_provider will recreate this on a failed launch.
    await destination.delete();
    await stage.rename(destination.path);
  } catch (_) {
    if (await stage.exists()) await stage.delete(recursive: true);
    rethrow;
  } finally {
    for (final handle in handles) {
      _closeFile(handle);
    }
  }
}
