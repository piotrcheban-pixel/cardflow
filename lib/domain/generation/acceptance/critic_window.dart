/// Окно текста юнита вокруг цитат карточек для критика (S3-A3).
///
/// Критик P6 получал **весь** `unitText` в каждом батче: в S1/50 это ~13,7 тыс.
/// токенов на вызов, и текст повторялся в каждом запросе. Для проверки одной
/// карточке достаточно фрагмента вокруг её `source_excerpt`.
///
/// Правило: окно — `[начало цитаты − 300, конец цитаты + 300]` символов
/// исходного текста (границы текста обрезаются), пересекающиеся окна
/// объединяются, порядок — по тексту юнита, каждая карточка помечается своим
/// id. Цитата, которой нет в тексте, окна не даёт: карточку с такой цитатой до
/// критика обычно не пускает `SourceProvenanceStage`, а подставлять чужой
/// текст нельзя.
///
/// Поиск цитаты устойчив к регистру, `ё`/`е` и различиям в пробелах/переносах:
/// сначала прямое вхождение, затем слова цитаты через `\s+`, затем самое
/// длинное слово (≥ 4 символов). Окончание совпадения у гибкого поиска шире
/// цитаты, поэтому окно считается по найденному участку, а не по длине цитаты.
library;

import 'dart:math' as math;

/// Радиус окна вокруг цитаты в символах исходного текста.
const int kCriticWindowRadius = 300;

/// Предел полного текста юнита для карточек, чью цитату окно не нашло.
const int kCriticWindowFallbackChars = 4000;

/// Предел цитаты, по которой строится окно (символы).
///
/// `source_excerpt` в схеме A8.4 не ограничен: без предела один длинный ответ
/// модели раздул бы окно и вернул всю экономию. Текст самой цитаты в карточке
/// и так ограничен промптом (`kCriticExcerptLimit` = 1200).
const int kCriticWindowQuoteLimit = 1200;

/// Запрос окна: стабильный id карточки и её цитата-источник.
typedef CriticWindowRequest = ({String id, String excerpt});

/// Одно окно текста юнита: полуинтервал `[start, end)` и id карточек.
final class CriticTextWindow {
  /// Создаёт окно; [cardIds] копируется и становится неизменяемым.
  CriticTextWindow({
    required this.start,
    required this.end,
    required List<String> cardIds,
  }) : cardIds = List<String>.unmodifiable(cardIds);

  /// Начало окна в исходном тексте (включительно).
  final int start;

  /// Конец окна в исходном тексте (исключительно).
  final int end;

  /// Id карточек, чьи цитаты попали в это окно (порядок входа).
  final List<String> cardIds;

  /// Длина окна в символах.
  int get length => end - start;

  /// Текст окна из [unitText].
  String textIn(String unitText) =>
      unitText.substring(start, math.min(end, unitText.length));

  @override
  String toString() => 'CriticTextWindow($start..$end, $cardIds)';
}

/// Окна ±[radius] вокруг цитат карточек [cards] в тексте [unitText].
///
/// Пересекающиеся (и соприкасающиеся) окна объединяются; порядок результата —
/// по тексту. Цитата, не найденная в тексте, окна не добавляет.
List<CriticTextWindow> criticTextWindows(
  String unitText,
  List<CriticWindowRequest> cards, {
  int radius = kCriticWindowRadius,
}) {
  assert(radius >= 0, 'Радиус окна не отрицателен');
  if (unitText.isEmpty || cards.isEmpty) return const <CriticTextWindow>[];

  final List<({int start, int end, int order, String id})> parts =
      <({int start, int end, int order, String id})>[];
  for (var order = 0; order < cards.length; order++) {
    final CriticWindowRequest card = cards[order];
    if (card.id.isEmpty || card.excerpt.trim().isEmpty) continue;
    final ({int start, int end})? located = _locateExcerpt(
      unitText,
      card.excerpt,
    );
    if (located == null) continue;
    final int start = math.max(0, located.start - radius);
    final int end = math.min(unitText.length, located.end + radius);
    if (end <= start) continue;
    parts.add((start: start, end: end, order: order, id: card.id));
  }
  if (parts.isEmpty) return const <CriticTextWindow>[];

  parts.sort((
    ({int start, int end, int order, String id}) left,
    ({int start, int end, int order, String id}) right,
  ) {
    final int byStart = left.start.compareTo(right.start);
    return byStart != 0 ? byStart : left.order.compareTo(right.order);
  });

  final List<CriticTextWindow> merged = <CriticTextWindow>[];
  for (final ({int start, int end, int order, String id}) part in parts) {
    if (merged.isNotEmpty && part.start <= merged.last.end) {
      final CriticTextWindow last = merged.removeLast();
      merged.add(
        CriticTextWindow(
          start: last.start,
          end: math.max(last.end, part.end),
          cardIds: <String>[
            ...last.cardIds,
            if (!last.cardIds.contains(part.id)) part.id,
          ],
        ),
      );
      continue;
    }
    merged.add(
      CriticTextWindow(
        start: part.start,
        end: part.end,
        cardIds: <String>[part.id],
      ),
    );
  }
  return merged;
}

