/// Детерминированный фильтр карточек по жёстким ограничениям пользователя.
///
/// UICE (`intent_router.dart`) разбирает запрос в [UserHardConstraints]:
/// пользователь может разрешить (`allowedContentTypes`) или запретить
/// (`forbiddenContentTypes`) типы содержимого — числа, даты, формулы, код,
/// имена, определения, мета-вопросы о документе, служебные мелочи, примеры.
/// Карточки приходят от модели позже, поэтому ограничения надо применить к
/// готовым кандидатам. Этим занимается гейт: он **не** переписывает карточки,
/// а только решает, оставить карточку или отклонить её с причиной.
///
/// Семантика (бриф S6-P5.1a, контракт фиксирован):
/// * `allowed` — карточка обязана пройти хотя бы один разрешённый детектор;
/// * `forbidden` — карточка не должна пройти ни один запрещённый детектор;
/// * `forbidden` сильнее `allowed`: формула с числом отклоняется, когда числа
///   запрещены, хотя формула разрешена;
/// * пустой `allowed` при непустом `forbidden` — действует только `forbidden`;
/// * `definitionsOnly` в `allowed` — жёсткое требование: не-определение
///   отбрасывается, даже если прошло другой разрешённый детектор;
/// * пустые оба множества — все карточки остаются в исходном порядке и теми же
///   инстанциями.
///
/// Модуль чистый: только Dart, без Flutter, сети и времени. Результат зависит
/// исключительно от входа — повторный вызов даёт те же `kept`/`rejected` и тот
/// же `evidence` (это держит тест на детерминизм).
///
/// Детекторы намеренно **узкие**: гейт работает поверх карточек, а не документа,
/// поэтому «вопрос 1», «1.», «глава 3», номер карточки и числа внутри формул не
/// считаются числами; одиночная фамилия («Эйнштейн родился в Германии») не
/// считается упоминанием имени — для этого нужно 2+ слова с заглавной буквы.
library;

import 'package:tezo/core/intent/user_hard_constraints.dart';

/// Кандидат в карточку — минимум, который нужен гейту.
final class CardCandidate {
  /// Создаёт кандидата.
  const CardCandidate({
    required this.front,
    required this.back,
    this.cardType,
    this.sourceExcerpt,
  });

  /// Вопрос (лицевая сторона карточки).
  final String front;

  /// Ответ (обратная сторона карточки).
  final String back;

  /// Тип карточки из ответа генерации (`basic`, `definition`, `cloze`, …);
  /// `null` — модель тип не указала.
  final String? cardType;

  /// Дословная цитата материала, из которой собрана карточка.
  final String? sourceExcerpt;

  @override
  String toString() => 'CardCandidate($front)';
}

/// Нарушение ограничения конкретной карточкой.
final class GateViolation {
  /// Создаёт нарушение.
  const GateViolation({
    required this.card,
    required this.violated,
    required this.evidence,
  });

  /// Отклонённая карточка — та же инстанция, что пришла на вход.
  final CardCandidate card;

  /// Какое именно ограничение нарушено.
  final ContentTypeConstraint violated;

  /// Объяснение отказа: непустая детерминированная строка для лога,
  /// диагностики и предпросмотра.
  final String evidence;

  @override
  String toString() => 'GateViolation(${violated.name}: $evidence)';
}

/// Результат фильтрации: сохранённые и отклонённые карточки.
final class FilterResult {
  /// Создаёт результат.
  const FilterResult({required this.kept, required this.rejected});

  /// Карточки, прошедшие ограничения, в исходном порядке.
  final List<CardCandidate> kept;

  /// Отклонённые карточки с причиной, в исходном порядке.
  final List<GateViolation> rejected;
}

/// Фильтр карточек по жёстким ограничениям на тип содержимого.
class ContentTypeGate {
  /// Создаёт гейт; состояния нет — результат зависит только от входа.
  const ContentTypeGate();

  /// Фильтрует [cards] по [constraints].
  ///
  /// Возвращает новый [FilterResult]: `kept` и `rejected` не пересекаются и
  /// сохраняют порядок входа, отклонённая карточка несёт [GateViolation].
  FilterResult filter(
    List<CardCandidate> cards,
    UserHardConstraints constraints,
  ) {
    final List<CardCandidate> kept = <CardCandidate>[];
    final List<GateViolation> rejected = <GateViolation>[];
    for (final CardCandidate card in cards) {
      final GateViolation? violation = _evaluate(card, constraints);
      if (violation == null) {
        kept.add(card);
      } else {
        rejected.add(violation);
      }
    }
    return FilterResult(
      kept: List<CardCandidate>.unmodifiable(kept),
      rejected: List<GateViolation>.unmodifiable(rejected),
    );
  }
}

