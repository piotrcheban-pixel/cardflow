// CF-07 технический spike: общая обвязка (audit-only, не входит в CI).
//
// Запуск:
//   fvm flutter test tool/cf07_spike --no-pub --update-goldens --tags golden
//
// Пишет PNG и данные в `Redesign/audit/final/cf07/`. Ничего не меняет в
// `lib/`, `test/` и `pubspec.yaml`.
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'soft_hyphenator_prototype.dart';

/// Корень репозитория (по `pubspec.yaml`), не зависит от CWD `flutter test`.
final String kRepoRoot = _findRepoRoot();

String _findRepoRoot() {
  Directory dir = Directory.current;
  for (int depth = 0; depth < 8; depth++) {
    if (File('${dir.path}${Platform.pathSeparator}pubspec.yaml').existsSync()) {
      return dir.path;
    }
    if (dir.parent.path == dir.path) break;
    dir = dir.parent;
  }
  return Directory.current.path;
}

/// Корень артефактов spike.
final String kSpikeRoot = '$kRepoRoot/Redesign/audit/final/cf07';

/// Каталог скриншотов.
final String kShotRoot = '$kSpikeRoot/screenshots';

/// Каталог таблиц/JSON с измерениями.
final String kDataRoot = '$kSpikeRoot/data';

/// Временный каталог для эталонных данных (не в репозитории).
String get kTempRoot {
  final String temp =
      Platform.environment['TEMP'] ??
      Platform.environment['TMPDIR'] ??
      Directory.systemTemp.path;
  return '$temp/cf07_spike';
}

/// Загружает реальные шрифты приложения. По умолчанию — Inter/Manrope/
/// OpenDyslexic; `katex: true` добавляет шрифты формул для LaTeX-рендеров.
Future<void> loadSpikeFonts({
  bool katex = false,
  bool materialIcons = false,
}) async {
  Future<void> load(String family, String path) async {
    final File file = File(path);
    if (!file.existsSync()) {
      throw StateError('Шрифт не найден: $path');
    }
    final Uint8List bytes = file.readAsBytesSync();
    final FontLoader loader = FontLoader(family)
      ..addFont(Future<ByteData>.value(ByteData.view(bytes.buffer)));
    await loader.load();
  }

  await load('Inter', 'assets/fonts/Inter-Variable.ttf');
  await load('Manrope', 'assets/fonts/Manrope-Variable.ttf');
  await load('OpenDyslexic', 'assets/fonts/OpenDyslexic-Regular.otf');
  if (materialIcons) {
    await load(
      'MaterialIcons',
      'C:/Users/piotr/fvm/versions/3.47.9/bin/cache/artifacts/material_fonts/'
          'materialicons-regular.otf',
    );
  }
  if (katex) {
    await _loadKatexFonts();
  }
}

Future<void> _loadKatexFonts() async {
  final String? localAppData = Platform.environment['LOCALAPPDATA'];
  final String? pubCache = Platform.environment['PUB_CACHE'];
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
  for (final FileSystemEntity entry in fonts.listSync()) {
    if (entry is! File || !entry.path.endsWith('.ttf')) continue;
    final String name = entry.path.split(Platform.pathSeparator).last;
    final String family = name.substring(0, name.indexOf('-'));
    final FontLoader loader = FontLoader('packages/flutter_math_fork/$family');
    loader.addFont(
      Future<ByteData>.value(ByteData.sublistView(await entry.readAsBytes())),
    );
    await loader.load();
  }
}

/// Логический размер, DPR и системный масштаб текста.
void setView(
  WidgetTester tester, {
  required Size logicalSize,
  double textScale = 1,
  double? dpr,
}) {
  final double pixelRatio = dpr ?? (logicalSize.width >= 1000 ? 1 : 2);
  tester.view.physicalSize = logicalSize * pixelRatio;
  tester.view.devicePixelRatio = pixelRatio;
  addTearDown(tester.view.reset);
  addTearDown(tester.binding.platformDispatcher.clearTextScaleFactorTestValue);
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
}

