/// Машинный код причины вердикта карточки (A8.4 + семантические эвристики).
///
/// Код живёт в домене, а не в слое API: его возвращает гейт `CardGate`
/// (TASK «Срез 12», п. 1), он же доезжает до `GenerationReport` и
/// предпросмотра. Правила проверок по-прежнему в `CardValidator`
/// (`lib/api/generation/validation/`), который этот тип только использует.
library;

/// Машинный код причины вердикта (A8.4 + семантические эвристики).
enum CardReasonCode {
  /// Структурно невалидная запись: нет `front`/`back`/`card_type` или они не
  /// строки.
  missingRequiredField('missing_required_field'),

  /// Неизвестный `card_type` (A8.4: `basic | basic_reversed | cloze`;
  /// wire-формат допускает `occlusion`).
  unknownCardType('unknown_card_type'),

  /// Пустой `front` (A8.4: вопрос не пустой).
  emptyFront('empty_front'),

  /// `front` длиннее 500 символов (A8.4).
  frontTooLong('front_too_long'),

  /// `back` длиннее 2000 символов (A8.4).
  backTooLong('back_too_long'),

  /// Для `cloze` нет ни одного пропуска `{{cN::…}}` (A8.4).
  clozeMissing('cloze_missing'),

  /// Теги скорректированы: обрезаны до 3, убраны пустые и `#` (A8.4).
  tagsAdjusted('tags_adjusted'),

  /// Формула не парсится (A8.4). Жёсткий дефект среза 10: карточка с
  /// нечитаемой формулой не идёт в колоду (Q22).
  unparseableLatex('unparseable_latex'),

  /// Ответ (или формула из ответа) целиком содержится во `front` — карточка
  /// проверяет вопрос, в котором уже есть ответ.
  answerInQuestion('answer_in_question'),

  /// Ключевые термы `back` видны во `front` не меньше чем на порог P5.
  ///
  /// Шире [answerInQuestion]: ловит переставленные слова и длинные ответы, не
  /// совпадающие дословно. Правило — `lib/domain/generation/answer_in_front.dart`.
  answerInFront('answer_in_front'),

  /// `source_excerpt` не найден ни в своём unit, ни в других unit-ах прогона.
  ///
  /// Происхождение определяет приложение (`SourceProvenanceStage`), а не поле
  /// `source_unit_id` модели.
  excerptNotInUnit('excerpt_not_in_unit'),

  /// `source_excerpt` найден в тексте другого unit этого прогона.
  ///
  /// Прямое доказательство утечки охвата: цитата относится не к тому unit,
  /// для которого отправлен запрос.
  excerptFromOtherUnit('excerpt_from_other_unit'),

  /// Вопрос несамостоятелен: «этот», «выше», «см. рис.» — без материала
  /// нечитаем.
  questionNotSelfContained('question_not_self_contained'),

  /// Перечисление в карточке больше трёх пунктов: не атомарна.
  notAtomic('not_atomic'),

  /// Пропуск cloze бессмысленный: весь вопрос — пропуск, пустые/повторные
  /// пропуски, нумерация не с `c1`.
  clozeMeaningless('cloze_meaningless'),

  /// Текст не на русском (нет кириллицы при латинице). Жёсткий дефект среза 10
  /// (`TASK.txt` п. 2): карточка не на языке колоды не идёт в колоду (Q22).
  wrongLanguage('wrong_language'),

  /// После нормализации не осталось ни букв, ни цифр хотя бы на одной стороне:
  /// учить нечего (`TASK.txt` срез 10, п. 2). Жёсткий дефект.
  emptyAfterNormalization('empty_after_normalization'),

  /// Цитаты нет, а у единицы знания нет якорей (prompt-only, `kind=topic`):
  /// проверить нечего, карточка помечается «без источника», но остаётся
  /// (`TASK.txt` срез 10, п. 3; Q22).
  quoteUnverified('quote_unverified'),

  /// `quote_ref` не найден в материале — цитата обнулена.
  quoteOutOfRange('quote_out_of_range'),