/// Проверяет одну карточку; `null` — карточка допустима.
///
/// Порядок важен и детерминирован: сначала `forbidden` (в порядке объявления
/// [ContentTypeConstraint]), затем жёсткое требование `definitionsOnly`, затем
/// «хотя бы один allowed». Поэтому `violated` для одного и того же входа всегда
/// один и тот же.
GateViolation? _evaluate(CardCandidate card, UserHardConstraints constraints) {
  final Set<ContentTypeConstraint> forbidden =
      constraints.forbiddenContentTypes;
  for (final ContentTypeConstraint type in ContentTypeConstraint.values) {
    if (!forbidden.contains(type)) continue;
    final String? detail = _detect(type, card);
    if (detail != null) {
      return GateViolation(
        card: card,
        violated: type,
        evidence: '${type.name}: $detail',
      );
    }
  }

  final Set<ContentTypeConstraint> allowed = constraints.allowedContentTypes;
  if (allowed.isEmpty) return null;

  if (allowed.contains(ContentTypeConstraint.definitionsOnly) &&
      !_isDefinition(card)) {
    return GateViolation(
      card: card,
      violated: ContentTypeConstraint.definitionsOnly,
      evidence:
          'definitionsOnly: пользователь разрешил только определения, '
          'а эта карточка определением не является',
    );
  }

  ContentTypeConstraint? firstAllowed;
  for (final ContentTypeConstraint type in ContentTypeConstraint.values) {
    if (!allowed.contains(type)) continue;
    firstAllowed ??= type;
    if (_detect(type, card) != null) return null;
  }
  final ContentTypeConstraint violated = firstAllowed!;
  return GateViolation(
    card: card,
    violated: violated,
    evidence:
        '${violated.name}: карточка не прошла ни один разрешённый '
        'детектор содержимого',
  );
}

/// Запускает детектор [type] для [card]; `null` — признак не найден.
String? _detect(ContentTypeConstraint type, CardCandidate card) =>
    switch (type) {
      ContentTypeConstraint.numbers => _detectNumbers(card),
      ContentTypeConstraint.dates => _detectDates(card),
      ContentTypeConstraint.formulas => _detectFormulas(card),
      ContentTypeConstraint.codeSnippets => _detectCodeSnippets(card),
      ContentTypeConstraint.names => _detectNames(card),
      ContentTypeConstraint.definitionsOnly =>
        _isDefinition(card) ? 'front — определение' : null,
      ContentTypeConstraint.metaQuestions => _detectMetaQuestions(card),
      ContentTypeConstraint.trivia => _detectTrivia(card),
      ContentTypeConstraint.examples => _detectExamples(card),
    };

/// Тексты, по которым работают детекторы содержимого.
List<String> _textsOf(CardCandidate card) => <String>[card.front, card.back];

// ---------------------------------------------------------------------------
// numbers
// ---------------------------------------------------------------------------

/// Число, оставшееся после вычитания формул и служебной нумерации.
final RegExp _numberPattern = RegExp(r'\d+');

/// Математика, внутри которой число — часть формулы, а не факт карточки.
final List<RegExp> _mathPatterns = <RegExp>[
  RegExp(r'\$\$[\s\S]*?\$\$'),
  RegExp(r'\$[^$]*\$'),
  RegExp(r'\\\([\s\S]*?\\\)'),
  RegExp(r'\\\[[\s\S]*?\\\]'),
  RegExp(r'\\[a-zA-Z]+(?:\s*\{[^{}]*\})*'),
  RegExp(r'[_^]\s*(?:\{[^{}]*\}|\\[a-zA-Z]+|[A-Za-zА-Яа-я0-9])'),
];

/// Пункт списка в начале строки: «1. Введение», «2) Обзор».
final RegExp _listMarkerPattern = RegExp(r'^[ \t]*\d+[.)]\s', multiLine: true);

