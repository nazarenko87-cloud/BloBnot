import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:flutter/services.dart';

/// Web addresses a note may open; anything else in a link is ignored.
bool isWebLink(String href) {
  final scheme = Uri.tryParse(href)?.scheme.toLowerCase();
  return scheme == 'http' || scheme == 'https' || scheme == 'mailto';
}

/// Opens a web address or a local file with the system's default program.
/// False when the system refused.
Future<bool> openExternally(String target) async {
  try {
    if (Platform.isWindows) return _shellOpen(target);
    if (Platform.isAndroid) {
      const channel = MethodChannel('bloknot/saf');
      return await channel.invokeMethod<bool>('openUrl', {'path': target}) ??
          false;
    }
    await Process.start(Platform.isMacOS ? 'open' : 'xdg-open', [
      target,
    ], mode: ProcessStartMode.detached);
    return true;
  } on ProcessException {
    return false;
  } on PlatformException {
    return false;
  } on MissingPluginException {
    return false;
  }
}

typedef _ShellExecuteC =
    IntPtr Function(
      IntPtr,
      Pointer<Utf16>,
      Pointer<Utf16>,
      Pointer<Utf16>,
      Pointer<Utf16>,
      Int32,
    );
typedef _ShellExecute =
    int Function(
      int,
      Pointer<Utf16>,
      Pointer<Utf16>,
      Pointer<Utf16>,
      Pointer<Utf16>,
      int,
    );

/// ShellExecute takes the name as it is; going through `cmd /c start` broke
/// on names with `&` and could run what follows it.
bool _shellOpen(String target) {
  const showNormal = 1;
  final open = DynamicLibrary.open(
    'shell32.dll',
  ).lookupFunction<_ShellExecuteC, _ShellExecute>('ShellExecuteW');
  final verb = 'open'.toNativeUtf16();
  final file = target.toNativeUtf16();
  try {
    // Above 32 means the program was started.
    return open(0, verb, file, nullptr, nullptr, showNormal) > 32;
  } finally {
    calloc
      ..free(verb)
      ..free(file);
  }
}