/// Текст окон с XML-метками `<fragment cards="c0 c3">` для промпта критика.
///
/// Если ни одна цитата не найдена (в production недостижимо: provenance не
/// пускает такие карточки), возвращается ограниченный фрагмент начала текста с
/// id всех карточек — критик не должен остаться без материала. Пустой вход —
/// пустая строка.
String buildCriticWindowText(
  String unitText,
  List<CriticWindowRequest> cards, {
  int radius = kCriticWindowRadius,
}) {
  if (unitText.isEmpty || cards.isEmpty) return '';
  final List<CriticTextWindow> windows = criticTextWindows(
    unitText,
    cards,
    radius: radius,
  );
  if (windows.isEmpty) {
    final int headLength = math.min(unitText.length, radius * 2);
    final List<String> ids = <String>[
      for (final CriticWindowRequest card in cards)
        if (card.id.isNotEmpty) card.id,
    ];
    if (ids.isEmpty) return '';
    return '<fragment cards="${_attribute(ids.join(' '))}">\n'
        '${unitText.substring(0, headLength).trim()}\n'
        '</fragment>';
  }
  final StringBuffer buffer = StringBuffer();
  final Set<String> covered = <String>{};
  for (final CriticTextWindow window in windows) {
    final String text = window.textIn(unitText).trim();
    if (text.isEmpty) continue;
    covered.addAll(window.cardIds);
    buffer
      ..writeln('<fragment cards="${_attribute(window.cardIds.join(' '))}">')
      ..writeln(text)
      ..writeln('</fragment>');
  }
  // S3-A3 fix (review): цитата карточки могла быть принята provenance по
  // нормализованному тексту (перенос-дефис/пробелы), а окно её не нашло.
  // Такие карточки обязаны получить материал — иначе критик ставит
  // notFromSource без фрагмента. Даём им полный (ограниченный) текст юнита.
  final List<String> missing = <String>[
    for (final CriticWindowRequest card in cards)
      if (card.id.isNotEmpty && !covered.contains(card.id)) card.id,
  ];
  if (missing.isNotEmpty) {
    final String full = unitText.length <= kCriticWindowFallbackChars
        ? unitText
        : '${unitText.substring(0, kCriticWindowFallbackChars)}…';
    buffer
      ..writeln('<fragment cards="${_attribute(missing.join(' '))}">')
      ..writeln(full.trim())
      ..writeln('</fragment>');
  }
  return buffer.toString().trimRight();
}

/// Находит цитату в исходном тексте: `[start, end)` или `null`.
///
/// Регистр и `ё`/`е` снимаются [foldCriticText] (длина не меняется для
/// русского текста), поэтому смещения годятся для исходных строк.
({int start, int end})? _locateExcerpt(String unitText, String excerpt) {
  final String quote = excerpt.length <= kCriticWindowQuoteLimit
      ? excerpt
      : excerpt.substring(0, kCriticWindowQuoteLimit);
  final String needle = _fold(quote).trim();
  if (needle.isEmpty) return null;
  final String haystack = _fold(unitText);
  final int direct = haystack.indexOf(needle);
  if (direct >= 0) {
    return (
      start: direct,
      end: math.min(direct + needle.length, unitText.length),
    );
  }
  final List<String> words = needle
      .split(RegExp(r'\s+'))
      .where((String word) => word.isNotEmpty)
      .toList();
  if (words.length > 1) {
    final RegExp spaced = RegExp(
      words.map(RegExp.escape).join(r'\s+'),
      caseSensitive: false,
    );
    final RegExpMatch? match = spaced.firstMatch(haystack);
    if (match != null) {
      return (start: match.start, end: match.end);
    }
  }
  if (words.isEmpty) return null;
  final String longest = words.reduce(
    (String left, String right) => left.length >= right.length ? left : right,
  );
  if (longest.length < 4) return null;
  final int at = haystack.indexOf(longest);
  if (at < 0) return null;
  return (start: at, end: math.min(at + longest.length, unitText.length));
}

/// Регистр и `ё` → `е` без изменения длины (нужны смещения исходного текста).
String _fold(String value) => value.toLowerCase().replaceAll('ё', 'е');

String _attribute(String value) => value
    .replaceAll('&', '&amp;')
    .replaceAll('"', '&quot;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;');