/// Служебная нумерация документа: «вопрос 1», «глава 3», «карточка № 5».
final RegExp _structuralLabelPattern = RegExp(
  r'(?:^|\s)(?:вопрос\p{L}*|вопр\.|карточк\p{L}*|глав\p{L}*|раздел\p{L}*|'
  r'пункт\p{L}*|задани\p{L}*|упражнени\p{L}*|таблиц\p{L}*|рисунк\p{L}*|'
  r'страниц\p{L}*|стр\.)\s*№?\s*\d+\s*\.?',
  unicode: true,
  caseSensitive: false,
);

String? _detectNumbers(CardCandidate card) {
  for (final String text in _textsOf(card)) {
    final String cleaned = _stripStructuralNumbering(_stripMath(text));
    final RegExpMatch? match = _numberPattern.firstMatch(cleaned);
    if (match != null) {
      return 'найдено число «${match.group(0)!}» вне формул и нумерации';
    }
  }
  return null;
}

/// Убирает математику: `$…$`, `\(…\)`, LaTeX-команды и индексы `_`/`^`.
String _stripMath(String text) {
  String result = text;
  for (final RegExp pattern in _mathPatterns) {
    result = result.replaceAll(pattern, ' ');
  }
  return result;
}

/// Убирает служебную нумерацию: пункты списка и «вопрос/глава N».
String _stripStructuralNumbering(String text) => text
    .replaceAll(_listMarkerPattern, ' ')
    .replaceAll(_structuralLabelPattern, ' ');

// ---------------------------------------------------------------------------
// dates
// ---------------------------------------------------------------------------

/// Даты и годы. Значимая часть — всегда группа 1.
final List<RegExp> _datePatterns = <RegExp>[
  RegExp(r'(\d{1,2}\s*[./]\s*\d{1,2}\s*[./]\s*\d{2,4})'),
  RegExp(r'(?:^|[^0-9])((?:19|20)[0-9]{2})(?:[^0-9]|$)'),
  RegExp(
    r'((?:^|\D)\d{1,2}\s+(?:январ|феврал|март|апрел|ма[йя]|июн|июл|август|'
    r'сентябр|октябр|ноябр|декабр)\p{L}*)',
    unicode: true,
    caseSensitive: false,
  ),
  RegExp(
    r'((?:январ|феврал|март|апрел|ма[йя]|июн|июл|август|сентябр|октябр|ноябр|'
    r'декабр)\p{L}*\.?\s+(?:19|20)[0-9]{2})',
    unicode: true,
    caseSensitive: false,
  ),
];

String? _detectDates(CardCandidate card) {
  for (final String text in _textsOf(card)) {
    for (final RegExp pattern in _datePatterns) {
      final RegExpMatch? match = pattern.firstMatch(text);
      if (match == null) continue;
      final String quote = (match.group(1) ?? match.group(0)!).trim();
      return 'найдена дата «$quote»';
    }
  }
  return null;
}

// ---------------------------------------------------------------------------
// formulas
// ---------------------------------------------------------------------------

/// Признаки математической записи.
final List<RegExp> _formulaPatterns = <RegExp>[
  RegExp(r'\$[^$]*\$'),
  RegExp(r'\\\(|\\\)|\\\[|\\\]'),
  RegExp(r'\\[a-zA-Z]{2,}'),
  RegExp(r'[\u0391-\u03C9\u03D0-\u03FF]'),
  RegExp(r'[_^]\s*(?:\{[^{}]*\}|[A-Za-zА-Яа-я0-9])'),
];

String? _detectFormulas(CardCandidate card) {
  for (final String text in _textsOf(card)) {
    for (final RegExp pattern in _formulaPatterns) {
      final RegExpMatch? match = pattern.firstMatch(text);
      if (match == null) continue;
      return 'найден фрагмент формулы «${match.group(0)!.trim()}»';
    }
  }
  return null;
}

// ---------------------------------------------------------------------------
// codeSnippets
// ---------------------------------------------------------------------------

/// Ограждение блока кода.
final RegExp _codeFencePattern = RegExp(r'```');

/// Строка, начинающаяся с ключевого слова языка программирования.
final RegExp _codeKeywordPattern = RegExp(
  r'^[ \t]*(?:def|class|function|fun|fn|void|import|package|public|private|'
  r'protected|static|struct|interface|enum|namespace|return|const|var|let|'
  r'async|await|typedef)\b',
  multiLine: true,
);

/// Строка с отступом кода (4+ пробела или табуляция).
final RegExp _indentedCodeLinePattern = RegExp(
  r'^[ \t]{4,}\S',
  multiLine: true,
);

