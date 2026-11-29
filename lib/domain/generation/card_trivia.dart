/// Детерминированная проверка образовательной ценности карточки.
///
/// Зачем отдельное правило (итерация «Качество карточек и изображения»).
/// Владелец получил в колоде вопросы, которые не проверяют знание предмета:
/// «Под каким номером в журнале работа?», «На какой странице лабораторная
/// работа?», «Сколько пунктов содержит методичка?». Промпт `gen-ru-v11`
/// запрещает их прямо (Правило 8), но модель может ответить по шаблону —
/// например, увидев в материале номера страниц и оглавление. Поэтому запрет
/// дублируется **локальным** правилом: такие карточки не попадают в колоду, а
/// их место занимает добор (он не ослабляет фильтр, а ищет новые полезные
/// аспекты материала).
///
/// Модуль чистый (без Flutter и сети): правило одно для legacy-пути и пути v3.
///
/// Важно: правило узкое. Под запрет попадают вопросы **о документе** (номер,
/// страница, название, объём, порядок, оформление), а не вопросы о предмете,
/// даже если в них есть слово «сколько» или «как называется»:
/// «Как называется прибор для измерения силы тока?» — законная карточка.
library;

/// Причина, по которой карточка признана служебной (не образовательной).
enum CardTriviaReason {
  /// Не служебная карточка.
  none,

  /// Номер работы/страницы/раздела/пункта/таблицы/рисунка в документе.
  documentNumber,

  /// Название документа, авторы, вуз, год, титульный лист.
  documentIdentity,

  /// Объём документа: сколько страниц/пунктов/работ/разделов.
  documentVolume,

  /// Порядок расположения разделов в документе.
  documentOrder,

  /// Требования к оформлению отчёта (поля, шрифт, чернила).
  reportFormatting,

  /// Мета-вопрос о документе: «что говорится в разделе», «о чём эта работа».
  metaQuestion,
}

/// Итог проверки карточки.
class CardTriviaVerdict {
  /// Создаёт вердикт.
  const CardTriviaVerdict(this.reason);

  /// Карточка образовательная.
  static const CardTriviaVerdict none = CardTriviaVerdict(
    CardTriviaReason.none,
  );

  /// Причина отказа.
  final CardTriviaReason reason;

  /// true — карточку нельзя ставить в колоду.
  bool get isTrivia => reason != CardTriviaReason.none;

  @override
  String toString() => 'CardTriviaVerdict(${reason.name})';
}

/// Существительные документа, рядом с которыми вопрос становится служебным.
const String _documentNouns =
    r'(документ\p{L}*|файл\p{L}*|методичк\p{L}*|пособи\p{L}*|журнал\p{L}*|'
    r'лабораторн\p{L}*\s+работ\p{L}*|данн\p{L}*\s+работ\p{L}*|'
    r'эт\p{L}*\s+работ\p{L}*|методическ\p{L}*\s+указани\p{L}*)';

/// Объём документа: только структурные единицы, а не «работа» вообще
/// («Сколько опытов включает работа?» — законный вопрос о методике).
const String _documentParts =
    r'(страниц\p{L}*|пункт\p{L}*|раздел\p{L}*|таблиц\p{L}*|рисунк\p{L}*|'
    r'задани\p{L}*|вопрос\p{L}*|'
    r'лабораторн\p{L}*\s+работ\p{L}*|'
    r'работ\p{L}*\s+в\s+(журнал\p{L}*|методичк\p{L}*|пособи\p{L}*|сборник\p{L}*))';

/// Начало/конец слова в нормализованном тексте.
///
/// `\b` не годится: в ECMAScript-регексе Dart граница слова считается только по
/// ASCII, поэтому `\bпод` для кириллицы не срабатывает (та же ловушка описана в
/// `card_content_validator.dart`). Нормализованный текст — буквы/цифры/пробелы,
/// поэтому граница слова — пробел или край строки.
const String _start = r'(?:^|\s)';
const String _end = r'(?:\s|$)';

