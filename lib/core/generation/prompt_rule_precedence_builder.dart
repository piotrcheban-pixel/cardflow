/// Построитель промпта с жёсткой иерархией правил (UICE, сессия 4).
///
/// Порядок секций фиксирован:
/// `[HARD CONSTRAINT]` → `[EXTRACTION RULES]` → `[PEDAGOGICAL STYLE]` →
/// базовый шаблон TEZO (v13). Дефолтные эвристики базового шаблона не
/// отменяются молча: при конфликте в тексте появляется явная пометка
/// `[UICE OVERRIDE]`, чтобы модель не «добирала» числа/определения, которые
/// пользователь запретил.
library;

import 'package:tezo/core/intent/extraction_pattern.dart';
import 'package:tezo/core/intent/generation_mode.dart';
import 'package:tezo/core/intent/pedagogical_style.dart';
import 'package:tezo/core/intent/user_hard_constraints.dart';

/// Собирает итоговый промпт из ограничений, режима и базового шаблона.
class PromptRulePrecedenceBuilder {
  /// Создаёт построитель.
  const PromptRulePrecedenceBuilder();

  /// Строит промпт.
  String build(
    UserHardConstraints constraints,
    GenerationMode mode,
    String basePromptTemplate, {
    bool includeBaseTemplate = true,
  }) {
    final StringBuffer buffer = StringBuffer()
      ..writeln('[TEZO · UICE RULE PRECEDENCE]')
      ..writeln(
        'Правила ниже имеют приоритет над дефолтными эвристиками TEZO '
        '(широта, добор, дедупликация). Пользовательские ограничения '
        'обязательны; базовый шаблон применяется только в незапрещённой части.',
      )
      ..writeln();

    _writeHardConstraints(buffer, constraints, mode);
    _writeExtractionRules(buffer, constraints, mode);
    _writePedagogicalStyle(buffer, constraints, mode);

    if (!includeBaseTemplate) return buffer.toString();
    buffer
      ..writeln('[BASE TEMPLATE]')
      ..writeln(
        'Ниже — production-шаблон TEZO. Он действует, если не противоречит '
        'секциям выше. При конфликте побеждает секция выше.',
      )
      ..writeln(basePromptTemplate.trim());
    return buffer.toString();
  }

