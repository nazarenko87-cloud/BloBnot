import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive_io.dart';
import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:path/path.dart' as p;

import 'app_paths.dart';

/// Zips the whole vault (notes, attachments, service jsons) into
/// `~/Downloads/BloknotVault-backup-<stamp>.zip`. Returns the archive path.
class BackupService {
  /// How much of the running backup is done, 0 to 1; null when none runs.
  static final progress = ValueNotifier<double?>(null);

  static Future<String> backupVault(String vaultRoot) async {
    progress.value = 0;
    final updates = ReceivePort()
      ..listen((done) => progress.value = done as double);
    try {
      final out = await _archivePath(vaultRoot);
      await _zipAside(vaultRoot, out, updates.sendPort);
      return out;
    } finally {
      updates.close();
      progress.value = null;
    }
  }

  static Future<String> _archivePath(String vaultRoot) async {
    final downloads = await AppPaths.downloads();
    final now = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    final stamp =
        '${now.year}${two(now.month)}${two(now.day)}-'
        '${two(now.hour)}${two(now.minute)}';
    return p.join(downloads, '${p.basename(vaultRoot)}-backup-$stamp.zip');
  }

  /// Compressing a large vault takes a minute; on the window's own thread it
  /// would freeze the app for that long.
  static Future<void> _zipAside(String vaultRoot, String out, SendPort port) =>
      Isolate.run(() => _zip(vaultRoot, out, port));

  static Future<void> _zip(String vaultRoot, String out, SendPort port) async {
    // Under a working name until it is whole: a half-written archive must
    // not be taken for a backup.
    final part = File('$out.part');
    final encoder = ZipFileEncoder()..create(part.path);
    try {
      final dir = Directory(vaultRoot);
      final files = [
        await for (final e in dir.list(recursive: true, followLinks: false))
          if (e is File && !p.equals(e.path, part.path)) (e, e.lengthSync()),
      ];
      final total = files.fold(0, (sum, f) => sum + f.$2);
      var done = 0;
      for (final (file, size) in files) {
        final rel = p.relative(file.path, from: vaultRoot);
        await encoder.addFile(file, rel.replaceAll('\\', '/'));
        done += size;
        if (total > 0) port.send(done / total);
      }
      encoder.closeSync();
    } catch (_) {
      try {
        encoder.closeSync();
        await part.delete();
      } on Exception {
        // The first error is the one to report.
      }
      rethrow;
    }
    await part.rename(out);
  }
}
