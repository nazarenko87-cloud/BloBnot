import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:path/path.dart' as p;

import 'app_paths.dart';

/// Zips the whole vault (notes, attachments, service jsons) into
/// `~/Downloads/BloknotVault-backup-<stamp>.zip`. Returns the archive path.
class BackupService {
  static Future<String> backupVault(String vaultRoot) async {
    final downloads = await AppPaths.downloads();
    final now = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    final stamp =
        '${now.year}${two(now.month)}${two(now.day)}-'
        '${two(now.hour)}${two(now.minute)}';
    final out = p.join(downloads, '${p.basename(vaultRoot)}-backup-$stamp.zip');

    // Under a working name until it is whole: a half-written archive must
    // not be taken for a backup.
    final part = File('$out.part');
    final encoder = ZipFileEncoder()..create(part.path);
    try {
      final dir = Directory(vaultRoot);
      await for (final e in dir.list(recursive: true, followLinks: false)) {
        if (e is! File || p.equals(e.path, part.path)) continue;
        final rel = p.relative(e.path, from: vaultRoot);
        await encoder.addFile(e, rel.replaceAll('\\', '/'));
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
    return out;
  }
}