/// Правила «служебный вопрос»: каждое — свой шаблон и своя причина.
final List<({CardTriviaReason reason, RegExp pattern})> _rules =
    <({CardTriviaReason reason, RegExp pattern})>[
      (
        reason: CardTriviaReason.documentNumber,
        pattern: RegExp(
          '$_startпод каким номером$_end|'
          '$_startкакой номер (у|этой|данной|имеет)$_end|'
          '$_startномер (работы|страницы|раздела|пункта|таблицы|рисунка|'
          'варианта)$_end|'
          '$_startна какой страниц\\p{L}*$_end|'
          '$_startна страниц\\p{L}*\\s*\\d|'
          '$_startкакая страниц\\p{L}*$_end|'
          '$_startв каком разделе (находит|располож|описан|написано)',
          unicode: true,
        ),
      ),
      (
        reason: CardTriviaReason.documentVolume,
        pattern: RegExp(
          // Слова перед существительным — целыми словами: тогда совпадение
          // начинается с начала слова, а не с его середины.
          '$_startсколько\\s(?:[^\\s]+\\s){0,6}$_documentParts$_end',
          unicode: true,
        ),
      ),
      (
        reason: CardTriviaReason.documentIdentity,
        pattern: RegExp(
          '$_startкак (называется|озаглавлен\\p{L}*)\\s.{0,40}'
          '$_start$_documentNouns$_end|'
          '$_startкто автор\\p{L}*$_end|'
          '$_startкакой (вуз|университет|кафедр\\p{L}*)$_end|'
          '$_startкакого года$_end|'
          '$_startна каком курсе$_end|'
          '$_startкто (написал|составил)$_end',
          unicode: true,
        ),
      ),
      (
        reason: CardTriviaReason.documentOrder,
        pattern: RegExp(
          '$_start(в каком порядке|в какой последовательности)\\s.{0,50}'
          '$_start(раздел\\p{L}*|работ\\p{L}*|пункт\\p{L}*|материал\\p{L}*)'
          '$_end',
          unicode: true,
        ),
      ),
      (
        reason: CardTriviaReason.reportFormatting,
        pattern: RegExp(
          '$_startкак оформл\\p{L}*|'
          '$_startтребовани\\p{L}* к оформлени\\p{L}*|'
          '$_startкакие поля (должн|следует|нужн)|'
          '$_startкаким шрифтом$_end|'
          '$_startкакими чернилами$_end|'
          '$_startгде подпис\\p{L}*$_end',
          unicode: true,
        ),
      ),
      (
        reason: CardTriviaReason.metaQuestion,
        pattern: RegExp(
          '$_startчто (говорится|сказано|написано|изучается|описывается) '
          'в (данн\\p{L}*|эт\\p{L}*|разделе|работе|журнале|методичк\\p{L}*)'
          '$_end|'
          '$_startо ч[её]м (эта|данная|этот|данный)$_end|'
          '$_startкакие (пункты|разделы|этапы) (включает|содержит)$_end|'
          '$_startкакова цель (данной|этой) работы$_end',
          unicode: true,
        ),
      ),
    ];

/// Проверяет, является ли карточка служебной (без образовательной ценности).
///
/// [front] — вопрос, [back] — ответ (нужен для вопроса о номере, где ответ —
/// просто число), [sectionTitle] — заголовок раздела (вопрос, повторяющий
/// заголовок, тоже не проверяет знание).
CardTriviaVerdict detectCardTrivia({
  required String front,
  String back = '',
  String? sectionTitle,
}) {
  final String text = _normalize(front);
  if (text.isEmpty) return CardTriviaVerdict.none;
  // Длинные вопросы — не служебные: шаблон говорит о короткой формуле вопроса.
  if (text.length <= 200) {
    for (final rule in _rules) {
      if (rule.pattern.hasMatch(text)) {
        return CardTriviaVerdict(rule.reason);
      }
    }
    // «Сколько ...?» с ответом-числом без предметного контекста.
    if (_asksForCount(text) && _isBareNumber(back)) {
      return const CardTriviaVerdict(CardTriviaReason.documentVolume);
    }
  }
  final String? title = sectionTitle == null ? null : _normalize(sectionTitle);
  if (title != null && title.isNotEmpty && _sameSentence(text, title)) {
    return const CardTriviaVerdict(CardTriviaReason.metaQuestion);
  }
  return CardTriviaVerdict.none;
}

bool _asksForCount(String text) =>
    RegExp(r'\bсколько\b', unicode: true).hasMatch(text);

bool _isBareNumber(String value) => RegExp(r'^\s*\d{1,4}\s*$').hasMatch(value);

/// Нормализация: нижний регистр, `ё` → `е`, пунктуация → пробел.
String _normalize(String value) {
  final String lower = value.toLowerCase().replaceAll('ё', 'е');
  final String spaced = lower.replaceAll(
    RegExp(r'[^\p{L}\p{N}]+', unicode: true),
    ' ',
  );
  return spaced.replaceAll(RegExp(r'\s+'), ' ').trim();
}

/// Сравнение «вопрос повторяет заголовок» без пунктуации и регистра.
bool _sameSentence(String a, String b) {
  if (a == b) return true;
  // Заголовок с продолжением: «ЛАБОРАТОРНАЯ РАБОТА №5 · Вопросы к работе».
  return b.startsWith(a) && a.length >= 12;
}
