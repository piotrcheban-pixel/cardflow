/// Построитель промпта с жёсткой иерархией правил (UICE, сессия 6).
///
/// Порядок секций фиксирован:
/// `[HARD CONSTRAINT]` → `[EXTRACTION RULES]` → `[PEDAGOGICAL STYLE]` →
/// базовый шаблон TEZO (production) → `[HARD CONSTRAINT · НАПОМИНАНИЕ]`.
/// Дефолтные эвристики базового шаблона не отменяются молча: при конфликте в
/// тексте появляется явная пометка `[UICE OVERRIDE]`, чтобы модель не
/// «добирала» числа/определения, которые пользователь запретил.
///
/// Напоминание в конце нужно потому, что базовый шаблон длинный: ограничения,
/// стоящие только в начале промпта, модель на длинном контексте соблюдает
/// хуже, чем повторённые непосредственно перед выводом.
///
/// Сессия 6 (DeepSeek): слабые модели плохо выполняют абстрактные запреты и
/// пропускают длинные абзацы в конце промпта. Поэтому правило «только
/// формулы» дано через примеры ХОРОШО/ПЛОХО с объяснением, что пропустит
/// фильтр приложения (ContentTypeGate), а напоминание — короткие строки
/// капсом, по одной на ограничение.
library;

import 'package:tezo/core/intent/extraction_pattern.dart';
import 'package:tezo/core/intent/generation_mode.dart';
import 'package:tezo/core/intent/pedagogical_style.dart';
import 'package:tezo/core/intent/user_hard_constraints.dart';

/// Собирает итоговый промпт из ограничений, режима и базового шаблона.
class PromptRulePrecedenceBuilder {
  /// Создаёт построитель.
  const PromptRulePrecedenceBuilder();

  /// Префикс строк-уточнений внутри секции (не попадают в напоминание).
  static const String _detailIndent = '  ';

  /// Строит промпт.
  String build(
    UserHardConstraints constraints,
    GenerationMode mode,
    String basePromptTemplate, {
    bool includeBaseTemplate = true,
  }) {
    final List<String> hardRules = _hardConstraintLines(constraints, mode);

    final StringBuffer buffer = StringBuffer()
      ..writeln('[TEZO · UICE RULE PRECEDENCE]')
      ..writeln(
        'Порядок приоритета: [HARD CONSTRAINT] → [EXTRACTION RULES] → '
        '[PEDAGOGICAL STYLE] → [BASE TEMPLATE]. При конфликте побеждает '
        'секция выше. Ограничения пользователя обязательны и отменяют '
        'противоречащие им эвристики базового шаблона: широту охвата, добор '
        'до целевого числа карточек, приоритеты блока <coverage>.',
      )
      ..writeln(
        'Не отменяются никогда: запрет выдумывать факты, запрет дублей, '
        'запрет ответа в вопросе, запрет служебных вопросов (кроме явно '
        'разрешённых ниже), формат JSON и схема карточки.',
      )
      ..writeln();

    buffer.writeln('[HARD CONSTRAINT]');
    if (hardRules.isEmpty) {
      buffer.writeln('- Явных ограничений нет; действует базовый шаблон TEZO.');
    } else {
      for (final String line in hardRules) {
        buffer.writeln(line);
      }
    }
    buffer.writeln();

    _writeExtractionRules(buffer, constraints, mode);
    _writePedagogicalStyle(buffer, constraints, mode);

    if (includeBaseTemplate) {
      buffer
        ..writeln('[BASE TEMPLATE]')
        ..writeln(
          'Ниже — production-шаблон TEZO. Он действует, если не противоречит '
          'секциям выше. При конфликте побеждает секция выше.',
        )
        ..writeln(basePromptTemplate.trim());
    }

    // Напоминание добавляется и без базового шаблона: production UICE собирает
    // `<rules>` отдельно (`includeBaseTemplate=false`) и ставит его перед
    // изменяемым хвостом. Иначе блок «в конце» не доходит до модели.
    final List<String> reminder = _reminderLines(constraints, mode);
    if (reminder.isNotEmpty) {
      if (includeBaseTemplate) buffer.writeln();
      buffer.writeln('[HARD CONSTRAINT · НАПОМИНАНИЕ]');
      for (final String line in reminder) {
        buffer.writeln(line);
      }
    }
    return buffer.toString();
  }

