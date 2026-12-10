/// Сборка плана адаптивной генерации из материалов приложения (раздел I.11
/// аудита TASK 01).
///
/// Слой между уже существующими моделями (`ParsedDocument`,
/// [GenerationAttachment], `DocumentImage`) и чистым планировщиком:
///
/// 1. строит перечень единиц содержимого [ContentInventory] (документ →
///    раздел → абзац; изображения с привязкой к разделу и странице; вложения
///    страницами);
/// 2. считает фиксированную обвязку запроса (системный промпт, JSON-схема
///    ответа, обёртка пользовательского сообщения) тем же оценщиком, что и
///    планировщик;
/// 3. вызывает [GenerationChunkPlanner.plan] и возвращает [GenerationPlan].
///
/// Ничего не отправляет и не меняет production-путь генерации: подключение к
/// P-проводке — следующий этап. Строка каталога `<images>` берётся из
/// существующего `imageCatalogLine`, поэтому оценка каталога совпадает с
/// форматом реального запроса.
library;

import 'dart:convert';
import 'dart:developer' as developer;

import 'package:tezo/api/generation/card_json_schema.dart';
import 'package:tezo/api/generation/generation_images.dart';
import 'package:tezo/api/generation/generation_prompt.dart';
import 'package:tezo/api/prompts/system_prompt.dart';
import 'package:tezo/domain/generation/content_token_estimator.dart';
import 'package:tezo/domain/generation/content_unit.dart';
import 'package:tezo/domain/generation/document_image.dart';
import 'package:tezo/domain/generation/generation_attachment.dart';
import 'package:tezo/domain/generation/generation_budget.dart';
import 'package:tezo/domain/generation/generation_card_limit.dart';
import 'package:tezo/domain/generation/generation_planning_config.dart';
import 'package:tezo/domain/generation/generation_request_budget.dart';
import 'package:tezo/domain/generation/generation_chunk_planner.dart';
import 'package:tezo/domain/generation/generation_plan.dart';
import 'package:tezo/domain/generation/model_capabilities.dart';
import 'package:tezo/domain/generation/plan/quota_planner.dart';
import 'package:tezo/domain/generation/plan/selected_units.dart';
import 'package:tezo/domain/generation/plan/unit_builder.dart';
import 'package:tezo/domain/generation/prompt_only_request.dart';
import 'package:tezo/domain/generation/token_calibration.dart';
import 'package:tezo/domain/text/parsed_document.dart';

/// Сборщик плана с калиброванным `tokensPerCard` (ADR-040 §9).
///
/// Единственная точка настройки планировщика: предпросмотр и конвейер обязаны
/// строить план этим же builder-ом, иначе числа разойдутся.
GenerationPlanBuilder generationPlanBuilderFor(
  TokenCalibration? calibration, {
  GenerationPlanBuilder base = const GenerationPlanBuilder(),
}) {
  if (calibration == null) return base;
  final GenerationPlanningConfig planning = base.planner.config.planning
      .copyWith(
        tokensPerCard: calibration.tokensPerCard.round().clamp(50, 5000),
        // Калибровка `completion_tokens / принятые карточки` уже включает
        // токены рассуждения (§3.4): отдельный резерв не добавляется.
        reasoningReserveTokens: 0,
      );
  return GenerationPlanBuilder(
    planner: GenerationChunkPlanner(
      estimator: base.estimator,
      config: GenerationChunkPlannerConfig(
        planning: planning,
        retryAllowanceRequests: base.planner.config.retryAllowanceRequests,
      ),
      catalogLineBuilder: base.planner.catalogLineBuilder,
    ),
    quotaDiagnostics: base.quotaDiagnostics,
  );
}

/// Собирает [GenerationPlan] из разобранных документов и вложений.
class GenerationPlanBuilder {
  /// Создаёт сборщик плана.
  const GenerationPlanBuilder({
    this.planner = const GenerationChunkPlanner(),
    this.quotaDiagnostics,
  });

  /// Планировщик (несёт общий оценщик токенов).
  final GenerationChunkPlanner planner;

  /// Диагностический приёмник сообщений планировщика квот (debug).
  ///
  /// Это не пользовательское предупреждение о недоборе: недобор выяснится по
  /// факту в P4. Сюда попадает только «stretch» — квоты выше оценки.
  final void Function(String message)? quotaDiagnostics;