String? _detectCodeSnippets(CardCandidate card) {
  for (final String text in _textsOf(card)) {
    if (_codeFencePattern.hasMatch(text)) {
      return 'найден блок кода в ограждении ```';
    }
    final RegExpMatch? keyword = _codeKeywordPattern.firstMatch(text);
    if (keyword != null) {
      return 'найдена строка кода «${keyword.group(0)!.trim()}…»';
    }
    if (_indentedCodeLinePattern.allMatches(text).length >= 2) {
      return 'найдено две и более строк кода с отступом';
    }
  }
  return null;
}

// ---------------------------------------------------------------------------
// names
// ---------------------------------------------------------------------------

/// Два и более слова с заглавной буквы подряд: «Галилео Галилей».
final RegExp _nameRunPattern = RegExp(
  r'\p{Lu}\p{Ll}+(?:\s+\p{Lu}\p{Ll}+)+',
  unicode: true,
);

/// Основы стоп-листа: страны, города и общие термины — упоминание географии не
/// делает карточку «карточкой об именах».
const List<String> _nameStopStems = <String>[
  'росси',
  'москв',
  'петербург',
  'германи',
  'европ',
  'америк',
  'ази',
  'африк',
  'кита',
  'япони',
  'франци',
  'англи',
  'великобритани',
  'итали',
  'испани',
  'польш',
  'украин',
  'беларус',
  'казахстан',
  'инди',
  'канад',
  'австрали',
  'бразили',
  'египт',
  'греци',
  'турци',
  'швеци',
  'норвеги',
  'финлянди',
  'дания',
  'нидерланд',
  'швейцари',
  'австри',
  'бельги',
  'португали',
  'мексик',
  'аргентин',
  'лондон',
  'париж',
  'берлин',
  'мадрид',
  'пекин',
  'токио',
  'киев',
  'минск',
  'russia',
  'moscow',
  'germany',
  'europe',
  'america',
  'asia',
  'africa',
  'china',
  'japan',
  'france',
  'england',
  'britain',
  'london',
  'paris',
  'berlin',
  'usa',
  'uk',
];

String? _detectNames(CardCandidate card) {
  for (final String text in _textsOf(card)) {
    for (final RegExpMatch match in _nameRunPattern.allMatches(text)) {
      final String run = match.group(0)!;
      if (_isStopListedName(run)) continue;
      return 'найдено имя собственное «$run»';
    }
  }
  return null;
}

/// Все слова серии входят в стоп-лист (страна, город, термин).
bool _isStopListedName(String run) {
  for (final String word in run.split(RegExp(r'\s+'))) {
    final String lower = word.toLowerCase();
    if (!_nameStopStems.any(lower.startsWith)) return false;
  }
  return true;
}

// ---------------------------------------------------------------------------
// definitionsOnly
// ---------------------------------------------------------------------------

/// Паттерны определения на нормализованном (нижний регистр, без пунктуации)
/// тексте.
final List<RegExp> _definitionPatterns = <RegExp>[
  RegExp(r'(?:^|\s)что\s+тако(?:е|й|го)(?:\s|$)'),
  RegExp(
    r'(?:^|\s)что\s+(?:представляет\s+собой|называют|понимают|означает)(?:\s|$)',
  ),
  RegExp(r'(?:^|\s)дай(?:те)?\s+определени'),
  RegExp(r'(?:^|\s)да(?:й|йте)\s+дефиницию'),
  RegExp(r'(?:^|\s)определ(?:ите|ить|им|яем)(?:\s|$)'),
];

/// Карточка — определение: по `cardType` или по паттерну front.
bool _isDefinition(CardCandidate card) {
  final String? cardType = card.cardType;
  if (cardType != null && cardType.trim().toLowerCase() == 'definition') {
    return true;
  }
  final String front = _normalize(card.front);
  if (front.isEmpty) return false;
  return _definitionPatterns.any((RegExp pattern) => pattern.hasMatch(front));
}

// ---------------------------------------------------------------------------
// metaQuestions
// ---------------------------------------------------------------------------