/// Снимает всё дерево в `<категория>/<имя>.png` (нужен `--update-goldens`).
Future<void> shoot(WidgetTester tester, String category, String name) async {
  final Directory dir = Directory('$kShotRoot/$category');
  dir.createSync(recursive: true);
  await expectLater(
    find.byType(MaterialApp),
    matchesGoldenFile('$kShotRoot/$category/$name.png'),
  );
}

/// Сохраняет текстовый артефакт в `data/`.
File writeData(String name, String content) {
  final Directory dir = Directory(kDataRoot);
  dir.createSync(recursive: true);
  final File file = File('$kDataRoot/$name');
  file.writeAsStringSync(content);
  return file;
}

/// Стиль вопроса карточки «Классики»: Manrope 700 31/42 (ADR-08/REDESIGN-08).
TextStyle spikeQuestionStyle({String family = 'Manrope'}) => TextStyle(
  fontFamily: family,
  fontSize: 31,
  height: 42 / 31,
  fontWeight: FontWeight.w700,
  letterSpacing: -0.7,
  color: Colors.black,
);

/// Стиль ответа карточки: Inter 400 22/33.
TextStyle spikeAnswerStyle({String family = 'Inter'}) => TextStyle(
  fontFamily: family,
  fontSize: 22,
  height: 33 / 22,
  fontWeight: FontWeight.w400,
  letterSpacing: -0.15,
  color: Colors.black,
);

/// Стиль OpenDyslexic: регулярный, кегль чуть крупнее Inter (так читается).
TextStyle spikeDyslexicStyle() => const TextStyle(
  fontFamily: 'OpenDyslexic',
  fontSize: 24,
  height: 33 / 24,
  fontWeight: FontWeight.w400,
  color: Colors.black,
);

/// Стиль для матрицы: имя шрифта → стиль.
TextStyle spikeStyleFor(String family) => switch (family) {
  'Manrope' => spikeQuestionStyle(),
  'Inter' => spikeAnswerStyle(),
  'OpenDyslexic' => spikeDyslexicStyle(),
  _ => throw ArgumentError('Неизвестный шрифт: $family'),
};

/// Ширина текстовой колонки карточки для ширины окна (фактическая формула
/// `ClassicStudyTheme.cardWidth` + поля `AppSpacing.lg`).
double spikeTextWidth(double windowWidth) {
  final double card;
  if (windowWidth < 600) {
    card = windowWidth - 40;
  } else {
    final double available = windowWidth - 32;
    card = available < 880 ? available : 880;
  }
  return card - 40;
}

/// Метрики одной строки `TextPainter` вместе с позицией разрыва.
class SpikeLine {
  const SpikeLine({
    required this.index,
    required this.start,
    required this.end,
    required this.text,
    required this.left,
    required this.width,
    required this.baseline,
    required this.ascent,
    required this.slack,
    required this.endsWithSoftHyphen,
    required this.startsWithSoftHyphen,
    required this.charBefore,
    required this.charAfter,
    required this.breaksInsideWord,
    required this.nextContinuesWord,
  });

  final int index;
  final int start;
  final int end;
  final String text;
  final double left;
  final double width;
  final double baseline;
  final double ascent;

  /// Свободное место справа до ширины колонки (`maxWidth - (left + width)`).
  final double slack;
  final bool endsWithSoftHyphen;
  final bool startsWithSoftHyphen;
  final String charBefore;
  final String charAfter;
  final bool breaksInsideWord;
  final bool nextContinuesWord;

  Map<String, Object?> toJson() => <String, Object?>{
    'index': index,
    'start': start,
    'end': end,
    'text': text,
    'left': _r(left),
    'width': _r(width),
    'baseline': _r(baseline),
    'slack': _r(slack),
    'endsWithSoftHyphen': endsWithSoftHyphen,
    'startsWithSoftHyphen': startsWithSoftHyphen,
    'charBefore': charBefore,
    'charAfter': charAfter,
    'breaksInsideWord': breaksInsideWord,
    'nextContinuesWord': nextContinuesWord,
  };