  void _writeHardConstraints(
    StringBuffer buffer,
    UserHardConstraints constraints,
    GenerationMode mode,
  ) {
    buffer.writeln('[HARD CONSTRAINT]');
    var hasRule = false;

    if (constraints.allowedContentTypes.isNotEmpty) {
      hasRule = true;
      buffer.writeln(
        '- РАЗРЕШЕНО ТОЛЬКО: '
        '${constraints.allowedContentTypes.map((c) => _contentLabel(c)).join(', ')}. '
        'Всё остальное запрещено, даже если базовый шаблон требует широты.',
      );
      buffer.writeln(
        '  [UICE OVERRIDE] Блок breadth/покрытия базового шаблона не может '
        'требовать запрещённые типы: пропускай их полностью.',
      );
    }
    if (constraints.allowedContentTypes.contains(
          ContentTypeConstraint.formulas,
        ) &&
        constraints.forcedCardFormat != CardFormat.cloze) {
      hasRule = true;
      final Set<ContentTypeConstraint> allowed =
          constraints.allowedContentTypes;
      // Определение упоминается, только если оно разрешено и не запрещено.
      final bool definitions =
          allowed.contains(ContentTypeConstraint.definitionsOnly) &&
          !constraints.forbiddenContentTypes.contains(
            ContentTypeConstraint.definitionsOnly,
          );
      // OR-набор: числа/даты из allowed не объявляются запрещёнными.
      final List<String> banned = <String>[
        if (!allowed.contains(ContentTypeConstraint.numbers)) 'числа',
        if (!allowed.contains(ContentTypeConstraint.dates)) 'даты',
        'единицы',
        'процедуры',
        'числовые примеры',
      ];
      buffer.writeln(
        '- ФОРМУЛЫ: в ответе разрешена только формула/закон'
        '${definitions ? '/определение' : ''}; ${banned.join(', ')} в ответе '
        'запрещены, если они не являются частью самой формулы.',
      );
    }
    if (constraints.forbiddenContentTypes.isNotEmpty) {
      hasRule = true;
      buffer.writeln(
        '- ЗАПРЕЩЕНО: '
        '${constraints.forbiddenContentTypes.map((c) => _contentLabel(c)).join(', ')}. '
        'Не создавай карточки, ответ которых состоит из запрещённого типа.',
      );
      if (constraints.forbiddenContentTypes.contains(
        ContentTypeConstraint.numbers,
      )) {
        buffer.writeln(
          '  [UICE OVERRIDE] Базовый breadth/dedup-блок TEZO обычно требует '
          'числовые детали — здесь это ОТМЕНЕНО: ни числа, ни количественные '
          'характеристики, ни года в ответах. Числа в вопросе допустимы только '
          'как часть дословной цитаты, если иное не запрещено.',
        );
      }
      if (constraints.forbiddenContentTypes.contains(
        ContentTypeConstraint.definitionsOnly,
      )) {
        buffer.writeln(
          '  [UICE OVERRIDE] Не создавай определений и карточек «что такое…», '
          'даже если базовый шаблон просит ключевые понятия.',
        );
      }
    }
    if (constraints.forcedCardFormat != null) {
      hasRule = true;
      buffer.writeln(
        '- ФОРМАТ КАРТОЧКИ: ${_formatLabel(constraints.forcedCardFormat!)}. '
        'Не меняй формат на вопрос-ответ, если он не совпадает.',
      );
    }
    if (constraints.exactCardCount != null) {
      hasRule = true;
      buffer.writeln(
        '- РОВНО ${constraints.exactCardCount} карточек. Не больше и не меньше. '
        'При нехватке фактов не выдумывай и не дублируй: лучше вернуть меньше '
        'и указать shortfall_reason.',
      );
    }
    if (constraints.countBound != null) {
      hasRule = true;
      buffer.writeln(
        '- ЧИСЛО КАРТОЧЕК: от ${constraints.countBound!.min} до '
        '${constraints.countBound!.max}.',
      );
    }
    if (!constraints.scope.isEmpty) {
      hasRule = true;
      final String include = constraints.scope.includeSegments.isEmpty
          ? 'все, кроме исключённых'
          : '${(constraints.scope.includeSegments.toList()..sort())}';
      final String exclude = constraints.scope.excludeSegments.isEmpty
          ? 'нет'
          : '${(constraints.scope.excludeSegments.toList()..sort())}';
      buffer.writeln(
        '- ОБЛАСТЬ ДОКУМЕНТА: сегменты $include; исключены: $exclude'
        '${constraints.scope.headingQueries.isEmpty ? '' : '; разделы: ${constraints.scope.headingQueries.join(', ')}'}. '
        'Материал вне области не существует для этой задачи; не упоминай его.',
      );
      buffer.writeln(
        '  [UICE OVERRIDE] Базовый шаблон, требующий «полноты документа», '
        'здесь ограничен областью: полнота считается только внутри неё.',
      );
    }
    if (constraints.languagePolicy == LanguagePolicy.keepOriginal) {
      hasRule = true;
      buffer.writeln(
        '- ЯЗЫК: сохраняй язык материала; не переводи карточки на русский, '
        'если материал на другом языке.',
      );
    } else if (constraints.languagePolicy ==
        LanguagePolicy.translateToRussian) {
      hasRule = true;
      buffer.writeln('- ЯЗЫК: переведи материал карточек на русский.');
    }
    if (constraints.suppressTrivialConcepts) {
      hasRule = true;
      buffer.writeln(
        '- ТОЛЬКО СЛОЖНЫЕ МОМЕНТЫ: не создавай базовые/тривиальные карточки '
        '(простые определения, очевидные факты). Тривиальные концепты исключены '
        'из Gold-плана и не добираются.',
      );
    }
    if (constraints.allowMetaQuestions) {
      hasRule = true;
      buffer.writeln(
        '- МЕТА-ВОПРОСЫ РАЗРЕШЕНЫ (например, для защиты лабораторной): '
        'вопросы о ходе работы, приборах, выводах. Организационная '
        'тривиальность (номер работы, страница, объём, оформление отчёта) '
        'по-прежнему запрещена.',
      );
      buffer.writeln(
        '  [UICE OVERRIDE] Правило TEZO «только образовательная ценность» '
        'в части мета-вопросов ослаблено пользователем; остальная часть правила '
        'действует.',
      );
    }
    if (mode == GenerationMode.eli5) {
      hasRule = true;
      buffer.writeln(
        '- СТИЛЬ: объясняй как пятилетнему — короткие фразы, бытовые аналогии, '
        'без терминов без расшифровки. Факты материала не искажай.',
      );
    }
    if (!hasRule) {
      buffer.writeln('- Явных ограничений нет; действует базовый шаблон TEZO.');
    }
    buffer.writeln();
  }

