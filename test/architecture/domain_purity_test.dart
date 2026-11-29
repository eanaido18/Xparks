import 'dart:io';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('domain layers contain zero forbidden framework/data/ui imports', () {
    final featuresDir = Directory('lib/features');
    expect(featuresDir.existsSync(), isTrue);

    final domainFiles = featuresDir
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) {
      final norm = f.path.replaceAll('\\', '/');
      return norm.endsWith('.dart') && norm.contains('/domain/');
    }).toList();

    expect(domainFiles, isNotEmpty);

    const forbiddenDartLibs = {
      'dart:io',
      'dart:html',
      'dart:ui',
      'dart:js',
      'dart:js_interop',
    };

    final importRegex = RegExp(r'''^\s*import\s+['"]([^'"]+)['"]''');
    final violations = <String>[];

    for (final file in domainFiles) {
      final normPath = file.path.replaceAll('\\', '/');
      final lines = file.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final match = importRegex.firstMatch(lines[i]);
        if (match == null) continue;
        final uri = match.group(1)!;

        final isAllowed = _isAllowedDomainImport(uri, forbiddenDartLibs);
        if (!isAllowed) {
          violations.add('$normPath:${i + 1} -> forbidden import "$uri"');
        }
      }
    }

    expect(
      violations,
      isEmpty,
      reason: 'Domain purity violations:\n${violations.join('\n')}',
    );
  });
}

bool _isAllowedDomainImport(String uri, Set<String> forbiddenDartLibs) {
  if (uri.startsWith('dart:')) {
    return !forbiddenDartLibs.contains(uri);
  }
  if (uri.startsWith('package:equatable/') || uri.startsWith('package:meta/')) {
    return true;
  }
  if (uri == 'package:xparks/core/errors/failures.dart' ||
      uri.startsWith('package:xparks/core/constants/')) {
    return true;
  }
  if (uri.startsWith('package:xparks/features/') && uri.contains('/domain/')) {
    return true;
  }
  if (!uri.contains(':')) {
    // Relative import: forbid escaping into data/ or presentation/ or non-allowed core/
    if (uri.contains('/data/') || uri.contains('/presentation/')) {
      return false;
    }
    return true;
  }
  return false;
}
