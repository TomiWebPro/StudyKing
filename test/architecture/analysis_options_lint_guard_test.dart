import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yaml/yaml.dart';

/// Real SDK lints this project enables that `package:lints` / `flutter_lints`
/// do not enable. Anything configured in `analysis_options.yaml` must be in
/// one of the included rule sets or here, so a typo or a non-rule (like the
/// former `use_directional_edge_insets` entry) fails instead of silently
/// enforcing nothing. (#3843)
const Map<String, String> extraKnownSdkLints = <String, String>{
  'unawaited_futures': 'project choice; not enabled by lints/flutter_lints',
  'discarded_futures': 'project choice; not enabled by lints/flutter_lints',
};

/// The `include:` entries of the analysis options [doc], in order.
List<String> includeUrisOf(Object? doc) {
  if (doc is! YamlMap) return const <String>[];
  final include = doc['include'];
  if (include is String) return <String>[include];
  if (include is YamlList) return include.whereType<String>().toList();
  return const <String>[];
}

/// The raw `linter: rules:` entries of the analysis options [doc].
List<Object?> ruleEntriesOf(Object? doc) {
  if (doc is! YamlMap) return const <Object?>[];
  final linter = doc['linter'];
  if (linter is! YamlMap) return const <Object?>[];
  final rules = linter['rules'];
  if (rules is! YamlList) return const <Object?>[];
  return rules.toList();
}

/// The package name → package root URI map from the nearest
/// `.dart_tool/package_config.json` above [baseFile] (written by `pub get`).
Map<String, Uri> packageRoots(File baseFile) {
  var dir = baseFile.absolute.parent;
  while (true) {
    final config = File('${dir.path}/.dart_tool/package_config.json');
    if (config.existsSync()) {
      final json =
          jsonDecode(config.readAsStringSync()) as Map<String, dynamic>;
      final roots = <String, Uri>{};
      for (final package
          in (json['packages'] as List).cast<Map<String, dynamic>>()) {
        final root = config.parent.uri.resolve(package['rootUri'] as String);
        // Root URIs usually lack a trailing slash; without it resolve()
        // replaces the last path segment instead of appending to it.
        roots[package['name'] as String] = root.path.endsWith('/')
            ? root
            : root.replace(path: '${root.path}/');
      }
      return roots;
    }
    if (dir.parent.path == dir.path) return <String, Uri>{};
    dir = dir.parent;
  }
}

/// Resolves an `include:` [uri] declared by [baseFile] to a file on disk, or
/// null when it cannot be resolved (missing package or relative file).
/// [roots] is the package map of the project being checked: includes inside
/// pub-cache packages still resolve through it.
File? resolveInclude(String uri, File baseFile, Map<String, Uri> roots) {
  final packageUri = RegExp(r'^package:([^/]+)/(.+)$').firstMatch(uri);
  if (packageUri != null) {
    final root = roots[packageUri.group(1)];
    if (root == null) return null;
    return File.fromUri(root.resolve('lib/${packageUri.group(2)}'));
  }
  return File('${baseFile.parent.path}/$uri');
}

/// Recursively collects every lint rule name enabled by [file] and its
/// `include:` chain. Unresolvable includes contribute nothing.
Set<String> enabledRules(
  File file,
  Map<String, Uri> roots, {
  Set<String>? visited,
}) {
  final seen = visited ?? <String>{};
  final path = file.absolute.path;
  if (!seen.add(path) || !file.existsSync()) return <String>{};
  final doc = loadYaml(file.readAsStringSync());
  final rules = <String>{
    for (final entry in ruleEntriesOf(doc))
      if (entry is String) entry,
  };
  for (final uri in includeUrisOf(doc)) {
    final included = resolveInclude(uri, file, roots);
    if (included != null) {
      rules.addAll(enabledRules(included, roots, visited: seen));
    }
  }
  return rules;
}

/// Every lint rule enabled by the `include:` chain of [file], excluding the
/// rules [file] itself declares. The guard checks the file's own entries, so
/// they must not leak into the set of "known" rules or the check is vacuous
/// (a bogus entry would vouch for itself).
Set<String> includedRules(File file, Map<String, Uri> roots) {
  final seen = <String>{file.absolute.path};
  final rules = <String>{};
  for (final uri in includeUrisOf(loadYaml(file.readAsStringSync()))) {
    final included = resolveInclude(uri, file, roots);
    if (included != null) {
      rules.addAll(enabledRules(included, roots, visited: seen));
    }
  }
  return rules;
}

void main() {
  group('analysis_options.yaml lint guard (#3843)', () {
    final optionsFile = File('analysis_options.yaml');
    final packageRootsByPackage = packageRoots(optionsFile);

    test('the include chain resolves the lints rule sets', () {
      // If includes stopped resolving, every rule would look unknown below,
      // so prove the guard actually sees the package rule sets.
      final known = enabledRules(optionsFile, packageRootsByPackage);
      expect(known, contains('avoid_empty_else')); // package:lints core
      expect(
        known,
        contains('annotate_overrides'),
      ); // package:lints recommended
      expect(known, contains('avoid_print')); // package:flutter_lints
    });

    test('every configured rule is a known lint and is a plain name', () {
      final doc = loadYaml(optionsFile.readAsStringSync());
      // Only the included rule sets and the documented extras count as
      // known: the file's own entries must not vouch for themselves.
      final known = includedRules(optionsFile, packageRootsByPackage)
        ..addAll(extraKnownSdkLints.keys);
      final entries = ruleEntriesOf(doc);
      for (final entry in entries) {
        expect(
          entry,
          isA<String>(),
          reason:
              'lint rules must be plain names, not maps (a map entry such as '
              '"- rule: true" is not a valid rules list item): $entry',
        );
      }
      final names = entries.cast<String>();
      expect(
        names.toSet().length,
        names.length,
        reason: 'duplicate lint entries are unnecessary',
      );
      for (final name in names) {
        expect(
          known,
          contains(name),
          reason:
              '"$name" is not a lint rule in the included lints/flutter_lints '
              'sets nor in the documented extras - it would enforce nothing',
        );
      }
    });

    test('the inert use_directional_edge_insets entry stays removed', () {
      final entries = ruleEntriesOf(loadYaml(optionsFile.readAsStringSync()));
      // Check raw entries (string or map form) so a re-entry such as
      // `- use_directional_edge_insets: true` is caught too.
      final mentions = entries.where(
        (entry) =>
            entry == 'use_directional_edge_insets' ||
            (entry is Map && entry.containsKey('use_directional_edge_insets')),
      );
      expect(
        mentions,
        isEmpty,
        reason: 'use_directional_edge_insets is not a lint rule (#3843)',
      );
    });
  });
}