  /// Оценщик единиц содержимого (тот же, что у планировщика).
  ContentTokenEstimator get estimator => planner.estimator;

  /// Квоты заказа по уже выбранным юнитам — без инвентаря и раскладки партий.
  ///
  /// P-путь (ADR-093) отправляет материал из [units] и делит заказ квотами;
  /// `<outline>`-инвентарь ([inventoryOf]) и [GenerationChunkPlanner] ему не
  /// нужны — раньше они строились и выбрасывались. Результат равен последнему
  /// шагу [build] (`planQuotas(units: units.units, requestedCards: …)`),
  /// поэтому качество и количество не меняются, а работа не выполняется.
  PlanResult buildQuotas({
    required SelectedUnits units,
    required int requestedCards,
  }) => planQuotas(units: units.units, requestedCards: requestedCards);

  /// Строит перечень единиц содержимого без вызова планировщика.
  ///
  /// Токены текста и изображений считаются [estimator] (и
  /// [imageTokenModel], если модель его предоставляет): планировщик получает
  /// готовые значения и не создаёт вторую систему оценки.
  ContentInventory inventoryOf({
    required List<ParsedDocument> documents,
    List<GenerationAttachment> attachments = const <GenerationAttachment>[],
    List<DocumentImage> documentImages = const <DocumentImage>[],
    ImageTokenModel? imageTokenModel,
  }) {
    final Map<String, List<DocumentImage>> extraByFile =
        <String, List<DocumentImage>>{};
    for (final DocumentImage image in documentImages) {
      (extraByFile[image.fileName] ??= <DocumentImage>[]).add(image);
    }
    int catalogIndex = 0;
    final List<DocumentUnit> documentUnits = <DocumentUnit>[];
    for (final ParsedDocument parsed in documents) {
      final List<DocumentImage> images = <DocumentImage>[
        ...parsed.images,
        ...?extraByFile.remove(parsed.fileName),
      ];
      documentUnits.add(
        _documentUnit(parsed, images, imageTokenModel: imageTokenModel),
      );
    }
    final List<OrphanImageUnit> orphans = <OrphanImageUnit>[];
    extraByFile.forEach((String fileName, List<DocumentImage> images) {
      for (var index = 0; index < images.length; index++) {
        catalogIndex++;
        orphans.add(
          OrphanImageUnit(
            image: ImageRef(
              id: contentImageId(fileName, index),
              image: images[index],
              tokens: estimator
                  .estimateImage(
                    width: images[index].width,
                    height: images[index].height,
                    bytes: images[index].bytes.length,
                    model: imageTokenModel,
                  )
                  .tokens,
              catalogLineBytes: _catalogLineBytes(images[index], catalogIndex),
              catalogTokens: _catalogLineTokens(images[index], catalogIndex),
            ),
          ),
        );
      }
    });
    return ContentInventory(
      documents: documentUnits,
      attachments: _attachmentUnits(attachments, imageTokenModel),
      orphanImages: orphans,
    );
  }

