/// Детерминированное назначение карточке раздела материала (P3).
///
/// Промпт `gen-ru-v13` больше не просит модель заполнять `section_id`:
/// идентификатор раздела проставляет приложение. Назначение — чистая функция
/// по нормализованным термам `front + back` и текста разделов; модель не
/// участвует. Домен не зависит от Flutter.
library;

import 'package:cardflow/domain/generation/text/normalize.dart';

/// Раздел материала для назначения (id + заголовок + текст).
final class SectionText {
  /// Создаёт описание раздела.
  const SectionText({required this.id, this.title = '', required this.text});

  /// Стабильный id (`sN`), который попадёт в `section_id`.
  final String id;

  /// Заголовок раздела (тоже участвует в сопоставлении).
  final String title;

  /// Текст раздела.
  final String text;
}

/// Индекс разделов: термы считаются один раз на партию.
final class SectionTextIndex {
  /// Строит индекс из разделов (порядок сохраняется, он же порядок тай-брейка).
  SectionTextIndex(Iterable<SectionText> sections)
    : _sections = List<SectionText>.unmodifiable(sections),
      _terms = <String, Set<String>>{
        for (final SectionText section in sections)
          section.id: normalizeTerms('${section.title} ${section.text}')
              .toSet(),
      };

  final List<SectionText> _sections;
  final Map<String, Set<String>> _terms;

  /// true — разделов нет.
  bool get isEmpty => _sections.isEmpty;

  /// id раздела для карточки; `null` — общих термов нет.
  ///
  /// Сравнивается доля термов карточки, найденных в разделе; при равной доле
  /// выигрывает большее число совпадений, затем более ранний раздел.
  String? assign({required String front, required String back}) {
    if (_sections.isEmpty) return null;
    final Set<String> cardTerms = normalizeTerms('$front\n$back').toSet();
    if (cardTerms.isEmpty) return null;
    String? bestId;
    var bestRatio = 0.0;
    var bestMatched = 0;
    for (final SectionText section in _sections) {
      final Set<String> sectionTerms = _terms[section.id] ?? const <String>{};
      var matched = 0;
      for (final String term in cardTerms) {
        if (sectionTerms.contains(term)) matched++;
      }
      if (matched == 0) continue;
      final double ratio = matched / cardTerms.length;
      if (ratio > bestRatio || (ratio == bestRatio && matched > bestMatched)) {
        bestRatio = ratio;
        bestMatched = matched;
        bestId = section.id;
      }
    }
    return bestId;
  }
}
