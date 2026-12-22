import 'dart:io';

import 'package:blobnot/services/app_paths.dart';
import 'package:blobnot/services/backup_service.dart';
import 'package:blobnot/services/settings_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  group('VaultSettings back-compat', () {
    test('migrates old preset ids stored in themeMode', () {
      final s = VaultSettings.fromJson({
        'themeMode': 'amber',
        'accentIndex': 2,
      });
      expect(s.themeMode, 'light');
      expect(s.themeStyle, 'honey');
      expect(s.accentIndex, 2);
    });

    test('round-trips new fields', () {
      const s = VaultSettings(
        themeMode: 'dark',
        themeStyle: 'sage',
        accentIndex: 3,
        glyphStyle: 'tint',
        editorScale: 1.2,
      );
      final r = VaultSettings.fromJson(s.toJson());
      expect(r.themeStyle, 'sage');
      expect(r.glyphStyle, 'tint');
      expect(r.editorScale, 1.2);
    });
  });

  group('BackupService', () {
    test('zips the vault into Downloads', () async {
      final tmp = await Directory.systemTemp.createTemp('blobnot_bak');
      File('${tmp.path}/A.md').writeAsStringSync('# A');
      Directory('${tmp.path}/proj').createSync();
      File('${tmp.path}/proj/B.md').writeAsStringSync('# B');

      final out = await BackupService.backupVault(tmp.path);
      final f = File(out);
      expect(f.existsSync(), isTrue);
      expect(f.lengthSync(), greaterThan(0));

      expect(File('$out.part').existsSync(), isFalse);

      f.deleteSync();
      await tmp.delete(recursive: true);
    });

    test('a failed backup leaves no archive behind', () async {
      final tmp = await Directory.systemTemp.createTemp('blobnot_bakfail');
      final gone = p.join(tmp.path, 'no such folder ${tmp.hashCode}');
      final downloads = Directory(await AppPaths.downloads());
      List<String> archives() => [
        for (final f in downloads.listSync())
          if (p.basename(f.path).startsWith(p.basename(gone))) f.path,
      ];
      await expectLater(
        BackupService.backupVault(gone),
        throwsA(isA<FileSystemException>()),
      );
      expect(archives(), isEmpty);
      await tmp.delete(recursive: true);
    });
  });
}