  /// Строит план генерации по материалам.
  ///
  /// [systemPrompt] и [responseSchema] — фиксированная обвязка: системный
  /// промпт и каноническая JSON-схема ответа. Обёртка пользовательского
  /// сообщения считается существующим `buildGenerationUserContent` (без
  /// материалов и каталога), поэтому оценка совпадает с форматом запроса.
  /// [requestedCards] по умолчанию берётся из пожеланий существующим
  /// `requestedCardCount` — без искусственного среза: заказ сохраняется в
  /// плане, а расхождение с выполнимым количеством отражается предупреждением.
  GenerationPlan build({
    required List<ParsedDocument> documents,
    required ModelCapabilities capabilities,
    List<GenerationAttachment> attachments = const <GenerationAttachment>[],
    List<DocumentImage> documentImages = const <DocumentImage>[],

    /// Выбранные юниты (P1); `null` — построить из [documents] прежним путём.
    ///
    /// P-путь передаёт сюда результат LLM-роутера/legacy-фильтра: квоты и
    /// `<outline>` обязаны считаться по тем же юнитам, которые увидит модель.
    /// Повторный `UnitBuilder` здесь не вызывается, иначе id юнитов разошлись
    /// бы с выбранными.
    SelectedUnits? units,
    String? wishes,
    int? requestedCards,
    String systemPrompt = systemPromptGenRuV13,
    Map<String, Object?> responseSchema = canonicalCardsResponseSchema,
    GenerationOverheadTokens? overhead,
    GenerationBudgetConfig budgetConfig = const GenerationBudgetConfig(),
    NativeInputCount? nativeCount,
    String? inputTokenSource,
  }) {
    final ContentInventory inventory = inventoryOf(
      documents: documents,
      attachments: attachments,
      documentImages: documentImages,
      imageTokenModel: capabilities.imageTokens,
    );
    // P1: смысловые юниты — источник текста и `<outline>` нового пути. Если
    // вызывающий слой уже выбрал юниты (LLM-роутер/legacy-фильтр), повторно
    // документ не разбираем: id обязаны совпасть с выбранными.
    final SelectedUnits selectedUnits =
        units ?? SelectedUnits(units: const UnitBuilder().build(documents));
    final GenerationOverheadTokens fixed =
        overhead ??
        GenerationOverheadTokens(
          systemPromptTokens: estimator.estimateText(systemPrompt),
          schemaTokens: estimator.estimateText(jsonEncode(responseSchema)),
          wrapperTokens: estimator.estimateText(
            buildGenerationUserContent(
              materialsText: '',
              wishes: wishes,
              limit: 999,
              imagesCatalog: '',
            ),
          ),
          outlineTokens: estimator.estimateText(
            units == null
                ? _outlineOf(documents)
                : selectedUnits.renderOutline(),
          ),
          taskTailTokens: estimator.estimateText(_taskTailTemplate),
          fixedBytes: _fixedBytes(
            systemPrompt: systemPrompt,
            responseSchema: responseSchema,
            envelope: buildGenerationUserContent(
              materialsText: '',
              wishes: wishes,
              limit: 999,
              imagesCatalog: '',
            ),
          ),
        );
    // P2: квоты по юнитам. Оценка ёмкости — только для UI; план всегда
    // добирает до N, если пригодный материал есть (capPlanning — предпочтение).
    final int quotaTarget = requestedCards ?? requestedCardCount(wishes) ?? 0;
    // Одна функция квот на обе ветки (ADR-093): лёгкий P-путь не может
    // разойтись с полным планом — эквивалентность структурная, а не по тесту.
    final PlanResult quotaResult = buildQuotas(
      units: selectedUnits,
      requestedCards: quotaTarget,
    );
    if (quotaResult is QuotaPlan && quotaResult.stretchCount > 0) {
      final String message =
          'квоты: stretch=${quotaResult.stretchCount}, '
          'оценка=${quotaResult.estimatedCapacity}, цель=$quotaTarget';
      quotaDiagnostics?.call(message);
      assert(() {
        developer.log(message, name: 'tezo.generation.quota');
        return true;
      }());
    }
    return planner
        .plan(
          inventory: inventory,
          capabilities: capabilities,
          overhead: fixed,
          requestedCards: requestedCards ?? requestedCardCount(wishes),
          budgetConfig: budgetConfig,
          catalogLineBuilder: planner.catalogLineBuilder ?? _catalogLine,
          wishes: wishes,
          nativeCount: nativeCount,
          inputTokenSource: inputTokenSource ?? nativeCount?.source,
        )
        .withPlanData(units: selectedUnits, quotas: quotaResult);
  }

  /// Строит план генерации без материалов (prompt-only, ADR-024).
  ///
  /// Использует **ту же** машинерию, что и план по материалам (§0.11):
  /// [GenerationChunkPlanner] → [InputPlanner] → [OutputBatchPlanner]. Тема
  /// входит в обвязку каждого запроса, распределения по разделам нет;
  /// обёртка здесь считается **без** темы, поэтому двойного счёта нет.
  GenerationPlan buildPromptOnly({
    required PromptOnlyRequest request,
    required ModelCapabilities capabilities,
    String systemPrompt = systemPromptGenRuV13,
    Map<String, Object?> responseSchema = canonicalCardsResponseSchema,
    GenerationOverheadTokens? overhead,
    GenerationBudgetConfig budgetConfig = const GenerationBudgetConfig(),
    NativeInputCount? nativeCount,
    String? inputTokenSource,
  }) {
    assert(!request.isEmpty, 'Prompt-only план требует непустую тему');
    final GenerationOverheadTokens fixed =
        overhead ??
        GenerationOverheadTokens(
          systemPromptTokens: estimator.estimateText(systemPrompt),
          schemaTokens: estimator.estimateText(jsonEncode(responseSchema)),
          wrapperTokens: estimator.estimateText(
            buildGenerationUserContent(
              materialsText: '',
              wishes: null,
              limit: 999,
              imagesCatalog: '',
            ),
          ),
          fixedBytes: _fixedBytes(
            systemPrompt: systemPrompt,
            responseSchema: responseSchema,
            envelope: buildGenerationUserContent(
              materialsText: '',
              wishes: null,
              limit: 999,
              imagesCatalog: '',
            ),
          ),
        );
    return planner.plan(
      inventory: ContentInventory.empty,
      capabilities: capabilities,
      overhead: fixed,
      requestedCards: request.requestedCards,
      allowPromptOnly: true,
      wishes: request.prompt,
      budgetConfig: budgetConfig,
      catalogLineBuilder: planner.catalogLineBuilder,
      nativeCount: nativeCount,
      inputTokenSource: inputTokenSource ?? nativeCount?.source,
    );
  }

