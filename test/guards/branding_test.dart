import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:tezo/domain/transfer/deck_archive.dart';

/// Guard ребрендинга TEZO (ADR-083): активное пользовательское имя — TEZO,
/// а исторические идентификаторы совместимости не меняются случайно.
void main() {
  late Directory root;

  setUpAll(() {
    root = _projectRoot();
  });

  String read(String relativePath) =>
      File(p.join(root.path, relativePath))
          .readAsStringSync()
          .replaceAll('\r\n', '\n');

  test('Dart package называется tezo', () {
    expect(read('pubspec.yaml'), matches(RegExp(r'(^|\n)name: tezo(\n|$)')));
  });

  test('ARB: заголовок приложения TEZO, активных CardFlow нет', () {
    final Map<String, Object?> arb =
        jsonDecode(read('lib/l10n/app_ru.arb')) as Map<String, Object?>;
    expect(arb['appTitle'], 'TEZO');
    final List<String> leaks = <String>[];
    for (final MapEntry<String, Object?> entry in arb.entries) {
      if (entry.key.startsWith('@')) continue;
      final Object? value = entry.value;
      if (value is String && value.contains('CardFlow')) {
        leaks.add('${entry.key}: $value');
      }
    }
    expect(leaks, isEmpty, reason: 'CardFlow не должен отображаться в UI');
  });

  test('Android: label TEZO, applicationId сохранён для совместимости', () {
    final String manifest = read('android/app/src/main/AndroidManifest.xml');
    expect(manifest, contains('android:label="TEZO"'));
    final String gradle = read('android/app/build.gradle.kts');
    expect(gradle, contains('namespace = "ru.example.tezo"'));
    expect(gradle, contains('applicationId = "ru.example.cardflow"'));
  });

  test('iOS: display name и bundle name — TEZO, bundle id сохранён', () {
    final String plist = read('ios/Runner/Info.plist');
    expect(
      plist,
      contains('<key>CFBundleDisplayName</key>\n\t<string>TEZO</string>'),
    );
    expect(plist, contains('<key>CFBundleName</key>\n\t<string>TEZO</string>'));
    expect(
      read('ios/Runner.xcodeproj/project.pbxproj'),
      contains('PRODUCT_BUNDLE_IDENTIFIER = ru.example.cardflow;'),
    );
  });

  test('macOS: PRODUCT_NAME TEZO, bundle id и каталог данных сохранены', () {
    final String config = read('macos/Runner/Configs/AppInfo.xcconfig');
    expect(config, contains('PRODUCT_NAME = TEZO'));
    expect(config, contains('PRODUCT_BUNDLE_IDENTIFIER = ru.example.cardflow'));
    expect(
      read('macos/Runner/Base.lproj/MainMenu.xib'),
      contains('<window title="TEZO"'),
    );
  });

  test('Windows: заголовок и VERSIONINFO — TEZO, exe tezo.exe', () {
    expect(
      read('windows/runner/main.cpp'),
      contains('window.Create(L"TEZO", origin, size)'),
    );
    final String rc = read('windows/runner/Runner.rc');
    expect(rc, contains('VALUE "FileDescription", "TEZO" "\\0"'));
    expect(rc, contains('VALUE "InternalName", "tezo" "\\0"'));
    expect(rc, contains('VALUE "OriginalFilename", "tezo.exe" "\\0"'));
    expect(rc, contains('VALUE "ProductName", "TEZO" "\\0"'));
    expect(read('windows/CMakeLists.txt'), contains('set(BINARY_NAME "tezo")'));
  });

  test('Linux: заголовок окна TEZO, application id сохранён', () {
    expect(read('linux/runner/my_application.cc'), contains('"TEZO"'));
    expect(
      read('linux/CMakeLists.txt'),
      contains('set(APPLICATION_ID "ru.example.cardflow")'),
    );
  });

  test('README — активный документ начинается с TEZO', () {
    expect(read('README.md').split('\n').first.trim(), '# TEZO');
  });

  test('формат архива: новый app = TEZO, старый CardFlow принимается', () {
    expect(deckArchiveAppName, 'TEZO');
    expect(deckArchiveLegacyAppName, 'CardFlow');
    expect(isKnownDeckArchiveAppName('TEZO'), isTrue);
    expect(isKnownDeckArchiveAppName('CardFlow'), isTrue);
    expect(isKnownDeckArchiveAppName('OtherApp'), isFalse);
  });
}

/// Корень проекта: поднимается от текущего каталога до pubspec.yaml с tezo.
Directory _projectRoot() {
  Directory directory = Directory.current;
  for (int depth = 0; depth < 6; depth++) {
    final File pubspec = File(p.join(directory.path, 'pubspec.yaml'));
    if (pubspec.existsSync() &&
        RegExp(r'(^|\n)name: tezo(\n|$)')
            .hasMatch(pubspec.readAsStringSync().replaceAll('\r\n', '\n'))) {
      return directory;
    }
    final Directory parent = directory.parent;
    if (parent.path == directory.path) break;
    directory = parent;
  }
  throw StateError('Корень проекта TEZO не найден от ${Directory.current}');
}