  static double _r(double value) => (value * 100).roundToDouble() / 100;
}

bool _isLetter(String ch) {
  if (ch.isEmpty) return false;
  final int code = ch.codeUnitAt(0);
  // Кириллица, латиница, цифры не считаем продолжением «слова» только для
  // определения переноса: цифра — тоже часть слова.
  return (code >= 0x0410 && code <= 0x044F) ||
      (code >= 0x0041 && code <= 0x005A) ||
      (code >= 0x0061 && code <= 0x007A) ||
      (code >= 0x0030 && code <= 0x0039);
}

/// Раскладывает текст и возвращает метрики строк с информацией о разрыве.
List<SpikeLine> probeLines({
  required String text,
  required TextStyle style,
  required double maxWidth,
  TextScaler textScaler = TextScaler.noScaling,
  TextAlign textAlign = TextAlign.start,
  Locale locale = const Locale('ru'),
}) {
  final TextPainter painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: TextDirection.ltr,
    textAlign: textAlign,
    textScaler: textScaler,
    locale: locale,
  );
  painter.layout(maxWidth: maxWidth == 0 ? 1 : maxWidth);
  final List<LineMetrics> metrics = painter.computeLineMetrics();
  final List<SpikeLine> result = <SpikeLine>[];
  for (int index = 0; index < metrics.length; index++) {
    final LineMetrics line = metrics[index];
    final double probeY = line.baseline - line.ascent * 0.45;
    final TextPosition position = painter.getPositionForOffset(
      Offset(line.left + 0.5, probeY),
    );
    final TextRange range = painter.getLineBoundary(position);
    final int start = range.start.clamp(0, text.length);
    final int end = range.end.clamp(0, text.length);
    final String lineText = text.substring(start, end);
    final bool lastLine = index == metrics.length - 1;
    final String charBefore = start < end
        ? lineText.substring(lineText.length - 1)
        : '';
    final String charAfter = end < text.length
        ? text.substring(end, end + 1)
        : '';
    final bool endsWithSh = lineText.endsWith(kSoftHyphen);
    final bool startsWithSh = charAfter == kSoftHyphen;
    final bool breaksInsideWord =
        !lastLine &&
        (endsWithSh || startsWithSh) &&
        (start < end) &&
        end < text.length;
    final String afterBreak = end < text.length
        ? _charAfterForBreak(text, end)
        : '';
    result.add(
      SpikeLine(
        index: index,
        start: start,
        end: end,
        text: lineText,
        left: line.left,
        width: line.width,
        baseline: line.baseline,
        ascent: line.ascent,
        slack: maxWidth - (line.left + line.width),
        endsWithSoftHyphen: endsWithSh,
        startsWithSoftHyphen: startsWithSh,
        charBefore: charBefore,
        charAfter: charAfter,
        breaksInsideWord: breaksInsideWord,
        nextContinuesWord: _isLetter(afterBreak),
      ),
    );
  }
  painter.dispose();
  return result;
}

String _charAfterForBreak(String text, int index) {
  int i = index;
  while (i < text.length && text.codeUnitAt(i) == 0x00AD) {
    i++;
  }
  return i < text.length ? text.substring(i, i + 1) : '';
}

/// Ширина глифа дефиса в стиле (тот же шейпинг, что у строки).
double dashAdvance(TextStyle style, TextScaler textScaler) {
  final TextPainter dash = TextPainter(
    text: TextSpan(text: '-', style: style),
    textDirection: TextDirection.ltr,
    textScaler: textScaler,
    locale: const Locale('ru'),
  )..layout();
  final double width = dash.width;
  dash.dispose();
  return width;
}

/// Строка таблицы TSV.
String tsvRow(List<Object?> cells) =>
    cells.map((Object? cell) => cell?.toString() ?? '').join('\t');

/// Отладочная печать (не `print`, чтобы не ловить `avoid_print`).
void spikeLog(Object? message) => stdout.writeln(message);