  /// Длина строки каталога для изображения (совпадает с `_catalogLine`).
  static int _catalogLineBytes(DocumentImage image, int index) =>
      utf8.encode(_catalogLineBody(image, index)).length;

  /// Байты неподвижной обвязки запроса: промпт + JSON-схема + обёртка.
  ///
  /// Именно эти байты уходят в сериализованный payload наряду с материалами и
  /// base64, поэтому `requestBytes` плана без них занижался (дефект аудита
  /// 7.18.2: оценка 81 КБ против реальных 110 КБ).
  static int _fixedBytes({
    required String systemPrompt,
    required Map<String, Object?> responseSchema,
    required String envelope,
  }) =>
      utf8.encode(systemPrompt).length +
      utf8.encode(jsonEncode(responseSchema)).length +
      utf8.encode(envelope).length;

  /// Токены строки каталога (§3.4: каталог входит в `D`).
  int _catalogLineTokens(DocumentImage image, int index) =>
      estimator.estimateText(_catalogLineBody(image, index));

  /// Тело строки каталога без обёртки `ImageRef`.
  static String _catalogLineBody(DocumentImage image, int index) =>
      imageCatalogLine(image.withId('$kDocumentImageIdPrefix$index'));

  /// Строка каталога `<images>` в формате реального запроса.
  static String _catalogLine(ImageRef image, int index) {
    return imageCatalogLine(
      image.image.withId('$kDocumentImageIdPrefix${index + 1}'),
    );
  }

  /// Хвост `<task>`: изменяемая часть запроса (ADR-040 §7).
  static const String _taskTailTemplate =
      '<task><part>1 из 2</part><focus>s1, s2</focus>'
      '<cards>40</cards></task>';

  /// Компактное оглавление всех заголовков (оценка резерва fragmented).
  static String _outlineOf(List<ParsedDocument> documents) {
    final List<String> titles = <String>[
      for (final ParsedDocument document in documents)
        for (final ParsedSection section in document.sections)
          if (section.title != null && section.title!.trim().isNotEmpty)
            section.title!.trim(),
    ];
    if (titles.isEmpty) return '';
    return 'Оглавление: ${titles.join(' · ')}';
  }

  DocumentUnit _documentUnit(
    ParsedDocument parsed,
    List<DocumentImage> images, {
    required ImageTokenModel? imageTokenModel,
  }) {
    final String documentId = contentDocumentId(parsed.fileName);
    final List<ImageRef> imageRefs = <ImageRef>[
      for (var index = 0; index < images.length; index++)
        ImageRef(
          id: contentImageId(parsed.fileName, index),
          image: images[index],
          sectionId:
              images[index].sectionIndex >= 0 &&
                  images[index].sectionIndex < parsed.sections.length
              ? contentSectionId(documentId, images[index].sectionIndex)
              : null,
          tokens: estimator
              .estimateImage(
                width: images[index].width,
                height: images[index].height,
                bytes: images[index].bytes.length,
                model: imageTokenModel,
              )
              .tokens,
          catalogLineBytes: _catalogLineBytes(images[index], index + 1),
          catalogTokens: _catalogLineTokens(images[index], index + 1),
        ),
    ];
    final List<SectionUnit> sections = <SectionUnit>[
      for (var index = 0; index < parsed.sections.length; index++)
        _sectionUnit(parsed, index, documentId, imageRefs),
    ];
    return DocumentUnit(
      id: documentId,
      fileName: parsed.fileName,
      format: parsed.format,
      pageCount: parsed.metadata.pageCount ?? parsed.metadata.slideCount,
      sections: sections,
      catalog: DocumentCatalog(documentId: documentId, images: imageRefs),
    );
  }

