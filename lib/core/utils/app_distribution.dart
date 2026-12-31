import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

typedef _GetPackageNameNative = Int32 Function(Pointer<Uint32>, Pointer<Utf16>);
typedef _GetPackageName = int Function(Pointer<Uint32>, Pointer<Utf16>);

/// Only direct installs may contact the project's release indexes.
/// Add a store here and its installer probe in AppDistribution. A store
/// without a manual update URI can rely entirely on its system updater.
enum UpdateChannel {
  direct,
  microsoftStore('Microsoft Store', 'ms-windows-store://downloadsandupdates'),
  unknownPackage;

  const UpdateChannel([this.storeName, this.updatesUrl]);
  final String? storeName;
  final String? updatesUrl;

  static UpdateChannel fromWindowsIdentity(int result) => switch (result) {
        15700 => direct, // APPMODEL_ERROR_NO_PACKAGE
        122 || 0 => microsoftStore, // ERROR_INSUFFICIENT_BUFFER or success
        _ => unknownPackage,
      };
}

abstract final class AppDistribution {
  // Bloomee distributes MSIX through Microsoft Store. Sideloaded copies
  // also have package identity and must never offer a portable update.
  static final channel =
      Platform.isWindows ? _windowsChannel() : UpdateChannel.direct;

  static bool get updatesManagedExternally => channel != UpdateChannel.direct;

  static UpdateChannel _windowsChannel() {
    try {
      final getName = DynamicLibrary.open('kernel32.dll')
          .lookupFunction<_GetPackageNameNative, _GetPackageName>(
              'GetCurrentPackageFullName');
      final length = calloc<Uint32>();
      try {
        // A zero-length buffer only asks whether a package identity exists.
        final result = getName(length, nullptr);
        return UpdateChannel.fromWindowsIdentity(result);
      } finally {
        calloc.free(length);
      }
    } catch (_) {
      return UpdateChannel.unknownPackage;
    }
  }
}