/// Вопросы о документе и его структуре, а не о предмете.
///
/// `unicode: true` обязателен: без флага `\p{L}` в ECMAScript-регексе Dart не
/// является Unicode-свойством и молча превращается в литерал «p».
final List<RegExp> _metaQuestionPatterns = <RegExp>[
  RegExp(
    r'(?:^|\s)что\s+(?:сказано|говорится|написано|изучается|описывается|'
    r'рассказывается)\s+в(?:\s|$)',
    unicode: true,
  ),
  RegExp(r'(?:^|\s)в\s+(?:пункте|разделе|главе|части)(?:\s|$)', unicode: true),
  RegExp(r'(?:^|\s)вопрос\p{L}*\s*\d+', unicode: true),
  RegExp(
    r'(?:^|\s)о\s+ч[её]м\s+(?:этот|эта|это|данн\p{L}*|настоящ\p{L}*|'
    r'говорится|ид[её]т)',
    unicode: true,
  ),
  RegExp(r'(?:^|\s)как(?:ой|ая|ие|ом|ую)\s+раздел', unicode: true),
  RegExp(r'(?:^|\s)как(?:ая|ой)\s+тема(?:\s|$)', unicode: true),
  RegExp(
    r'(?:^|\s)какие\s+(?:пункты|разделы|этапы)\s+(?:включает|содержит)',
    unicode: true,
  ),
];

String? _detectMetaQuestions(CardCandidate card) => _detectByPatterns(
  card,
  _metaQuestionPatterns,
  (String quote) => 'найден мета-вопрос о документе «$quote»',
);

// ---------------------------------------------------------------------------
// trivia
// ---------------------------------------------------------------------------

/// Служебные детали документа: страницы, автор примера, год издания, объём.
///
/// `unicode: true` — по той же причине, что и в [_metaQuestionPatterns].
final List<RegExp> _triviaPatterns = <RegExp>[
  RegExp(r'(?:^|\s)на\s+какой\s+страниц', unicode: true),
  RegExp(r'(?:^|\s)страниц\p{L}*\s*\d+', unicode: true),
  RegExp(r'(?:^|\s)сколько\s+страниц', unicode: true),
  RegExp(
    r'(?:^|\s)сколько\s+(?:пунктов|работ|заданий|разделов)',
    unicode: true,
  ),
  RegExp(r'(?:^|\s)кто\s+автор', unicode: true),
  RegExp(
    r'(?:^|\s)автор\p{L}*\s+(?:примера|методички|пособия|учебника|книги|'
    r'документа)',
    unicode: true,
  ),
  RegExp(r'(?:^|\s)в\s+каком\s+году', unicode: true),
  RegExp(r'(?:^|\s)какого\s+года', unicode: true),
  RegExp(r'(?:^|\s)издан\p{L}*', unicode: true),
];

String? _detectTrivia(CardCandidate card) => _detectByPatterns(
  card,
  _triviaPatterns,
  (String quote) => 'найден служебный вопрос о документе «$quote»',
);

// ---------------------------------------------------------------------------
// examples
// ---------------------------------------------------------------------------

/// Указание на пример: «например», «к примеру», «example:».
final List<RegExp> _examplePatterns = <RegExp>[
  RegExp(r'(?:^|\s)например(?:\s|$)'),
  RegExp(r'(?:^|\s)к\s+примеру(?:\s|$)'),
  RegExp(r'(?:^|\s)examples?(?:\s|$)'),
];

String? _detectExamples(CardCandidate card) => _detectByPatterns(
  card,
  _examplePatterns,
  (String quote) => 'найдено указание на пример «$quote»',
);

// ---------------------------------------------------------------------------
// общие помощники
// ---------------------------------------------------------------------------

/// Ищет первый шаблон в нормализованных front/back.
String? _detectByPatterns(
  CardCandidate card,
  List<RegExp> patterns,
  String Function(String quote) describe,
) {
  for (final String text in _textsOf(card)) {
    final String normalized = _normalize(text);
    if (normalized.isEmpty) continue;
    for (final RegExp pattern in patterns) {
      final RegExpMatch? match = pattern.firstMatch(normalized);
      if (match == null) continue;
      return describe(match.group(0)!.trim());
    }
  }
  return null;
}

/// Нормализация: нижний регистр, `ё` → `е`, пунктуация → пробел.
///
/// Нужна, чтобы «Вопрос 1.» и «Вопрос 1» совпадали, а `\b` (в ECMAScript он
/// ASCII-only и для кириллицы не работает) не требовался вовсе.
String _normalize(String value) {
  final String lower = value.toLowerCase().replaceAll('ё', 'е');
  final String spaced = lower.replaceAll(
    RegExp(r'[^\p{L}\p{N}]+', unicode: true),
    ' ',
  );
  return spaced.replaceAll(RegExp(r'\s+'), ' ').trim();
}
