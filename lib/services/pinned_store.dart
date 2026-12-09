import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'safe_file.dart';

/// Pinned note titles persisted to `{vault}/pinned.json` (a JSON array),
/// matching the original v1.1 format.
class PinnedStore {
  PinnedStore(this.vaultRoot) : fileName = 'pinned.json';

  /// Titles of secret notes, `{vault}/secret.json` in the same format: their
  /// text stays hidden in the app until asked for, and the MCP server does
  /// not hand it out.
  PinnedStore.secret(this.vaultRoot) : fileName = 'secret.json';

  final String vaultRoot;
  final String fileName;

  File get _file => File(p.join(vaultRoot, fileName));

  Future<Set<String>> load() async {
    final raw = await readJsonFile(_file);
    return raw is List ? raw.whereType<String>().toSet() : {};
  }

  Future<void> save(Set<String> titles) async {
    await writeFileAtomic(_file, jsonEncode(titles.toList()..sort()));
  }
}
