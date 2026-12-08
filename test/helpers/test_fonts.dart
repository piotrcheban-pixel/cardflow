// Загрузка реальных шрифтов в widget-тесты, где важна метрика текста.
//
// По умолчанию `flutter_test` подменяет шрифты тестовым: каждый глиф шириной
// 1 em. Для проверки переносов это даёт ложные «обрывы посередине слова»
// (Inter уже́ тестового шрифта). REDESIGN-17 (CF-17) проверяет, что обычный
// вариант ответа не рвётся на 150 %, поэтому тест грузит те же Inter/Manrope,
// что и приложение (audit-harness делает то же самое через FontLoader).
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Загружает Inter и Manrope из `assets/fonts`.
Future<void> loadTestFonts() async {
  await _load('Inter', 'assets/fonts/Inter-Variable.ttf');
  await _load('Manrope', 'assets/fonts/Manrope-Variable.ttf');
}

/// Загружает шрифты KaTeX (`flutter_math_fork`), которыми рисуется LaTeX.
///
/// Без них `flutter_test` подменяет глифы тестовым шрифтом с шириной 1 em, и
/// ширина формулы в пикселях не совпадает с продакшеном: тест на переполнение
/// AUD-18-02 (AUD-18-02: 249.9 px формулы при колонке 240 px) не воспроизвёлся
/// бы. Шрифты берутся из pub-кэша; если его нет — тест продолжается без них
/// (формула всё равно рендерится, меняется только метрика).
Future<void> loadMathFonts() async {
  final String? localAppData = Platform.environment['LOCALAPPDATA'];
  final String? pubCache = Platform.environment['PUB_CACHE'];
  if (localAppData == null && pubCache == null) return;
  final Directory hosted = Directory(
    '${pubCache ?? '$localAppData\\Pub\\Cache'}\\hosted\\pub.dev',
  );
  if (!hosted.existsSync()) return;
  final Directory? package = hosted
      .listSync()
      .whereType<Directory>()
      .where(
        (Directory entry) => entry.path
            .split(Platform.pathSeparator)
            .last
            .startsWith('flutter_math_fork-'),
      )
      .firstOrNull;
  if (package == null) return;
  final Directory fonts = Directory('${package.path}\\lib\\katex_fonts\\fonts');
  if (!fonts.existsSync()) return;

  final Map<String, File> preferred = <String, File>{};
  for (final FileSystemEntity entry in fonts.listSync()) {
    if (entry is! File || !entry.path.endsWith('.ttf')) continue;
    final String name = entry.path.split(Platform.pathSeparator).last;
    final String family = name.substring(0, name.indexOf('-'));
    final bool isItalic = name.contains('Italic');
    final bool isRegular = name.contains('Regular');
    final int rank = isRegular ? 0 : (isItalic ? 1 : 2);
    final File? current = preferred[family];
    if (current == null) {
      preferred[family] = entry;
      continue;
    }
    final String currentName = current.path.split(Platform.pathSeparator).last;
    final int currentRank = currentName.contains('Regular')
        ? 0
        : (currentName.contains('Italic') ? 1 : 2);
    if (rank < currentRank) preferred[family] = entry;
  }

  for (final MapEntry<String, File> entry in preferred.entries) {
    final FontLoader loader = FontLoader(
      'packages/flutter_math_fork/${entry.key}',
    );
    loader.addFont(
      Future<ByteData>.value(
        ByteData.sublistView(entry.value.readAsBytesSync()),
      ),
    );
    await loader.load();
  }
}

Future<void> _load(String family, String path) async {
  final File file = File(path);
  if (!file.existsSync()) {
    throw StateError('Шрифт не найден: $path');
  }
  final Uint8List bytes = file.readAsBytesSync();
  final FontLoader loader = FontLoader(family)
    ..addFont(Future<ByteData>.value(ByteData.view(bytes.buffer)));
  await loader.load();
}