  /// `quote_ref` найден только после нормализации (пробелы/тире/регистр), но
  /// не буквально: offsets не восстанавливают текст.
  quoteNotLiteral('quote_not_literal'),

  /// `section_id` карточки не из разделов материала.
  sectionUnknown('section_unknown'),

  /// `unit_id` карточки не из единиц батча.
  unitUnknown('unit_unknown'),

  /// Возможный смысловой дубль (срез 13, часть 1): этап Dedup нашёл пару
  /// каскада `SemanticMatcher`, карточка **оставлена** и помечена.
  ///
  /// Это пометка, а не отбрасывание (ARCH §3.4): решение за пользователем в
  /// предпросмотре, `duplicateRate` считает её числом, `cleanRate` — «грязной».
  possibleDuplicate('possible_duplicate'),

  /// Служебный вопрос без образовательной ценности — номер работы в журнале,
  /// страница, название документа, объём методички, оформление отчёта
  /// (итерация «Качество карточек и изображения», `CardTriviaRule`).
  ///
  /// Жёсткий дефект: такая карточка не идёт в колоду, а её место занимает
  /// добор. Причина — `lib/domain/generation/card_trivia.dart`.
  organizationalTrivia('organizational_trivia'),

  /// Почти-дубль другой карточки прогона: тот же факт, сформулированный иначе.
  ///
  /// Жёсткий дефект приёмки (`NearDuplicateCardStage`, P1/ADR-089): карточка не
  /// идёт в колоду, слот возвращается в квоту, недостачу закрывает добор.
  /// Отличается от [possibleDuplicate]: тот — **пометка** уже оставленной
  /// карточки, а здесь карточка отклонена.
  nearDuplicate('near_duplicate'),

  /// Карточка не соответствует жёсткому ограничению пользователя на тип
  /// содержимого (S6-P5.1).
  ///
  /// UICE разбирает «только формулы», «без цифр», «только определения» в
  /// `allowedContentTypes`/`forbiddenContentTypes`; детерминированный гейт
  /// (`lib/core/intent/content_type_gate.dart`, стадия
  /// `ContentTypeGateStage`) отклоняет карточку, если она нарушает правило.
  /// Отказ жёсткий: слот возвращается в квоту, недостачу закрывает добор.
  contentTypeForbidden('content_type_forbidden'),

  /// Семантический критик P6 подтвердил `drop` вторым проходом.
  ///
  /// Не детерминированная причина: карточка структурно валидна, но критик
  /// нашёл её нерелевантной/необоснованной/необразовательной. Слот
  /// возвращается в квоту, недостачу закрывает добор.
  criticRejected('critic_rejected');

  const CardReasonCode(this.wireName);

  /// Машинный код причины.
  final String wireName;

  /// true, если код — причина отбрасывания, а не пометки.
  bool get isRejecting => switch (this) {
    missingRequiredField ||
    unknownCardType ||
    emptyFront ||
    answerInFront ||
    excerptNotInUnit ||
    excerptFromOtherUnit ||
    organizationalTrivia ||
    nearDuplicate ||
    contentTypeForbidden ||
    criticRejected => true,
    _ => false,
  };

  /// true, если код — жёсткий дефект: карточка блокируется (`CardVerdict.blocked`).
  ///
  /// Список задан владельцем (`TASK.txt` срез 10, п. 2): цитата вне материала,
  /// ответ внутри вопроса, чужой язык, пустое после нормализации, нечитаемая
  /// формула. P5 добавляет детектор ответа во front и проверку происхождения —
  /// это тоже жёсткие дефекты: карточка не идёт в колоду, слот забирает добор.
  bool get isBlocking => switch (this) {
    quoteOutOfRange ||
    answerInQuestion ||
    answerInFront ||
    excerptNotInUnit ||
    excerptFromOtherUnit ||
    wrongLanguage ||
    emptyAfterNormalization ||
    unparseableLatex ||
    organizationalTrivia ||
    nearDuplicate ||
    contentTypeForbidden ||
    criticRejected => true,
    _ => false,
  };
}