  void _writeExtractionRules(
    StringBuffer buffer,
    UserHardConstraints constraints,
    GenerationMode mode,
  ) {
    final ExtractionPattern? pattern =
        constraints.extractionPattern ??
        (mode.isDeterministicExtraction || mode == GenerationMode.codeFocused
            ? const ExtractionPattern(
                layout: ExtractionSourceLayout.inline,
                verbatimOnly: true,
                pairingStrategy: PairingStrategy.sequential,
              )
            : null);
    if (pattern == null && !mode.isDeterministicExtraction) return;
    final ExtractionPattern effective =
        pattern ?? ExtractionPattern.questionsFirstAnswersLast;
    buffer.writeln('[EXTRACTION RULES]');
    buffer.writeln(
      '- Источник пар: ${effective.layout.name}. Пары строит приложение; '
      'твоя задача — не перефразировать, а проверить/оформить дословно.',
    );
    if (effective.verbatimOnly) {
      buffer.writeln(
        '- VERBATIM: ответ обязан быть дословной подстрокой материала. '
        'Запрещено: перефразировать, сокращать, исправлять орфографию, '
        'объединять факты, «улучшать» формулы или код.',
      );
      buffer.writeln(
        '- Вопрос не должен содержать ответ. Если дословной пары нет — '
        'не создавай карточку.',
      );
    }
    if (mode == GenerationMode.tableComparison) {
      buffer.writeln(
        '- Таблица сравнений: одна карточка = одна ячейка (строка × столбец); '
        'не смешивай ячейки и не пересказывай строку целиком.',
      );
    }
    if (mode == GenerationMode.codeFocused) {
      buffer.writeln(
        '- Код: сохраняй синтаксис, имена функций и параметров символ в символ; '
        'никакого «улучшения» стиля.',
      );
    }
    buffer.writeln();
  }

  void _writePedagogicalStyle(
    StringBuffer buffer,
    UserHardConstraints constraints,
    GenerationMode mode,
  ) {
    buffer.writeln('[PEDAGOGICAL STYLE]');
    buffer.writeln('- Стиль: ${_styleLabel(constraints.pedagogicalStyle)}.');
    switch (constraints.pedagogicalStyle) {
      case PedagogicalStyle.eli5:
        buffer.writeln(
          '- Формулируй вопрос простыми словами; ответ — 1–2 короткие фразы, '
          'без жаргона (термин расшифровывай в скобках).',
        );
        buffer.writeln(
          '- ПРАВИЛО ЖАРГОНА: если используешь термин из списка (энтальпия, '
          'катализ, квазистатический, хлорофилл, фотосистема, хемосмиоз, '
          'энтропия, молярный) — в той же карточке дай аналогию или '
          'объяснение в скобках; иначе переформулируй без термина.',
        );
      case PedagogicalStyle.examConceptual:
        buffer.writeln(
          '- Проверяй определения, классификации, причинно-следственные связи; '
          'формулировки «объясни», «сравни», «почему».',
        );
      case PedagogicalStyle.interviewPractical:
        buffer.writeln(
          '- Проверяй применение: «что будет, если…», «как выбрать…», '
          'практические следствия.',
        );
      case PedagogicalStyle.labDefense:
        buffer.writeln(
          '- Вопросы защиты лабораторной: ход работы, приборы, погрешности, '
          'выводы; без организационной тривиальности.',
        );
      case PedagogicalStyle.childSafe:
        buffer.writeln('- Безопасные примеры, без пугающих деталей.');
      case PedagogicalStyle.neutral:
        buffer.writeln('- Обычный академический тон, как в базовом шаблоне.');
    }
    buffer
      ..writeln('- Режим: ${mode.name}.')
      ..writeln();
  }

  String _contentLabel(ContentTypeConstraint constraint) {
    switch (constraint) {
      case ContentTypeConstraint.numbers:
        return 'числа и количественные данные';
      case ContentTypeConstraint.dates:
        return 'даты';
      case ContentTypeConstraint.formulas:
        return 'формулы';
      case ContentTypeConstraint.codeSnippets:
        return 'фрагменты кода';
      case ContentTypeConstraint.names:
        return 'имена и названия';
      case ContentTypeConstraint.definitionsOnly:
        return 'определения';
      case ContentTypeConstraint.metaQuestions:
        return 'мета-вопросы';
      case ContentTypeConstraint.trivia:
        return 'служебная информация';
      case ContentTypeConstraint.examples:
        return 'примеры';
    }
  }

  String _formatLabel(CardFormat format) {
    switch (format) {
      case CardFormat.questionAnswer:
        return 'вопрос-ответ';
      case CardFormat.cloze:
        return 'cloze (пропуск в дословной цитате)';
      case CardFormat.table:
        return 'строка/ячейка таблицы';
      case CardFormat.verbatimPairs:
        return 'дословная пара без перефразирования';
    }
  }

  String _styleLabel(PedagogicalStyle style) {
    switch (style) {
      case PedagogicalStyle.neutral:
        return 'нейтральный академический';
      case PedagogicalStyle.eli5:
        return 'eli5 (как пятилетнему)';
      case PedagogicalStyle.examConceptual:
        return 'экзаменационный (концептуальный)';
      case PedagogicalStyle.interviewPractical:
        return 'собеседование (практический)';
      case PedagogicalStyle.labDefense:
        return 'защита лабораторной';
      case PedagogicalStyle.childSafe:
        return 'детский безопасный';
    }
  }
}
