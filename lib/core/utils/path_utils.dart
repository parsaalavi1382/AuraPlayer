import 'dart:io';

import 'package:path/path.dart' as p;

/// Returns a platform-consistent lookup key for [path]:
/// normalized via `package:path`, and lowercased on Windows where the
/// filesystem is case-insensitive.
String normalizePathKey(String path) {
  final normalized = p.normalize(path);
  return Platform.isWindows ? normalized.toLowerCase() : normalized;
}

/// Compares two filesystem paths using platform-appropriate normalization and
/// case-sensitivity rules.
bool pathsEqual(String a, String b) => normalizePathKey(a) == normalizePathKey(b);