  /// Режим «только формулы»: back проверяет фильтр приложения.
  ///
  /// В cloze формула стоит в пропуске front, а back пустой, поэтому правило
  /// чистого back к нему не применяется.
  bool _isFormulaMode(UserHardConstraints constraints) =>
      constraints.allowedContentTypes.contains(
        ContentTypeConstraint.formulas,
      ) &&
      constraints.forcedCardFormat != CardFormat.cloze;

  /// Короткие строки напоминания: 1–2 предложения капсом на ограничение.
  List<String> _reminderLines(
    UserHardConstraints constraints,
    GenerationMode mode,
  ) {
    final List<String> lines = <String>[];
    final Set<ContentTypeConstraint> allowed = constraints.allowedContentTypes;
    final bool formulaMode = _isFormulaMode(constraints);
    if (allowed.isNotEmpty && !(formulaMode && allowed.length == 1)) {
      lines.add(
        'СТОП. ТОЛЬКО '
        '${allowed.map(_contentLabel).join(', ').toUpperCase()}. '
        'ДРУГУЮ КАРТОЧКУ УДАЛИ.',
      );
    }
    final Iterable<ContentTypeConstraint> forbidden =
        constraints.forbiddenContentTypes;
    if (forbidden.isNotEmpty) {
      lines.add(
        'БЕЗ: ${forbidden.map(_contentLabel).join(', ').toUpperCase()}. '
        'КАРТОЧКУ С НИМИ УДАЛИ.',
      );
    }
    if (constraints.forcedCardFormat != null) {
      final String cardType = constraints.forcedCardFormat == CardFormat.cloze
          ? 'cloze'
          : 'basic';
      lines.add('У ВСЕХ КАРТОЧЕК card_type "$cardType".');
    }
    if (constraints.exactCardCount != null) {
      lines.add(
        'НЕ БОЛЬШЕ <cards> ИЗ <task> (БЕЗ <task> — НЕ БОЛЬШЕ '
        '${constraints.exactCardCount}). МЕНЬШЕ МОЖНО, С shortfall_reason.',
      );
    }
    if (constraints.countBound != null) {
      lines.add(
        'НЕ БОЛЬШЕ <cards> ИЗ <task> (БЕЗ <task> — НЕ БОЛЬШЕ '
        '${constraints.countBound!.max}).',
      );
    }
    if (!constraints.scope.isEmpty) {
      lines.add('ТОЛЬКО МАТЕРИАЛ ИЗ ОБЛАСТИ ДОКУМЕНТА, УКАЗАННОЙ ВЫШЕ.');
    }
    if (constraints.languagePolicy == LanguagePolicy.keepOriginal) {
      lines.add('FRONT И BACK — НА ЯЗЫКЕ МАТЕРИАЛА, НЕ ПЕРЕВОДИ.');
    } else if (constraints.languagePolicy ==
        LanguagePolicy.translateToRussian) {
      lines.add('FRONT И BACK — НА РУССКОМ.');
    }
    if (constraints.suppressTrivialConcepts) {
      lines.add('БЕЗ БАЗОВЫХ ОПРЕДЕЛЕНИЙ И ОЧЕВИДНЫХ ФАКТОВ.');
    }
    if (mode == GenerationMode.eli5) {
      lines.add('ПРОСТЫЕ СЛОВА, КАК ДЛЯ ПЯТИЛЕТНЕГО.');
    }
    // Формулы — последними: строку прямо перед выводом модель соблюдает
    // надёжнее всего.
    if (formulaMode) {
      final String target = allowed.length > 1
          ? 'КАРТОЧЕК С ФОРМУЛОЙ'
          : 'КАЖДОЙ КАРТОЧКИ';
      lines
        ..add(
          'СТОП. ЕЩЁ РАЗ ПРОВЕРЬ BACK $target: ТАМ НЕ ДОЛЖНО БЫТЬ '
          'ЧИСЕЛ-ЗНАЧЕНИЙ, ЕДИНИЦ (В, А, МОЛЬ) И РЕАКЦИЙ — ТОЛЬКО БУКВЫ И '
          'ЗНАКИ ФОРМУЛЫ (СТЕПЕНЬ ИЛИ ИНДЕКС ВРОДЕ ^2 И _0 МОЖНО).',
        )
        ..add(
          'КАРТОЧКУ С ЧИСЛОМ ИЛИ ЕДИНИЦЕЙ УДАЛИ: ЛУЧШЕ 3 ЧИСТЫЕ ФОРМУЛЫ, ЧЕМ '
          '10 С ЧИСЛАМИ.',
        );
    }
    return lines;
  }