  SectionUnit _sectionUnit(
    ParsedDocument parsed,
    int index,
    String documentId,
    List<ImageRef> images,
  ) {
    final ParsedSection section = parsed.sections[index];
    final String text = parsed.text.substring(section.start, section.end);
    final String sectionId = contentSectionId(documentId, index);
    return SectionUnit(
      id: sectionId,
      index: index,
      title: section.title,
      text: text,
      tokens: estimator.estimateText(text),
      pieces: _pieces(parsed.fileName, sectionId, text, section.start),
      images: <ImageRef>[
        for (final ImageRef image in images)
          if (image.sectionIndex == index) image,
      ],
    );
  }

  /// Делит текст раздела на абзацы, сохраняя точное покрытие.
  ///
  /// Каждый фрагмент включает свой разделитель (пустую строку), поэтому
  /// конкатенация текста фрагментов равна тексту раздела, а `start/end` —
  /// смещения в тексте документа.
  List<TextPiece> _pieces(
    String fileName,
    String sectionId,
    String text,
    int sectionStart,
  ) {
    if (text.isEmpty) return const <TextPiece>[];
    final List<int> ends = <int>[];
    for (final Match match in _paragraphBoundary.allMatches(text)) {
      final int end = match.end;
      if (end > 0 &&
          end < text.length &&
          end > (ends.isEmpty ? 0 : ends.last)) {
        ends.add(end);
      }
    }
    ends.add(text.length);
    final List<TextPiece> pieces = <TextPiece>[];
    var start = 0;
    for (var index = 0; index < ends.length; index++) {
      final int end = ends[index];
      if (end <= start) continue;
      final String pieceText = text.substring(start, end);
      pieces.add(
        TextPiece(
          id: contentTextPieceId(sectionId, index),
          kind: TextPieceKind.paragraph,
          order: index,
          text: pieceText,
          start: sectionStart + start,
          end: sectionStart + end,
          tokens: estimator.estimateText(pieceText),
        ),
      );
      start = end;
    }
    return pieces;
  }

  /// Группирует вложения в единицы: страницы одного файла (groupKey) — вместе.
  List<AttachmentUnit> _attachmentUnits(
    List<GenerationAttachment> attachments,
    ImageTokenModel? imageTokenModel,
  ) {
    final List<String> order = <String>[];
    final Map<String, List<GenerationAttachment>> groups =
        <String, List<GenerationAttachment>>{};
    for (var index = 0; index < attachments.length; index++) {
      final GenerationAttachment attachment = attachments[index];
      final String? groupKey =
          attachment.groupKey == null || attachment.groupKey!.isEmpty
          ? null
          : attachment.groupKey;
      final String key = groupKey ?? 'file:${attachment.fileName}#$index';
      if (!groups.containsKey(key)) {
        order.add(key);
        groups[key] = <GenerationAttachment>[];
      }
      groups[key]!.add(attachment);
    }
    final List<AttachmentUnit> units = <AttachmentUnit>[];
    for (final String key in order) {
      final List<GenerationAttachment> group = groups[key]!;
      final GenerationAttachment first = group.first;
      final String? groupKey = first.groupKey == null || first.groupKey!.isEmpty
          ? null
          : first.groupKey;
      final String unitId = contentAttachmentId(
        first.fileName,
        groupKey: groupKey ?? first.fileName,
      );
      units.add(
        AttachmentUnit(
          id: unitId,
          fileName: first.fileName,
          mediaType: first.mediaType,
          groupKey: groupKey,
          pages: <PageUnit>[
            for (final GenerationAttachment attachment in group)
              PageUnit(
                id: contentPageId(unitId, attachment.pageNumber),
                pageNumber: attachment.pageNumber,
                bytes: attachment.bytes,
                tokens: estimator
                    .estimateImage(
                      bytes: attachment.bytes.length,
                      model: imageTokenModel,
                    )
                    .tokens,
              ),
          ],
        ),
      );
    }
    return units;
  }
}

/// Граница абзаца внутри раздела: пустая строка (как в чанкере).
final RegExp _paragraphBoundary = RegExp(r'\n[ \t]*\n+');