  List<String> _hardConstraintLines(
    UserHardConstraints constraints,
    GenerationMode mode,
  ) {
    final List<String> lines = <String>[];

    if (constraints.allowedContentTypes.isNotEmpty) {
      lines
        ..add(
          '- РАЗРЕШЕНО ТОЛЬКО: '
          '${constraints.allowedContentTypes.map(_contentLabel).join(', ')}. '
          'Карточки другого содержания не создавай, даже если базовый шаблон '
          'требует широты.',
        )
        ..add(
          '$_detailIndent[UICE OVERRIDE] Элементы <coverage> и порядок отбора '
          'фактов базового шаблона не могут требовать запрещённые типы: '
          'пропускай такие элементы полностью и не добирай ими число карточек.',
        );
    }
    if (_isFormulaMode(constraints)) {
      final Set<ContentTypeConstraint> allowed =
          constraints.allowedContentTypes;
      // Определение упоминается, только если оно разрешено и не запрещено.
      final bool definitions =
          allowed.contains(ContentTypeConstraint.definitionsOnly) &&
          !constraints.forbiddenContentTypes.contains(
            ContentTypeConstraint.definitionsOnly,
          );
      final bool code =
          allowed.contains(ContentTypeConstraint.codeSnippets) &&
          !constraints.forbiddenContentTypes.contains(
            ContentTypeConstraint.codeSnippets,
          );
      // OR-набор: числа/даты из allowed остаются отдельными карточками, но
      // внутрь формулы их по-прежнему не подставляют.
      final bool numbers = allowed.contains(ContentTypeConstraint.numbers);
      final List<String> other = <String>[
        if (definitions) 'определение',
        if (code) 'фрагмент кода',
        if (numbers) 'число',
      ];
      final String otherNote = other.isEmpty
          ? ''
          : ' Кроме формул разрешены отдельные карточки, где back — '
                '${other.join(' или ')}.';
      // Примеры даны в LaTeX, как требует базовый шаблон; в Dart `\$` и `\\`
      // экранированы, в промпт попадают `$` и `\`.
      lines
        ..add(
          '- ФОРМУЛЫ: back карточки с формулой — ТОЛЬКО математическое '
          'выражение с буквенными переменными (закон в общем виде). Не '
          'подставляй значения величин, не пиши единицы измерения (В, А, Н, '
          'Дж, К, моль) и не выдавай химические реакции с коэффициентами и '
          'стрелками. Приложение проверяет back автоматическим фильтром: '
          'карточку с подставленным числом, единицей или реакцией оно '
          'отбросит. Вопрос описывает величины словами и не содержит саму '
          'формулу.$otherNote',
        )
        ..add(
          '$_detailIndentЦифры, которые входят в саму формулу, допустимы: '
          'степень, индекс, числовой коэффициент (^2, _0, 1/2). Примеры ниже '
          '— образец формы, а не готовые карточки: формулы бери из материала.',
        )
        ..add(
          '$_detailIndentХОРОШО: back «\$F = ma\$» — чистая формула, фильтр '
          'пропустит.',
        )
        ..add(
          '$_detailIndentХОРОШО: back «\$E_k = \\frac{mv^2}{2}\$» — 2 в степени '
          'и в знаменателе входят в формулу, фильтр пропустит.',
        )
        ..add(
          '$_detailIndentХОРОШО: back «\$E = E^0 + \\frac{RT}{nF} \\ln '
          '\\frac{a_{ox}}{a_{red}}\$» — уравнение Нернста в общем виде, фильтр '
          'пропустит.',
        )
        ..add(
          '$_detailIndentПЛОХО: back «\$F = 5\\ \\text{Н}\$» — число и единица, '
          'фильтр отклонит.',
        )
        ..add(
          '$_detailIndentПЛОХО: back «\$E^0 = +0{,}82\\ \\text{В}\$» — '
          'справочное значение с единицей, фильтр отклонит. Вместо него дай '
          'общую формулу, если она есть в материале.',
        )
        ..add(
          '$_detailIndentПЛОХО: back «\$\\mathrm{2H_2O \\rightarrow O_2 + 4H^+ '
          '+ 4e^-}\$» — химическая реакция с коэффициентами, фильтр отклонит.',
        )
        ..add(
          '$_detailIndentЕсли для факта в материале есть только значение, а '
          'общей формулы нет, — не делай карточку. Лучше верни 3 чистые '
          'формулы, чем 10 с числами: это важнее числа карточек; при нехватке '
          'укажи shortfall_reason "fewFacts".',
        )
        ..add(
          '$_detailIndent[UICE OVERRIDE] Правила базового шаблона о единицах и '
          'десятичной запятой внутри LaTeX к back здесь не применяются: '
          'единиц и значений в back нет.',
        );
    }
    if (constraints.forbiddenContentTypes.isNotEmpty) {
      lines.add(
        '- ЗАПРЕЩЕНО: '
        '${constraints.forbiddenContentTypes.map(_contentLabel).join(', ')}. '
        'Не создавай карточки, ответ которых состоит из запрещённого типа или '
        'держится на нём.',
      );
      final List<String> skippedKinds =
          constraints.forbiddenContentTypes
              .expand(_coverageKinds)
              .toSet()
              .toList()
            ..sort();
      if (skippedKinds.isNotEmpty) {
        lines.add(
          '$_detailIndent[UICE OVERRIDE] Элементы <coverage> видов '
          '${skippedKinds.join(', ')} не закрывай: пользователь их исключил.',
        );
      }
      if (constraints.forbiddenContentTypes.contains(
        ContentTypeConstraint.numbers,
      )) {
        lines.add(
          '$_detailIndent[UICE OVERRIDE] Базовый шаблон отбирает и числовые '
          'факты — здесь это ОТМЕНЕНО: ни чисел, ни количественных '
          'характеристик, ни годов в ответах. Числа в вопросе допустимы '
          'только как часть названия или дословной цитаты, если иное не '
          'запрещено.',
        );
      }
      if (constraints.forbiddenContentTypes.contains(
        ContentTypeConstraint.definitionsOnly,
      )) {
        lines.add(
          '$_detailIndent[UICE OVERRIDE] Не создавай определений и карточек '
          '«что такое…», даже если базовый шаблон ставит понятия и определения '
          'первыми в порядке отбора.',
        );
      }
    }
    if (constraints.forcedCardFormat != null) {
      lines.add(
        '- ФОРМАТ КАРТОЧКИ: ${_formatRule(constraints.forcedCardFormat!)} '
        'Другие значения card_type не используй.',
      );
    }
    if (constraints.exactCardCount != null) {
      final int n = constraints.exactCardCount!;
      lines.add(
        '- ЧИСЛО КАРТОЧЕК: пользователь просит $n. Если в <task> указано '
        '<cards>, это доля этого ответа (приложение распределило $n по '
        'частям) — делай ровно <cards>; без <task> — ровно $n. Больше — '
        'никогда. Меньше — только если разных фактов не хватает: тогда не '
        'выдумывай и не дублируй, а укажи shortfall_reason.',
      );
    }
    if (constraints.countBound != null) {
      final int min = constraints.countBound!.min;
      final int max = constraints.countBound!.max;
      lines.add(
        '- ЧИСЛО КАРТОЧЕК: от $min до $max на всю колоду. Если в <task> '
        'указано <cards>, делай ровно <cards>; без <task> — не больше $max и '
        'не меньше $min, если хватает разных фактов (иначе укажи '
        'shortfall_reason).',
      );
    }
    if (!constraints.scope.isEmpty) {
      final String include = constraints.scope.includeSegments.isEmpty
          ? 'все, кроме исключённых'
          : (constraints.scope.includeSegments.toList()..sort()).join(', ');
      final String exclude = constraints.scope.excludeSegments.isEmpty
          ? 'нет'
          : (constraints.scope.excludeSegments.toList()..sort()).join(', ');
      final String headings = constraints.scope.headingQueries.isEmpty
          ? ''
          : '; разделы: ${constraints.scope.headingQueries.join(', ')}';
      lines
        ..add(
          '- ОБЛАСТЬ ДОКУМЕНТА: сегменты: $include; исключены: $exclude'
          '$headings. Карточки только по материалу внутри области; материал '
          'вне её — не источник фактов и не упоминается в карточках.',
        )
        ..add(
          '$_detailIndent[UICE OVERRIDE] Требование базового шаблона покрыть '
          'материал и элементы <coverage> действует только внутри области. '
          'Если внутри области фактов меньше цели — shortfall_reason '
          '"fewFacts", а не добор из других разделов.',
        );
    }
    if (constraints.languagePolicy == LanguagePolicy.keepOriginal) {
      lines.add(
        '- ЯЗЫК: front, back, hint и tags пиши на языке материала; не '
        'переводи на русский. source_excerpt — дословно на языке оригинала; '
        'image.query и image.fallback_query — всегда на английском.',
      );
    } else if (constraints.languagePolicy ==
        LanguagePolicy.translateToRussian) {
      lines.add(
        '- ЯЗЫК: front, back, hint и tags — на русском, даже если материал на '
        'другом языке. Не переводи изучаемые иностранные слова и термины, '
        'имена собственные, формулы и код. source_excerpt остаётся дословной '
        'цитатой на языке оригинала; image.query — на английском.',
      );
    }
    if (constraints.suppressTrivialConcepts) {
      lines.add(
        '- ТОЛЬКО СЛОЖНЫЕ МОМЕНТЫ: не создавай карточки о базовых '
        'определениях и очевидных фактах, известных на вводном уровне '
        'предмета. Тривиальные элементы <coverage> не закрывай и не добирай '
        'ими число карточек: при нехватке сложных фактов укажи '
        'shortfall_reason "fewFacts".',
      );
    }
    if (constraints.allowMetaQuestions) {
      lines
        ..add(
          '- МЕТА-ВОПРОСЫ РАЗРЕШЕНЫ (например, для защиты лабораторной): '
          'цель работы, ход эксперимента, используемые приборы и их '
          'назначение, обработка результатов, выводы. Организационная '
          'тривиальность (номер работы, страница, объём, оформление отчёта, '
          'сроки, баллы) по-прежнему запрещена.',
        )
        ..add(
          '$_detailIndent[UICE OVERRIDE] Правило базового шаблона о '
          'служебных сведениях ослаблено пользователем только в части '
          'мета-вопросов о самой работе; остальная часть правила действует.',
        );
    }
    if (mode == GenerationMode.eli5) {
      lines.add(
        '- СТИЛЬ: объясняй как пятилетнему — короткие фразы, бытовые '
        'аналогии, без терминов без расшифровки. Факты материала не искажай.',
      );
    }
    return lines;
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
      '- Источник пар: ${_layoutLabel(effective.layout)}. Пары строит '
      'приложение; твоя задача — не перефразировать, а проверить и '
      'оформить их дословно.',
    );
    if (effective.verbatimOnly) {
      buffer
        ..writeln(
          '- VERBATIM: ответ обязан быть дословной подстрокой материала. '
          'Запрещено: перефразировать, сокращать, исправлять орфографию, '
          'объединять факты, «улучшать» формулы или код.',
        )
        ..writeln(
          '$_detailIndent[UICE OVERRIDE] Правила базового шаблона о длине '
          'back, LaTeX-оформлении и стиле вопроса не применяются к дословному '
          'тексту: копируй как есть, экранируя для JSON только кавычки и '
          'обратные слэши.',
        )
        ..writeln(
          '- Вопрос не должен содержать ответ. Если дословной пары нет — не '
          'создавай карточку.',
        );
    }
    if (mode == GenerationMode.tableComparison) {
      buffer.writeln(
        '- Таблица сравнений: одна карточка = одна ячейка (строка × столбец); '
        'в вопросе назови строку и столбец, в ответе — значение ячейки; не '
        'смешивай ячейки и не пересказывай строку целиком.',
      );
    }
    if (mode == GenerationMode.codeFocused) {
      buffer.writeln(
        '- Код: сохраняй синтаксис, имена функций и параметров символ в '
        'символ; никакого «улучшения» стиля. Код пиши обычным текстом, не в '
        'LaTeX и не в обратных кавычках.',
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
    if (_isFormulaMode(constraints)) {
      // Стиль не должен «размывать» back: иначе слабая модель добавляет в
      // формулу пояснения, значения и единицы, и фильтр отбрасывает карточку.
      buffer.writeln(
        '- Стиль меняет только front и hint. back карточки с формулой — '
        'всегда одна чистая формула без слов, чисел и единиц, как в примерах '
        'ХОРОШО в [HARD CONSTRAINT].',
      );
    }
    buffer.writeln('- Стиль: ${_styleLabel(constraints.pedagogicalStyle)}.');
    switch (constraints.pedagogicalStyle) {
      case PedagogicalStyle.eli5:
        buffer
          ..writeln(
            '- Формулируй вопрос простыми словами; ответ — 1–2 короткие '
            'фразы, без жаргона (термин расшифровывай в скобках).',
          )
          ..writeln(
            '- ПРАВИЛО ЖАРГОНА: если используешь специальный термин '
            '(например, энтальпия, катализ, квазистатический, хлорофилл, '
            'фотосистема, хемиосмос, энтропия, молярный) — в той же карточке '
            'дай аналогию или объяснение в скобках; иначе переформулируй без '
            'термина.',
          );
      case PedagogicalStyle.examConceptual:
        buffer.writeln(
          '- Проверяй определения, классификации, причинно-следственные '
          'связи и условия применимости; формулировки «почему», «чем '
          'отличается», «при каком условии». Ответ — точная формулировка, '
          'которую можно дать на экзамене.',
        );
      case PedagogicalStyle.interviewPractical:
        buffer.writeln(
          '- Проверяй применение: «что будет, если…», «как выбрать…», «в '
          'каком случае лучше…», практические следствия и типичные ошибки. '
          'Меньше определений, больше ситуаций.',
        );
      case PedagogicalStyle.labDefense:
        buffer.writeln(
          '- Вопросы защиты лабораторной: цель и принцип метода, ход работы, '
          'назначение приборов, расчётные формулы, источники погрешностей, '
          'интерпретация результатов, выводы; без организационной '
          'тривиальности.',
        );
      case PedagogicalStyle.childSafe:
        buffer.writeln(
          '- Безопасные примеры: без насилия, крови, пугающих медицинских '
          'подробностей. В image.query — только нейтральные запросы; для '
          'анатомии и болезней — kind "diagram" или "illustration", не '
          '"photo".',
        );
      case PedagogicalStyle.neutral:
        buffer.writeln('- Обычный академический тон, как в базовом шаблоне.');
    }
    buffer
      ..writeln('- Режим: ${mode.name}.')
      ..writeln();
  }

  /// Виды элементов `<coverage>`, которые соответствуют типу содержания.
  List<String> _coverageKinds(ContentTypeConstraint constraint) {
    switch (constraint) {
      case ContentTypeConstraint.numbers:
      case ContentTypeConstraint.dates:
        return const <String>['numeric'];
      case ContentTypeConstraint.formulas:
        return const <String>['formula'];
      case ContentTypeConstraint.definitionsOnly:
        return const <String>['definition'];
      case ContentTypeConstraint.codeSnippets:
      case ContentTypeConstraint.names:
      case ContentTypeConstraint.metaQuestions:
      case ContentTypeConstraint.trivia:
      case ContentTypeConstraint.examples:
        return const <String>[];
    }
  }

  /// Человекочитаемое описание расположения пар в материале.
  ///
  /// Сопоставление идёт по имени значения, чтобы новые значения enum не
  /// ломали сборку: для неизвестных выводится имя как есть.
  String _layoutLabel(ExtractionSourceLayout layout) {
    switch (layout.name) {
      case 'inline':
        return 'вопрос и ответ стоят рядом в тексте (inline)';
      case 'questionsFirstAnswersLast':
        return 'сначала идут все вопросы, ответы — отдельным блоком после них';
      default:
        return 'схема «${layout.name}»';
    }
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

  /// Правило формата с явным значением `card_type` из схемы карточки.
  String _formatRule(CardFormat format) {
    switch (format) {
      case CardFormat.questionAnswer:
        return 'вопрос-ответ — у всех карточек card_type "basic".';
      case CardFormat.cloze:
        return 'cloze — у всех карточек card_type "cloze": front — дословное '
            'предложение материала с пропуском ключевого факта {{c1::…}}, '
            'back — "" или краткое пояснение.';
      case CardFormat.table:
        return 'ячейка таблицы — у всех карточек card_type "basic": одна '
            'карточка = одна ячейка; в front назови строку и столбец, в back — '
            'значение ячейки.';
      case CardFormat.verbatimPairs:
        return 'дословная пара — у всех карточек card_type "basic": front и '
            'back — дословные фрагменты материала без перефразирования.';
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
