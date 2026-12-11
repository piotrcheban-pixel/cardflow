/// Экран предпросмотра сгенерированных карточек (SPEC A6.8, ADR-015).
///
/// Чекбоксы, инлайн-редактирование front/back, пометки A8.4, импорт всех или
/// выбранных карточек одной транзакцией, частичный успех с повтором упавших
/// фрагментов. Упавшие фрагменты импорт не блокируют, невалидная карточка
/// пропускается сама (fix-gen, Д6). Картинку из файла/поиска можно убрать или
/// заменить до импорта (Д3). Все сообщения — из ARB.
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/cards/card_draft.dart';
import 'package:tezo/domain/generation/card_reason_code.dart';
import 'package:tezo/domain/generation/generated_card.dart';
import 'package:tezo/domain/cards/media_metadata.dart';
import 'package:tezo/domain/generation/generated_card_image.dart';
import 'package:tezo/domain/generation/generated_card_preview.dart';
import 'package:tezo/domain/generation/generation_attachment.dart';
import 'package:tezo/domain/generation/generation_card_store.dart';
import 'package:tezo/domain/generation/generation_error.dart';
import 'package:tezo/domain/generation/generation_failure_reason.dart';
import 'package:tezo/domain/generation/generation_ledger.dart';
import 'package:tezo/domain/generation/completion_verdict.dart';
import 'package:tezo/domain/generation/generation_report.dart';
import 'package:tezo/domain/generation/images/image_stage_models.dart';
import 'package:tezo/domain/generation/generation_result.dart';
import 'package:tezo/domain/generation/generation_result_summary.dart';
import 'package:tezo/domain/generation/generation_plan.dart';
import 'package:tezo/domain/generation/generation_run.dart';
import 'package:tezo/domain/generation/document_gateway.dart'
    show PickedDocument;
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/api/generation/generation_plan_entry.dart';
import 'package:tezo/domain/generation/wishes_scope.dart';
import 'package:tezo/ui/cards/content/card_content_view.dart';
import 'package:tezo/ui/cards/content/card_image_view.dart';
import 'package:tezo/ui/cards/content/latex_text.dart';
import 'package:tezo/ui/components/app_dialogs.dart';
import 'package:tezo/ui/components/app_surfaces.dart';
import 'package:tezo/ui/decks/deck_actions.dart' show showAppMessage;
import 'package:tezo/ui/generation/generation_error_message.dart';
import 'package:tezo/ui/generation/generation_diagnostics_screen.dart';
import 'package:tezo/ui/generation/generation_failure_message.dart';
import 'package:tezo/ui/generation/generation_result_summary.dart';
import 'package:tezo/ui/generation/generation_technical_ui.dart';
import 'package:tezo/ui/generation/preview_image_bytes.dart';
import 'package:tezo/ui/state/app_providers.dart';
import 'package:tezo/ui/theme/app_tokens.dart';

/// Удаляет изображение [image] у карточки [cardId] (сторона [question]).
///
/// CF-40: карточка адресуется стабильным id, изображение — самим объектом
/// (позиция в списке не является идентичностью). Именованные параметры
/// исключают перепутывание индекса карточки и индекса изображения.
typedef _RemoveCardImage = void Function({
  required int cardId,
  required bool question,
  required GeneratedCardImage image,
});

/// Заменяет изображение [image] стороны [question] карточки [cardId].
///
/// `image == null` — добавление в конец стороны (сторона пуста или действие
/// «добавить»), а не позиционная замена.
typedef _ReplaceCardImage = void Function({
  required int cardId,
  required bool question,
  GeneratedCardImage? image,
});

/// Экран предпросмотра.
class GenerationPreviewScreen extends ConsumerStatefulWidget {
  /// Создаёт экран предпросмотра.
  const GenerationPreviewScreen({
    required this.request,
    required this.result,
    super.key,
  });

  /// Исходный запрос (провайдер/модель/колода).
  final GenerationRunRequest request;

  /// Результат генерации (может обновиться после повтора).
  final GenerationRunResult result;

  @override
  ConsumerState<GenerationPreviewScreen> createState() =>
      _GenerationPreviewScreenState();
}

/// Редактируемая карточка предпросмотра.
///
/// CF-40: у карточки есть стабильный [id], который присваивается один раз при
/// создании и переживает перестройку списка (`_rebuildCards`) и повтор
/// упавших фрагментов. Действия с изображениями адресуют карточку по [id], а
/// не по её позиции в списке.
class _EditableCard {
  _EditableCard(this.original, {required this.id})
    : front = TextEditingController(text: original.front),
      back = TextEditingController(text: original.back),
      questionImages = List<GeneratedCardImage>.of(original.questionImages),
      answerImages = List<GeneratedCardImage>.of(original.answerImages),
      selected = true;

  /// Стабильная идентичность карточки в пределах экрана предпросмотра.
  final int id;

  final GeneratedCard original;
  final TextEditingController front;
  final TextEditingController back;
  bool selected;

  /// Изображения лицевой стороны (вопрос) — независимо от ответа (7.19).
  List<GeneratedCardImage> questionImages;

  /// Изображения обратной стороны (ответ).
  List<GeneratedCardImage> answerImages;

  void dispose() {
    front.dispose();
    back.dispose();
  }

  /// Есть ли изображения хотя бы у одной стороны.
  bool get hasImages => questionImages.isNotEmpty || answerImages.isNotEmpty;

  /// Карточка с текущими правками пользователя.
  GeneratedCard toCard() {
    // Если изображение выбрано/заменено вручную, пометки о ненайденной картинке
    // больше не актуальны (fix-gen, Д3).
    final List<CardIssueCode> issues = hasImages
        ? original.issues
              .where(
                (CardIssueCode issue) =>
                    issue != CardIssueCode.imageNotFound &&
                    issue != CardIssueCode.imageIdUnknown,
              )
              .toList(growable: false)
        : original.issues;
    return GeneratedCard(
      front: front.text.trim(),
      back: back.text.trim(),
      cardType: original.cardType,
      hint: original.hint,
      tags: original.tags,
      sourceExcerpt: original.sourceExcerpt,
      sourceFile: original.sourceFile,
      sourceAnchorText: original.sourceAnchorText,
      sourceAnchorSection: original.sourceAnchorSection,
      issues: issues,
      imageQuery: original.imageQuery,
      imageFallbackQuery: original.imageFallbackQuery,
      imageKind: original.imageKind,
      imageSide: original.imageSide,
      questionImages: List<GeneratedCardImage>.unmodifiable(questionImages),
      answerImages: List<GeneratedCardImage>.unmodifiable(answerImages),
      isOcclusion: original.isOcclusion,
      occlusionJson: original.occlusionJson,
    );
  }
}

class _GenerationPreviewScreenState
    extends ConsumerState<GenerationPreviewScreen> {
  late GenerationRunResult _result;
  final List<_EditableCard> _cards = <_EditableCard>[];
  bool _retrying = false;
  bool _importing = false;

  /// P4 (ADR-090): технические детали (токены, ёмкость материала, этапы,
  /// пометки) показываются только если флаг включён. По умолчанию скрыты —
  /// пользователь видит прогресс, действия и реальные ошибки.
  bool get _technicalUi => ref.watch(generationTechnicalUiProvider);

  /// Счётчик стабильных id карточек (CF-40).
  ///
  /// id присваивается при создании `_EditableCard` и не зависит от позиции:
  /// после повтора упавших фрагментов список может перестроиться.
  int _nextCardId = 0;

  /// Ограничение пожеланий, применённое к материалу запуска.
  ///
  /// Считается один раз: `widget.request` на экране неизменяем, а повторное
  /// сужение пересобирало бы текст документа на каждую перерисовку.
  late final ScopedDocuments _scopedDocuments = scopeDocumentsForRun(
    widget.request,
  );

  /// Был ли у прогона материал-источник (CF-20).
  ///
  /// Prompt-only прогон (только тема/пожелания) не имеет якорей и цитат, и
  /// пометка «Без источника» на его карточках — технический шум, а не
  /// отсутствие источника у карточки.
  late final bool _hasMaterials =
      widget.request.documents.isNotEmpty ||
      widget.request.images.isNotEmpty ||
      widget.request.documentImages.isNotEmpty;

  @override
  void initState() {
    super.initState();
    _result = widget.result;
    _rebuildCards(merge: false);
  }

  @override
  void dispose() {
    for (final _EditableCard card in _cards) {
      card.dispose();
    }
    super.dispose();
  }

  /// Перестраивает список по результату, сохраняя правки старых карточек.
  void _rebuildCards({required bool merge}) {
    final List<_EditableCard> previous = List<_EditableCard>.of(_cards);
    final List<_EditableCard> next = <_EditableCard>[];
    for (final GeneratedCard card in _result.cards) {
      _EditableCard? existing;
      if (merge) {
        for (final _EditableCard candidate in previous) {
          if (candidate.original == card) {
            existing = candidate;
            break;
          }
        }
      }
      if (existing != null) {
        next.add(existing);
      } else {
        next.add(_EditableCard(card, id: _nextCardId++));
      }
    }
    for (final _EditableCard card in previous) {
      if (!next.contains(card)) card.dispose();
    }
    _cards
      ..clear()
      ..addAll(next);
  }

  int get _selectedCount =>
      _cards.where((_EditableCard card) => card.selected).length;

  /// Сколько **выбранных** карточек осталось без картинки после поиска
  /// (ADR-028). Снятая галочка убирает карточку из импорта и из предупреждения.
  /// Сколько карточек получили изображения автоматическим поиском: для них
  /// показывается предупреждение «проверьте иллюстрации» (аудит 2.0, P1-04).
  int get _autoImages =>
      _cards.where((_EditableCard card) => card.hasImages).length;

  /// Убирает все автоматически найденные изображения сразу.
  void _removeAllImages() {
    setState(() {
      for (final _EditableCard card in _cards) {
        card.questionImages = <GeneratedCardImage>[];
        card.answerImages = <GeneratedCardImage>[];
      }
    });
    showAppMessage(
      context,
      AppLocalizations.of(context).generationImagesRemoved,
    );
  }

  int get _imagesNotFound => _cards
      .where(
        (_EditableCard card) =>
            card.selected &&
            !card.hasImages &&
            card.original.issues.contains(CardIssueCode.imageNotFound),
      )
      .length;

  Future<void> _retryFailed() async {
    if (_retrying || _importing) return;
    final AppLocalizations l10n = AppLocalizations.of(context);
    setState(() => _retrying = true);
    try {
      final GenerationRunResult updated = await ref
          .read(generationRunnerProvider)
          .retryFailed(widget.request, _result);
      if (!mounted) return;
      setState(() {
        _result = updated;
        _rebuildCards(merge: true);
        _retrying = false;
      });
    } on GenerationException catch (error) {
      if (!mounted) return;
      setState(() => _retrying = false);
      showAppMessage(
        context,
        generationErrorCodeMessage(
          l10n,
          error.code,
          retryAfter: error.retryAfter,
          providerReason: error.providerReason,
        ),
      );
    } on Object catch (error) {
      // См. generation_screen: в debug-лог только тип, пользователю — причина.
      ref
          .read(generationDiagnosticsProvider)
          .unexpectedFailure(
            operation: 'retryFailed',
            errorType: error.runtimeType.toString(),
          );
      if (!mounted) return;
      setState(() => _retrying = false);
      showAppMessage(context, generationErrorMessage(l10n, error));
    }
  }

  /// Находит карточку по стабильному [id]; `null` — карточки больше нет.
  _EditableCard? _cardById(int id) {
    for (final _EditableCard card in _cards) {
      if (card.id == id) return card;
    }
    return null;
  }

  /// Убирает изображение стороны — карточка импортируется без него (Д3/7.19).
  ///
  /// CF-40: адресация по [cardId] и самому объекту изображения. Если карточка
  /// или изображение уже не существуют (устаревшая цель), операция безопасно
  /// отменяется — чужая карточка и чужая позиция не затрагиваются.
  void _removeImage({
    required int cardId,
    required bool question,
    required GeneratedCardImage image,
  }) {
    final _EditableCard? card = _cardById(cardId);
    if (card == null) return;
    final List<GeneratedCardImage> current = question
        ? card.questionImages
        : card.answerImages;
    final int imageIndex = current.indexWhere(
      (GeneratedCardImage candidate) => identical(candidate, image),
    );
    if (imageIndex < 0) return;
    setState(() {
      final List<GeneratedCardImage> target = <GeneratedCardImage>[...current]
        ..removeAt(imageIndex);
      if (question) {
        card.questionImages = target;
      } else {
        card.answerImages = target;
      }
    });
  }

  /// Заменяет изображение стороны файлом JPG/PNG пользователя (Д3/7.19).
  ///
  /// P3-04 (REDESIGN-30): одно и то же действие вызывается и кнопкой
  /// «Добавить к вопросу/ответу» (сторона пуста — `image == null`), и кнопкой
  /// «Заменить» у существующей картинки. Сообщение выбирается по фактической
  /// операции: добавление не должно называться заменой.
  ///
  /// CF-40: пока открыт системный пикер, список карточек может перестроиться,
  /// а целевое изображение — исчезнуть. После `await` карточка ищется по
  /// стабильному [cardId], изображение — по идентичности объекта. Если цели
  /// больше нет, операция отменяется, а не применяется к элементу с тем же
  /// индексом.
  Future<void> _replaceImage({
    required int cardId,
    required bool question,
    GeneratedCardImage? image,
  }) async {
    final AppLocalizations l10n = AppLocalizations.of(context);
    try {
      final List<PickedDocument> picked = await ref
          .read(documentGatewayProvider)
          .pickDocuments();
      if (picked.isEmpty || !mounted) return;
      final PickedDocument document = picked.first;
      final AttachmentMediaType? mediaType = attachmentMediaTypeForFileName(
        document.name,
      );
      if (mediaType == null) {
        showAppMessage(context, l10n.generationPreviewImageReplaceError);
        return;
      }
      final bytes = await ref
          .read(documentGatewayProvider)
          .readDocument(document);
      if (!mounted) return;
      if (!hasValidAttachmentSignature(mediaType, bytes)) {
        showAppMessage(context, l10n.generationPreviewImageReplaceError);
        return;
      }
      // Целевая карточка и изображение проверяются после всех await: список
      // мог перестроиться (повтор упавших фрагментов), а картинка — исчезнуть.
      final _EditableCard? card = _cardById(cardId);
      if (card == null) return;
      final List<GeneratedCardImage> current = question
          ? card.questionImages
          : card.answerImages;
      final int? imageIndex = image == null
          ? null
          : current.indexWhere(
              (GeneratedCardImage candidate) => identical(candidate, image),
            );
      if (imageIndex != null && imageIndex < 0) {
        // Устаревшая цель: изображение уже убрали/заменили, добавлять его
        // «на место» в конец стороны нельзя.
        return;
      }
      final bool replacesExisting = imageIndex != null;
      setState(() {
        final GeneratedCardImage replacement = GeneratedCardImage(
          bytes: bytes,
          mediaType: mediaType,
          query: document.name,
        );
        final List<GeneratedCardImage> target = <GeneratedCardImage>[
          ...current,
        ];
        if (imageIndex == null) {
          target.add(replacement);
        } else {
          target[imageIndex] = replacement;
        }
        if (question) {
          card.questionImages = target;
        } else {
          card.answerImages = target;
        }
      });
      showAppMessage(
        context,
        replacesExisting
            ? l10n.generationPreviewImageReplaced
            : l10n.generationPreviewImageAdded,
      );
    } on Object {
      if (!mounted) return;
      showAppMessage(context, l10n.generationPreviewImageReplaceError);
    }
  }

  Future<void> _import({required bool all}) async {
    final AppLocalizations l10n = AppLocalizations.of(context);
    if (_importing || _retrying) return;
    final List<_EditableCard> picked = all
        ? List<_EditableCard>.of(_cards)
        : _cards.where((_EditableCard card) => card.selected).toList();
    if (picked.isEmpty) {
      showAppMessage(context, l10n.generationPreviewNoSelection);
      return;
    }
    // Невалидная карточка пропускается сама, остальные импортируются
    // (fix-gen, Д6): один пустой вопрос не должен блокировать пак.
    final List<GeneratedCard> cards = <GeneratedCard>[];
    var skipped = 0;
    for (final _EditableCard card in picked) {
      final GeneratedCard candidate = card.toCard();
      final CardDraft draft = CardDraft(
        front: candidate.front,
        back: candidate.back,
        cardType: candidate.cardType,
        tags: candidate.tags,
      );
      if (!draft.isValid) {
        skipped++;
        continue;
      }
      cards.add(candidate);
    }
    if (cards.isEmpty) {
      showAppMessage(context, l10n.generationPreviewValidationError);
      return;
    }

    setState(() => _importing = true);
    try {
      final GenerationImportResult imported = await ref
          .read(generationCardStoreProvider)
          .importGeneratedCards(
            deckId: widget.request.targetDeckId,
            deckName: widget.request.deckName,
            cards: cards,
            jobId: _result.jobId,
            now: DateTime.now(),
          );
      if (!mounted) return;
      setState(() => _importing = false);
      // ADR-059: потеря иллюстраций не отменяет импорт, но не должна быть
      // «тихой» — число показываем рядом с итогом.
      final String message = skipped > 0
          ? l10n.generationImportedWithSkipped(imported.importedCards, skipped)
          : l10n.generationImported(imported.importedCards);
      showAppMessage(
        context,
        imported.failedImages > 0
            ? '$message ${l10n.generationImportImagesFailed(imported.failedImages)}'
            : message,
      );
      final NavigatorState navigator = Navigator.of(context);
      if (navigator.canPop()) {
        navigator.pop(imported);
      }
    } on GenerationException catch (error) {
      // Причина из доменного кода: при недоступном хранилище — «проверьте
      // права/место» вместо общей строки «не удалось добавить карточки».
      if (!mounted) return;
      setState(() => _importing = false);
      showAppMessage(
        context,
        generationErrorCodeMessage(
          l10n,
          error.code,
          retryAfter: error.retryAfter,
          providerReason: error.providerReason,
        ),
      );
    } on Object {
      if (!mounted) return;
      setState(() => _importing = false);
      showAppMessage(context, l10n.generationImportError);
    }
  }

  /// Текст ошибки фрагмента: причина из кода/внутреннего кода (fix-gen, Д6).
  ///
  /// Для HTTP 400 показывается очищенная причина провайдера (ADR-022), если
  /// она есть: она конкретнее общей формулировки причины. `Retry-After`
  /// добавляется, если провайдер его сообщил (TASK 03).
  String _failureMessage(
    AppLocalizations l10n,
    GenerationChunkFailure failure,
  ) {
    final String? providerReason = failure.providerReason?.trim();
    final String base;
    if (failure.code == GenerationErrorCode.badRequest &&
        providerReason != null &&
        providerReason.isNotEmpty) {
      base = generationErrorCodeMessage(
        l10n,
        failure.code,
        providerReason: providerReason,
      );
    } else {
      final GenerationFailureReason reason =
          failure.reason ?? GenerationFailureReason.forErrorCode(failure.code);
      base = generationFailureReasonMessage(l10n, reason);
    }
    final int? seconds = failure.retryAfter?.inSeconds;
    if (seconds == null || seconds <= 0) return base;
    return '$base (${l10n.generationFailureRetryAfter(seconds)})';
  }

  /// Постоянные баннеры состояния: частичный успех, fatal, изображения,
  /// калибровка токенов и восстановление (TASK 03, раздел 8).
  List<Widget> _statusWidgets(AppLocalizations l10n, ThemeData theme) {
    final List<Widget> widgets = <Widget>[];
    void add(String text, Key key, {Color? color}) {
      widgets.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(
            text,
            key: key,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: color ?? theme.colorScheme.tertiary,
            ),
          ),
        ),
      );
    }

    final GenerationErrorCode? fatal = _result.fatalErrorCode;
    if (fatal != null) {
      add(
        l10n.generationPreviewFatal(
          generationErrorCodeMessage(
            l10n,
            fatal,
            providerReason: _result.fatalProviderReason,
          ),
        ),
        const ValueKey<String>('generation-preview-fatal'),
        color: theme.colorScheme.error,
      );
    }

    // Детерминированный фильтр служебных карточек (итерация «Качество
    // карточек и изображения»): пользователь видит, что часть ответов модели
    // отброшена как «номер работы в журнале / страница / оформление», а не
    // потеряна.
    if (_result.triviaDropped > 0) {
      add(
        l10n.generationPreviewTriviaFiltered(_result.triviaDropped),
        const ValueKey<String>('generation-preview-trivia'),
      );
    }

    // ШАГ 1 «Строгой фильтрации»: видно, что материал сужен пожеланием, а не
    // «модель почему-то сделала меньше карточек». Числа — из того же фильтра,
    // что применили план и конвейер. Результат считается один раз на экран:
    // сужение пересобирает текст документа и не должно повторяться на каждой
    // перерисовке.
    final ScopedDocuments scoped = _scopedDocuments;
    if (_technicalUi && scoped.applied) {
      add(
        l10n.generationPreviewScopeNote(
          scoped.scope.phrase ?? '',
          scoped.sectionsKept,
          scoped.sectionsTotal,
        ),
        const ValueKey<String>('generation-preview-scope'),
      );
    }

    // P6: смысловая проверка. Отклонённые критиком карточки не занимают слот,
    // поэтому пользователь видит, что добор запросил другие, а не «модель
    // почему-то сделала меньше».
    if (_technicalUi && (_result.report?.criticRejected ?? 0) > 0) {
      add(
        l10n.generationPreviewCriticRejected(_result.report!.criticRejected),
        const ValueKey<String>('generation-preview-critic-rejected'),
      );
    }
    if (_technicalUi && (_result.report?.criticUnreliable ?? false)) {
      add(
        l10n.generationPreviewCriticUnavailable,
        const ValueKey<String>('generation-preview-critic-unavailable'),
      );
    }

    final GenerationPlan? plan = _result.plan;
    if (_technicalUi && plan != null && plan.images.isNotEmpty) {
      add(
        l10n.generationPreviewImageSummary(
          plan.imagesSentToModel,
          plan.imagesCatalogOnly,
          plan.imagesUnsupported,
          plan.imagesOmitted,
        ),
        const ValueKey<String>('generation-preview-image-summary'),
      );
    }

    if (_technicalUi && _result.recoveryRequestsUsed > 0) {
      add(
        l10n.generationPreviewRecovery(_result.recoveryRequestsUsed),
        const ValueKey<String>('generation-preview-recovery'),
      );
    }
    return widgets;
  }

  /// Карточки, сгруппированные по темам (срез 9).
  ///
  /// Тема — первый тег карточки; группа без тегов называется отдельно. Порядок
  /// групп — по первому появлению, чтобы список не «прыгал» после правки.
  List<Widget> _buildCardGroups(AppLocalizations l10n) {
    final ThemeData theme = Theme.of(context);
    final Map<String, List<int>> groups = <String, List<int>>{};
    for (var index = 0; index < _cards.length; index++) {
      final List<String> tags = _cards[index].original.tags;
      final String topic = tags.isEmpty ? '' : tags.first;
      (groups[topic] ??= <int>[]).add(index);
    }
    final List<Widget> widgets = <Widget>[];
    for (final MapEntry<String, List<int>> group in groups.entries) {
      final String title = group.key.isEmpty
          ? l10n.generationPreviewTopicUntitled
          : l10n.generationPreviewTopicTitle(group.key);
      widgets.add(
        Padding(
          padding: const EdgeInsets.only(
            top: AppSpacing.xxs,
            bottom: AppSpacing.xxs,
          ),
          child: Text(
            title,
            key: ValueKey<String>(
              'generation-preview-topic-'
              '${group.key.isEmpty ? 'untitled' : group.key}',
            ),
            style: theme.textTheme.titleSmall,
          ),
        ),
      );
      for (final int index in group.value) {
        widgets.add(
          _PreviewCardTile(
            key: ValueKey<String>('generation-preview-card-$index'),
            card: _cards[index],
            index: index,
            showNoSourceMark: _hasMaterials,
            showDiagnosticMarks: _technicalUi,
            onSelected: (bool selected) =>
                setState(() => _cards[index].selected = selected),
            onRemoveImage: _removeImage,
            onReplaceImage: _replaceImage,
          ),
        );
      }
    }
    return widgets;
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final ThemeData theme = Theme.of(context);
    // Сводка считается один раз на сборку: числа — из результата/отчёта, текст
    // выбирается по исходу. Действия, зависящие от исхода, — в нижней панели.
    final GenerationResultSummary summary =
        GenerationResultSummary.fromRunResult(_result);
    final int chunkTotal = _result.chunkCount == 0
        ? _result.failures.length
        : _result.chunkCount;
    final int emptyCoverageSections = _result.sectionCoverage
        .where((cov) => cov.produced == 0 && cov.allocated > 0)
        .length;
    return Scaffold(
      appBar: AppBar(
        // CF-10 (REDESIGN-16): на телефоне полный заголовок не помещается и
        // режется («Предпросмотр карточ…»). Короткая форма сохраняет смысл;
        // на широком экране остаётся полный.
        title: Text(
          MediaQuery.sizeOf(context).width < AppSizes.mobileBreakpoint
              ? l10n.generationPreviewTitleShort
              : l10n.generationPreviewTitle,
        ),
        actions: <Widget>[
          IconButton(
            key: const ValueKey<String>('generation-preview-diagnostics'),
            tooltip: l10n.generationDiagnosticsTooltip,
            icon: const Icon(Icons.receipt_long),
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (BuildContext context) =>
                      const GenerationDiagnosticsScreen(),
                ),
              );
            },
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: AppSizes.formWidth(context)),
          child: ListView(
            key: const ValueKey<String>('generation-preview-list'),
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.md,
              AppSpacing.sm,
              AppSpacing.md,
              AppSpacing.xxl,
            ),
            children: <Widget>[
              if (!_result.cancelled)
                GenerationResultSummaryView(summary: summary),
              ..._statusWidgets(l10n, theme),
              if (_result.requestedCards > 0 &&
                  _result.requestedCards > _result.achievableCards)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    l10n.generationPlanRequestedAboveAchievable(
                      _result.requestedCards,
                      _result.achievableCards,
                    ),
                    key: const ValueKey<String>(
                      'generation-preview-plan-warning',
                    ),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.tertiary,
                    ),
                  ),
                ),
              if (_result.requestedCards > 0 &&
                  _result.achievableCards > _result.requestedCards)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    l10n.generationPlanAchievableAboveRequested(
                      _result.requestedCards,
                      _result.achievableCards,
                    ),
                    key: const ValueKey<String>(
                      'generation-preview-plan-above-requested',
                    ),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.tertiary,
                    ),
                  ),
                ),
              if (_technicalUi && _result.trimmedCards > 0)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    l10n.generationPreviewTrimmed(_result.trimmedCards),
                    key: const ValueKey<String>('generation-preview-trimmed'),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.tertiary,
                    ),
                  ),
                ),
              // TASK 04, часть 4: обрыв ответа модели по лимиту вывода больше
              // не прячется — видно, сколько раз это было и сколько карточек
              // спасено (остальное добиралось отдельными запросами).
              if (_result.truncatedChunks > 0)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    l10n.generationPreviewTruncated(
                      _result.truncatedChunks,
                      _result.salvagedCards,
                    ),
                    key: const ValueKey<String>('generation-preview-truncated'),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.tertiary,
                    ),
                  ),
                ),
              if (_technicalUi &&
                  _result.sectionCoverage.isNotEmpty &&
                  emptyCoverageSections > 0)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    l10n.generationPreviewCoverage(
                      emptyCoverageSections,
                      _result.sectionCoverage.length,
                    ),
                    key: const ValueKey<String>('generation-preview-coverage'),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.tertiary,
                    ),
                  ),
                ),
              if (_result.plan != null && _result.plan!.hasOmittedUnits)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    l10n.generationPlanOmittedUnits(
                      _result.plan!.omitted.length,
                    ),
                    key: const ValueKey<String>(
                      'generation-preview-plan-omitted',
                    ),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.tertiary,
                    ),
                  ),
                ),
              if (_result.cancelled)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    l10n.generationCancelled,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.tertiary,
                    ),
                  ),
                ),
              if (_result.cards.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 24),
                  child: Text(
                    l10n.generationPreviewEmpty,
                    textAlign: TextAlign.center,
                  ),
                )
              else ...<Widget>[
                Text(
                  l10n.generationPreviewSelected(
                    _selectedCount,
                    _result.cards.length,
                  ),
                  key: const ValueKey<String>('generation-preview-selected'),
                  style: theme.textTheme.titleSmall,
                ),
                if (_result.duplicatesRemoved > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      l10n.generationDuplicatesRemoved(
                        _result.duplicatesRemoved,
                      ),
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                if (_result.rejectedCards > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      l10n.generationRejectedCards(_result.rejectedCards),
                      key: const ValueKey<String>(
                        'generation-preview-rejected',
                      ),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.tertiary,
                      ),
                    ),
                  ),
                if (_technicalUi)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      l10n.generationTokensUsed(_result.tokensUsed),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                if (_autoImages > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: AppPanel(
                      key: const ValueKey<String>(
                        'generation-preview-auto-images',
                      ),
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.sm,
                        AppSpacing.xs,
                        AppSpacing.xs,
                        AppSpacing.xs,
                      ),
                      color: theme.colorScheme.tertiaryContainer,
                      borderColor: theme.colorScheme.tertiaryContainer,
                      // CF-10 (REDESIGN-16): на телефоне и при 130–150 %
                      // текст и действие не делят одну строку — кнопка уходит
                      // под пояснение и не выталкивает текст за край.
                      child: LayoutBuilder(
                        builder:
                            (BuildContext context, BoxConstraints constraints) {
                              final bool stacked =
                                  constraints.maxWidth < 480 ||
                                  MediaQuery.textScalerOf(context).scale(1) >=
                                      1.3;
                              final Widget textBlock = Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Text(
                                    l10n.generationImagesAutoTitle,
                                    style: theme.textTheme.labelLarge?.copyWith(
                                      color:
                                          theme.colorScheme.onTertiaryContainer,
                                    ),
                                  ),
                                  Text(
                                    l10n.generationImagesAutoMessage,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color:
                                          theme.colorScheme.onTertiaryContainer,
                                    ),
                                  ),
                                ],
                              );
                              final Widget action = TextButton(
                                key: const ValueKey<String>(
                                  'generation-preview-remove-all-images',
                                ),
                                style: TextButton.styleFrom(
                                  foregroundColor:
                                      theme.colorScheme.onTertiaryContainer,
                                ),
                                onPressed: _removeAllImages,
                                child: Text(l10n.generationRemoveAllImages),
                              );
                              return Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Icon(
                                    Icons.info_outline,
                                    size: 18,
                                    color:
                                        theme.colorScheme.onTertiaryContainer,
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: stacked
                                        ? Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: <Widget>[
                                              textBlock,
                                              action,
                                            ],
                                          )
                                        : Row(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: <Widget>[
                                              Expanded(child: textBlock),
                                              action,
                                            ],
                                          ),
                                  ),
                                ],
                              );
                            },
                      ),
                    ),
                  ),
                if (_imagesNotFound > 0 &&
                    summary.outcome != GenerationResultOutcome.imagesMissing)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Row(
                      key: const ValueKey<String>(
                        'generation-preview-image-warning',
                      ),
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Icon(
                          Icons.image_not_supported_outlined,
                          size: 18,
                          color: theme.colorScheme.tertiary,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            l10n.generationImageSearchFailed(_imagesNotFound),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.tertiary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 12),
              ],
              // Ошибки фрагментов — до карточек: при частичном успехе их видно
              // сразу, не прокручивая список (fix-gen, Д6).
              if (_result.failures.isNotEmpty) ...<Widget>[
                Text(
                  l10n.generationFailuresTitle,
                  style: theme.textTheme.titleSmall,
                ),
                const SizedBox(height: 8),
                for (var i = 0; i < _result.failures.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(
                      l10n.generationFailureChunkOf(
                        _result.failures[i].chunkIndex,
                        chunkTotal,
                        _failureMessage(l10n, _result.failures[i]),
                      ),
                      key: ValueKey<String>('generation-preview-failure-$i'),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.error,
                      ),
                    ),
                  ),
                const SizedBox(height: 16),
              ],
              if (_result.report != null) ...<Widget>[
                _RunReportSummary(
                  report: _result.report!,
                  l10n: l10n,
                  showTechnical: _technicalUi,
                  showImageStage:
                      summary.outcome != GenerationResultOutcome.imagesMissing,
                ),
                const SizedBox(height: AppSpacing.xs),
              ] else if (_result.verdict != null) ...<Widget>[
                _RunVerdictSummary(verdict: _result.verdict!, l10n: l10n),
                const SizedBox(height: AppSpacing.xs),
              ],
              if (_result.cards.isNotEmpty) ..._buildCardGroups(l10n),
            ],
          ),
        ),
      ),
      bottomNavigationBar: DecoratedBox(
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerLowest,
          border: Border(
            top: BorderSide(color: theme.colorScheme.outlineVariant),
          ),
        ),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.md,
              AppSpacing.xs,
              AppSpacing.md,
              AppSpacing.sm,
            ),
            child: Center(
              heightFactor: 1,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: AppSizes.wideFormWidth(context),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    // Действия исхода — здесь, а не в прокручиваемом списке:
                    // повтор упавших фрагментов не должен требовать прокрутки
                    // (ретроспектива итерации 3c).
                    if (summary.outcome ==
                            GenerationResultOutcome.failedFragments &&
                        summary.retryableFragments > 0) ...<Widget>[
                      OutlinedButton(
                        key: const ValueKey<String>(
                          'generation-preview-retry-failed',
                        ),
                        onPressed: _retrying || _importing
                            ? null
                            : _retryFailed,
                        child: Text(l10n.generationResultRetryFailed),
                      ),
                      const SizedBox(height: AppSpacing.xs),
                    ],
                    if (summary.outcome ==
                        GenerationResultOutcome.fewFacts) ...<Widget>[
                      OutlinedButton(
                        key: const ValueKey<String>(
                          'generation-preview-add-material',
                        ),
                        onPressed: _importing
                            ? null
                            : () => Navigator.of(context).maybePop(),
                        child: Text(l10n.generationResultAddMaterial),
                      ),
                      const SizedBox(height: AppSpacing.xs),
                    ],
                    FilledButton(
                      key: const ValueKey<String>(
                        'generation-preview-import-all',
                      ),
                      onPressed: _importing || _cards.isEmpty
                          ? null
                          : () => _import(all: true),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(
                          AppSizes.buttonHeightLarge,
                        ),
                      ),
                      child: Text(l10n.generationPreviewImportAll),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    OutlinedButton(
                      key: const ValueKey<String>(
                        'generation-preview-import-selected',
                      ),
                      onPressed: _importing || _selectedCount == 0
                          ? null
                          : () => _import(all: false),
                      child: Text(l10n.generationPreviewImportSelected),
                    ),
                    const SizedBox(height: AppSpacing.xxs),
                    TextButton(
                      key: const ValueKey<String>('generation-preview-cancel'),
                      onPressed: _importing
                          ? null
                          : () => Navigator.of(context).maybePop(),
                      child: Text(l10n.generationPreviewCancel),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Дефекты карточки, которые пользователь может исправить сам (изображения).
///
/// Остальные коды — машинные пометки правил приёмки: в пользовательском виде их
/// нет, они остаются в техническом виде (P4, ADR-090) и в журнале диагностики.
const Set<CardIssueCode> _actionableIssues = <CardIssueCode>{
  CardIssueCode.imageNotFound,
  CardIssueCode.imageIdUnknown,
  CardIssueCode.imageQueryAdjusted,
  CardIssueCode.imageDuplicatedSide,
  CardIssueCode.imageInvalid,
  CardIssueCode.abstractImageQuery,
  CardIssueCode.occlusionImageMissing,
};

/// Карточка предпросмотра: чекбокс, поля front/back, картинка, пометки.
class _PreviewCardTile extends StatelessWidget {
  const _PreviewCardTile({
    required this.card,
    required this.index,
    required this.onSelected,
    required this.onRemoveImage,
    required this.onReplaceImage,
    required this.showNoSourceMark,
    required this.showDiagnosticMarks,
    super.key,
  });

  final _EditableCard card;
  final int index;
  final ValueChanged<bool> onSelected;
  final _RemoveCardImage onRemoveImage;
  final _ReplaceCardImage onReplaceImage;

  /// Показывать ли пометку «Без источника» (CF-20).
  ///
  /// `false` у prompt-only прогона: у карточки нет материала-источника, и
  /// «Без источника» читается как ошибка, хотя это нормальный результат.
  final bool showNoSourceMark;

  /// P4 (ADR-090): технические пометки (счётчик предупреждений, «Без
  /// источника») видны только при включённом флаге технического вида.
  final bool showDiagnosticMarks;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final ThemeData theme = Theme.of(context);
    // P4 (ADR-090): в пользовательском виде — только дефекты, которые он может
    // исправить сам (изображения и возможный дубль); машинные пометки правил
    // приёмки остаются в техническом виде и в «Почему?».
    final List<CardIssueCode> visibleIssues = <CardIssueCode>[
      for (final CardIssueCode issue in card.original.issues)
        if (issue != CardIssueCode.possibleDuplicate &&
            (showDiagnosticMarks || _actionableIssues.contains(issue)))
          issue,
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: AppPanel(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.xs,
          AppSpacing.xxs,
          AppSpacing.sm + 4,
          AppSpacing.sm,
        ),
        radius: AppRadii.input,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            // CF-03 (REDESIGN-15): подпись выбора больше не выталкивает бейдж
            // типа и иконки за край. Строка выбора занимает остаток ширины
            // (текст переносится), а тип карточки переехал в отдельную строку
            // метаданных вместе с пометками — его нельзя схлопнуть.
            Row(
              children: <Widget>[
                Expanded(
                  child: InkWell(
                    key: ValueKey<String>('generation-preview-select-$index'),
                    onTap: () => onSelected(!card.selected),
                    borderRadius: BorderRadius.circular(AppRadii.sm),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.xxs,
                        vertical: AppSpacing.xxs,
                      ),
                      child: Row(
                        children: <Widget>[
                          Checkbox(
                            key: ValueKey<String>(
                              'generation-preview-checkbox-$index',
                            ),
                            value: card.selected,
                            onChanged: (bool? value) =>
                                onSelected(value ?? false),
                          ),
                          Expanded(
                            child: Text(
                              l10n.generationSelectCard,
                              style: theme.textTheme.labelLarge,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.xs),
                if (whySourceTextOf(card.original) != null)
                  IconButton(
                    key: ValueKey<String>('generation-preview-why-$index'),
                    tooltip: l10n.reviewWhyTooltip,
                    onPressed: () =>
                        showGenerationSourceBlock(context, card.original),
                    icon: const Icon(Icons.format_quote, size: 20),
                  ),
                IconButton(
                  key: ValueKey<String>(
                    'generation-preview-replace-image-$index',
                  ),
                  tooltip: l10n.generationPreviewReplaceImage,
                  onPressed: () => onReplaceImage(
                    cardId: card.id,
                    question: true,
                    image: card.questionImages.isEmpty
                        ? null
                        : card.questionImages.first,
                  ),
                  icon: const Icon(
                    Icons.add_photo_alternate_outlined,
                    size: 20,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xxs),
            // Бейдж типа — самостоятельный чип с собственной (intrinsic)
            // шириной: в `Expanded` он сжимался до полоски на 130–150 %.
            Wrap(
              key: ValueKey<String>('generation-preview-marks-$index'),
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                AppStatusChip(
                  key: ValueKey<String>('generation-preview-type-$index'),
                  label: card.original.isOcclusion
                      ? l10n.cardTypeOcclusion
                      : switch (card.original.cardType) {
                          CardType.basic => l10n.cardTypeBasic,
                          CardType.basicReversed => l10n.cardTypeBasicReversed,
                          CardType.cloze => l10n.cardTypeCloze,
                        },
                  tone: card.original.isOcclusion
                      ? AppStatusTone.info
                      : AppStatusTone.neutral,
                  dense: true,
                  // Тип карточки нельзя терять: на узком экране с крупным
                  // системным кеглем подпись переносится, а не режется.
                  wrapLabel: true,
                ),
                ...previewMarks(
                  l10n,
                  card.original,
                  showNoSource: showNoSourceMark,
                  showDiagnosticMarks: showDiagnosticMarks,
                ),
              ],
            ),
            // CF-20: пустые секции изображений больше не рисуются. Если
            // картинок нет ни у одной стороны — одна компактная строка
            // действий «добавить к вопросу/ответу» (компенсация подсказки, что
            // картинку можно добавить). Если пуста одна сторона — компактное
            // действие у соответствующей стороны.
            if (card.questionImages.isEmpty && card.answerImages.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.xxs),
                child: Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.xxs,
                  children: <Widget>[
                    _AddImageButton(
                      key: ValueKey<String>(
                        'generation-preview-question-add-$index',
                      ),
                      label: l10n.cardFormAddQuestionImage,
                      onPressed: () => onReplaceImage(
                        cardId: card.id,
                        question: true,
                        image: null,
                      ),
                    ),
                    _AddImageButton(
                      key: ValueKey<String>(
                        'generation-preview-answer-add-$index',
                      ),
                      label: l10n.cardFormAddAnswerImage,
                      onPressed: () => onReplaceImage(
                        cardId: card.id,
                        question: false,
                        image: null,
                      ),
                    ),
                  ],
                ),
              )
            else ...<Widget>[
              const SizedBox(height: AppSpacing.xxs),
              _PreviewSide(
                l10n: l10n,
                question: true,
                title: l10n.cardFormQuestionImages,
                images: card.questionImages,
                cardId: card.id,
                cardIndex: index,
                onRemoveImage: onRemoveImage,
                onReplaceImage: onReplaceImage,
              ),
              const SizedBox(height: 8),
              _PreviewSide(
                l10n: l10n,
                question: false,
                title: l10n.cardFormAnswerImages,
                images: card.answerImages,
                cardId: card.id,
                cardIndex: index,
                onRemoveImage: onRemoveImage,
                onReplaceImage: onReplaceImage,
              ),
            ],
            const SizedBox(height: 8),
            TextField(
              key: ValueKey<String>('generation-preview-front-$index'),
              controller: card.front,
              minLines: 1,
              maxLines: 3,
              decoration: InputDecoration(
                labelText: l10n.cardFormFrontLabel,
                border: _fieldBorder,
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              key: ValueKey<String>('generation-preview-back-$index'),
              controller: card.back,
              minLines: 1,
              maxLines: 4,
              decoration: InputDecoration(
                labelText: l10n.cardFormBackLabel,
                border: _fieldBorder,
              ),
            ),
            // P4 (ADR-090): имена машинных правил приёмки — диагностика. В
            // пользовательском виде остаются только дефекты карточки, которые
            // он может исправить сам.
            const SizedBox(height: 8),
            // «Как будет в карточке»: единственный способ проверить до импорта,
            // что формулы LaTeX и разметка читаются так же, как в обучении.
            // Рендер — тем же `CardContentView`, что и режимы изучения.
            _PreviewFacePanel(card: card, index: index),
            if (showDiagnosticMarks &&
                card.original.gateReasons.isNotEmpty) ...<Widget>[
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: <Widget>[
                  for (final CardReasonCode reason in card.original.gateReasons)
                    Chip(
                      key: ValueKey<String>(
                        'generation-reason-${reason.wireName}-$index',
                      ),
                      label: Text(reasonLabel(l10n, reason)),
                      visualDensity: VisualDensity.compact,
                    ),
                ],
              ),
            ],
            if (visibleIssues.isNotEmpty) ...<Widget>[
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: <Widget>[
                  for (final CardIssueCode issue in visibleIssues)
                    Chip(
                      label: Text(issueLabel(l10n, issue)),
                      visualDensity: VisualDensity.compact,
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  static OutlineInputBorder get _fieldBorder =>
      OutlineInputBorder(borderRadius: BorderRadius.circular(12));
}

/// «Как будет в карточке» — рендер сторон так, как их покажет обучение.
///
/// Дефект (итерация «Длинные вопросы, изображения и LaTeX»): предпросмотр
/// генерации показывал стороны **только** как plain-text `TextField`, поэтому
/// `$E=mc^2$`, `\frac{a}{b}`, `\[…\]` и cloze-разметка выглядели в предпросмотре
/// не так, как в карточке: пользователь проверял перед импортом одно, а получал
/// другое. Здесь стороны рендерятся **тем же** путём, что и режимы изучения —
/// [CardContentView] (LaTeX, cloze, `\text{…}` с кириллицей), только без
/// изображений: картинки предпросмотра показываются отдельными секциями выше и
/// управляются своими действиями.
///
/// Блок живой: правка в полях «Вопрос»/«Ответ» сразу отражается здесь, поэтому
/// «что вижу, то и импортирую» проверяется без сохранения.
class _PreviewFacePanel extends StatelessWidget {
  const _PreviewFacePanel({required this.card, required this.index});

  final _EditableCard card;
  final int index;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final ThemeData theme = Theme.of(context);
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: card.front,
      builder: (BuildContext context, TextEditingValue frontValue, _) {
        return ValueListenableBuilder<TextEditingValue>(
          valueListenable: card.back,
          builder: (BuildContext context, TextEditingValue backValue, _) {
            final String front = frontValue.text.trim();
            final String back = backValue.text.trim();
            if (front.isEmpty && back.isEmpty) return const SizedBox.shrink();
            final Card preview = generatedCardForPreview(
              card.original,
              cardId: 'preview-$index',
              front: front,
              back: back,
            );
            final bool frontBroken = hasBrokenLatex(front);
            final bool backBroken = hasBrokenLatex(back);
            final bool brokenLatex = frontBroken || backBroken;
            return AppPanel(
              key: ValueKey<String>('generation-preview-face-$index'),
              padding: const EdgeInsets.all(AppSpacing.sm),
              radius: AppRadii.input,
              color: theme.colorScheme.surfaceContainerLow,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          l10n.generationPreviewFaceTitle,
                          style: theme.textTheme.labelLarge,
                        ),
                      ),
                      if (brokenLatex)
                        Icon(
                          Icons.warning_amber_rounded,
                          size: 18,
                          key: ValueKey<String>(
                            'generation-preview-face-math-broken-$index',
                          ),
                          color: theme.colorScheme.error,
                        ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.xxs),
                  Text(
                    brokenLatex
                        ? l10n.generationPreviewMathBroken
                        : l10n.generationPreviewFaceHint,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: brokenLatex
                          ? theme.colorScheme.error
                          : theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  if (front.isNotEmpty)
                    _face(
                      context,
                      label: l10n.reviewQuestionLabel,
                      broken: frontBroken,
                      brokenKey: ValueKey<String>(
                        'generation-preview-face-broken-front-$index',
                      ),
                      key: ValueKey<String>(
                        'generation-preview-face-front-$index',
                      ),
                      child: CardContentView(
                        card: preview,
                        side: front,
                        revealed: false,
                        showAllFormulas: true,
                        showMedia: false,
                        faceKey: ValueKey<String>(
                          'generation-preview-face-front-text-$index',
                        ),
                        questionStyle: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                          height: 1.35,
                        ),
                      ),
                    ),
                  if (back.isNotEmpty)
                    _face(
                      context,
                      label: l10n.reviewAnswerLabel,
                      broken: backBroken,
                      brokenKey: ValueKey<String>(
                        'generation-preview-face-broken-back-$index',
                      ),
                      key: ValueKey<String>(
                        'generation-preview-face-back-$index',
                      ),
                      child: CardContentView(
                        card: preview,
                        side: back,
                        revealed: true,
                        showAllFormulas: true,
                        showMedia: false,
                        faceKey: ValueKey<String>(
                          'generation-preview-face-back-text-$index',
                        ),
                        answerStyle: theme.textTheme.bodyMedium?.copyWith(
                          height: 1.5,
                        ),
                      ),
                    ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _face(
    BuildContext context, {
    required String label,
    required bool broken,
    required Key brokenKey,
    required Key key,
    required Widget child,
  }) {
    final ThemeData theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.xxs),
      child: Column(
        key: key,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  label.toUpperCase(),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    letterSpacing: 0.8,
                  ),
                ),
              ),
              if (broken)
                Icon(
                  Icons.warning_amber_rounded,
                  size: 14,
                  key: brokenKey,
                  color: theme.colorScheme.error,
                ),
            ],
          ),
          const SizedBox(height: 2),
          child,
        ],
      ),
    );
  }
}

/// Изображение карточки в предпросмотре генерации.
///
/// Источник байтов зависит от происхождения карточки:
/// * свежий прогон — `GeneratedCardImage.bytes` уже в памяти (`Image.memory`
///   через общий [CardImageView]);
/// * черновик/восстановленная карточка (P7, `card_drafts` v2) — в модели только
///   **путь** файла `image-staging/…`, поэтому байты дочитываются из
///   `MediaStore` тем же путём, что и при импорте (`DriftGenerationCardStore`).
///   До этой итерации такое изображение показывалось как «не удалось загрузить»,
///   хотя файл лежал на диске, — «почти все изображения не отображаются» в
///   предпросмотре после продолжения прогона/перезапуска.
///
/// Никаких подмен: нет ни байтов, ни пути или файл не читается — нейтральное
/// состояние ошибки с повтором, а не «случайная» картинка.
class _PreviewCardImage extends ConsumerStatefulWidget {
  const _PreviewCardImage({required this.image, super.key});

  final GeneratedCardImage image;

  @override
  ConsumerState<_PreviewCardImage> createState() => _PreviewCardImageState();
}

class _PreviewCardImageState extends ConsumerState<_PreviewCardImage> {
  Uint8List? _resolved;
  bool _loading = false;
  bool _failed = false;

  /// Поколение запроса: старый путь не перезаписывает состояние нового слота.
  int _request = 0;

  @override
  void initState() {
    super.initState();
    if (_needsFile) {
      unawaited(_load());
    }
  }

  @override
  void didUpdateWidget(_PreviewCardImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.image.localPath != widget.image.localPath ||
        oldWidget.image.bytes.isEmpty != widget.image.bytes.isEmpty) {
      _resolved = null;
      _failed = false;
      _request++;
      if (_needsFile) unawaited(_load());
    }
  }

  bool get _needsFile =>
      widget.image.bytes.isEmpty &&
      (widget.image.localPath?.isNotEmpty ?? false);

  Future<void> _load({bool force = false}) async {
    final String? path = widget.image.localPath;
    if (path == null || path.isEmpty) return;
    final PreviewImageBytes cache = ref.read(previewImageBytesProvider);
    if (force) cache.evict(path);
    final int request = ++_request;
    setState(() {
      _loading = true;
      _failed = false;
    });
    final Uint8List? bytes = await cache.load(path);
    // Ответ старого пути не должен применяться к новому слоту (замена/удаление
    // картинки во время загрузки), иначе в предпросмотре останется чужая
    // картинка без состояния ошибки.
    if (!mounted || request != _request) return;
    setState(() {
      _loading = false;
      _resolved = bytes;
      _failed = bytes == null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final GeneratedCardImage image = widget.image;
    final MediaMetadata metadata = MediaMetadata(
      provider: image.provider,
      sourceUrl: image.sourceUrl,
      author: image.author,
      license: image.license,
      query: image.query,
      fallbackQuery: image.fallbackQuery,
      kind: image.kind,
    );
    final Uint8List bytes = image.bytes.isNotEmpty
        ? image.bytes
        : (_resolved ?? Uint8List(0));
    if (_needsFile && _loading && bytes.isEmpty) {
      return const _PreviewImageSkeleton();
    }
    if (_needsFile && _failed && bytes.isEmpty) {
      // Файл staging не найден (удалён/перенесён): честная ошибка с повтором.
      // `CardImageView` с пустыми байтами — единое нейтральное состояние.
      return CardImageView(
        bytes: Uint8List(0),
        kind: image.kind,
        metadata: metadata,
        maxHeight: 140,
        onRetry: () => unawaited(_load(force: true)),
      );
    }
    return CardImageView(
      bytes: bytes,
      kind: image.kind,
      metadata: metadata,
      maxHeight: 140,
      onRetry: _needsFile ? () => unawaited(_load(force: true)) : null,
    );
  }
}

/// Скелетон загрузки изображения из файла (аккуратный loading state).
class _PreviewImageSkeleton extends StatelessWidget {
  const _PreviewImageSkeleton();

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return SizedBox(
      key: const ValueKey<String>('generation-preview-image-loading'),
      height: 140,
      child: Center(
        child: SizedBox(
          width: 24,
          height: 24,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

/// Изображения одной стороны карточки в предпросмотре (7.19).
///
/// Предпросмотр показывает ровно то, что будет на экране обучения: изображения
/// вопроса — до переворота, изображения ответа — после.
class _PreviewSide extends StatelessWidget {
  const _PreviewSide({
    required this.l10n,
    required this.question,
    required this.title,
    required this.images,
    required this.cardId,
    required this.cardIndex,
    required this.onRemoveImage,
    required this.onReplaceImage,
  });

  final AppLocalizations l10n;
  final bool question;
  final String title;
  final List<GeneratedCardImage> images;

  /// Стабильный id карточки — адрес действия с изображением (CF-40).
  final int cardId;

  /// Позиция карточки в списке — только для ключей виджетов.
  final int cardIndex;

  final _RemoveCardImage onRemoveImage;
  final _ReplaceCardImage onReplaceImage;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final String prefix = question ? 'question' : 'answer';
    // CF-20: нет изображений — нет ни заголовка «(0)», ни строки «Нет
    // изображений…». Вместо пустого блока — компактное действие добавления;
    // оно не маскирует ни реальные картинки, ни ошибку их загрузки
    // (`CardImageView` выше показывает собственное состояние ошибки).
    if (images.isEmpty) {
      return Align(
        alignment: AlignmentDirectional.centerStart,
        child: _AddImageButton(
          key: ValueKey<String>('generation-preview-$prefix-add-$cardIndex'),
          label: question
              ? l10n.cardFormAddQuestionImage
              : l10n.cardFormAddAnswerImage,
          onPressed: () =>
              onReplaceImage(cardId: cardId, question: question, image: null),
        ),
      );
    }
    return Column(
      key: ValueKey<String>('generation-preview-$prefix-images-$cardIndex'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(
          titleWithCount(title, images.length),
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        for (var imageIndex = 0; imageIndex < images.length; imageIndex++)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                // Аудит 2.0 (P2-20/P3-10): подпись стороны повторялась второй
                // раз, а немые иконки не объясняли действие. Действия —
                // текстовые кнопки с иконкой и подписью.
                // CF-10 (REDESIGN-16): строка «Изображение 1 + действия» —
                // `Wrap`: подпись сохраняет intrinsic-ширину (раньше
                // `Expanded`-текст сжимался до колонки по одному символу), а
                // кнопки переносятся, когда не помещаются.
                Wrap(
                  spacing: AppSpacing.xs,
                  runSpacing: AppSpacing.xxs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: <Widget>[
                    Text(
                      l10n.generationPreviewImageNumber(imageIndex + 1),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    TextButton.icon(
                      key: ValueKey<String>(
                        'generation-preview-remove-$prefix-$cardIndex-$imageIndex',
                      ),
                      onPressed: () => onRemoveImage(
                        cardId: cardId,
                        question: question,
                        image: images[imageIndex],
                      ),
                      icon: const Icon(Icons.hide_image_outlined, size: 18),
                      label: Text(l10n.generationPreviewRemoveShort),
                    ),
                    TextButton.icon(
                      key: ValueKey<String>(
                        'generation-preview-replace-$prefix-$cardIndex-$imageIndex',
                      ),
                      onPressed: () => onReplaceImage(
                        cardId: cardId,
                        question: question,
                        image: images[imageIndex],
                      ),
                      icon: const Icon(Icons.swap_horiz, size: 18),
                      label: Text(l10n.generationPreviewReplaceShort),
                    ),
                  ],
                ),
                _PreviewCardImage(
                  key: ValueKey<String>(
                    'generation-preview-$prefix-image-$cardIndex-$imageIndex',
                  ),
                  image: images[imageIndex],
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Компактное действие «добавить изображение» вместо пустой секции (CF-20).
///
/// Заменяет два технических блока («Изображения вопроса (0)» и «Нет
/// изображений…») одной кнопкой: подсказка «картинку можно добавить»
/// сохраняется, шум исчезает.
class _AddImageButton extends StatelessWidget {
  const _AddImageButton({
    required this.label,
    required this.onPressed,
    super.key,
  });

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    // Компактная текстовая кнопка вместо прежних двух строк на сторону:
    // на 390 px две подписи укладываются в одну строку (иконка не влезала и
    // переносила кнопки на вторую строку, что делало карточку выше).
    return TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        // Без горизонтальных полей: две подписи укладываются в одну строку
        // карточки даже на 390 px (с полями они переносились на вторую строку
        // и карточка становилась выше, чем до CF-20).
        padding: EdgeInsets.zero,
        minimumSize: const Size(0, AppSizes.minTouchTarget),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      child: Text(label),
    );
  }
}

/// Подпись секции стороны с числом изображений (без литералов в UI).
String titleWithCount(String title, int count) => '$title ($count)';

/// Подпись причины гейта для предпросмотра (TASK «Срез 12», п. 2).
///
/// Текст — только из ARB: код `CardReasonCode` переводится в строку на слое UI,
/// в отчёте и журнале остаётся машинный `wireName`.
String reasonLabel(AppLocalizations l10n, CardReasonCode reason) {
  return switch (reason) {
    CardReasonCode.missingRequiredField => l10n.generationIssueEmptyFront,
    CardReasonCode.unknownCardType => l10n.generationIssueEmptyFront,
    CardReasonCode.emptyFront => l10n.generationIssueEmptyFront,
    CardReasonCode.frontTooLong => l10n.generationIssueFrontTooLong,
    CardReasonCode.backTooLong => l10n.generationIssueBackTooLong,
    CardReasonCode.clozeMissing => l10n.generationIssueClozeMissing,
    CardReasonCode.tagsAdjusted => l10n.generationIssueTagsAdjusted,
    CardReasonCode.unparseableLatex => l10n.generationIssueLatexBroken,
    CardReasonCode.answerInQuestion => l10n.generationIssueAnswerInFront,
    CardReasonCode.answerInFront => l10n.generationIssueAnswerInFront,
    CardReasonCode.questionNotSelfContained =>
      l10n.generationReasonQuestionNotSelfContained,
    CardReasonCode.notAtomic => l10n.generationReasonNotAtomic,
    CardReasonCode.clozeMeaningless => l10n.generationReasonClozeMeaningless,
    CardReasonCode.wrongLanguage => l10n.generationReasonWrongLanguage,
    CardReasonCode.emptyAfterNormalization =>
      l10n.generationReasonEmptyAfterNormalization,
    CardReasonCode.quoteUnverified => l10n.generationMarkNoSource,
    CardReasonCode.quoteOutOfRange => l10n.generationReasonQuoteOutOfRange,
    CardReasonCode.quoteNotLiteral => l10n.generationReasonQuoteNotLiteral,
    CardReasonCode.excerptNotInUnit => l10n.generationIssueExcerptMismatch,
    CardReasonCode.excerptFromOtherUnit => l10n.generationIssueExcerptMismatch,
    CardReasonCode.sectionUnknown => l10n.generationReasonSectionUnknown,
    CardReasonCode.unitUnknown => l10n.generationReasonUnitUnknown,
    CardReasonCode.possibleDuplicate => l10n.generationReasonPossibleDuplicate,
    CardReasonCode.nearDuplicate => l10n.generationReasonNearDuplicate,
    CardReasonCode.contentTypeForbidden =>
      l10n.generationReasonContentTypeForbidden,
    CardReasonCode.criticRejected => l10n.generationReasonCriticRejected,
    CardReasonCode.organizationalTrivia =>
      l10n.generationReasonOrganizationalTrivia,
  };
}

/// Подпись пометки A8.4 для предпросмотра.
String issueLabel(AppLocalizations l10n, CardIssueCode issue) {
  return switch (issue) {
    CardIssueCode.emptyFront => l10n.generationIssueEmptyFront,
    CardIssueCode.frontTooLong => l10n.generationIssueFrontTooLong,
    CardIssueCode.backTooLong => l10n.generationIssueBackTooLong,
    CardIssueCode.clozeMissing => l10n.generationIssueClozeMissing,
    CardIssueCode.latexBroken => l10n.generationIssueLatexBroken,
    CardIssueCode.excerptMismatch => l10n.generationIssueExcerptMismatch,
    CardIssueCode.tagsAdjusted => l10n.generationIssueTagsAdjusted,
    CardIssueCode.occlusionImageMissing =>
      l10n.generationIssueOcclusionImageMissing,
    CardIssueCode.imageNotFound => l10n.generationIssueImageNotFound,
    CardIssueCode.imageIdUnknown => l10n.generationIssueImageIdUnknown,
    CardIssueCode.imageQueryAdjusted => l10n.generationIssueImageQueryAdjusted,
    CardIssueCode.imageDuplicatedSide =>
      l10n.generationIssueImageDuplicatedSide,
    CardIssueCode.imageInvalid => l10n.generationIssueImageInvalid,
    CardIssueCode.abstractImageQuery => l10n.generationIssueAbstractImageQuery,
    CardIssueCode.answerInFront => l10n.generationIssueAnswerInFront,
    CardIssueCode.frontLooksLikeHeading =>
      l10n.generationIssueFrontLooksLikeHeading,
    CardIssueCode.backTooVerbose => l10n.generationIssueBackTooVerbose,
    CardIssueCode.backOnlyNotation => l10n.generationIssueBackOnlyNotation,
    CardIssueCode.unicodeMath => l10n.generationIssueUnicodeMath,
    CardIssueCode.markdownInText => l10n.generationIssueMarkdownInText,
    CardIssueCode.possibleDuplicate => l10n.generationIssuePossibleDuplicate,
  };
}

/// Пометки карточки в предпросмотре (TASK «Срез 9», п. 2).
///
/// «Возможный дубль» — почти-дубль **оставлен** (ARCH §3.4); «обратная сторона»
/// — карточка `basic_reversed` даст обратный вопрос; «предупреждение: N» —
/// пометки качества A8.4, у которых нет собственного повода для отдельного чипа.
///
/// [showNoSource] = false скрывает «Без источника» (CF-20): у prompt-only
/// прогона источника нет по построению, и пометка читалась как ошибка.
/// Материалы у прогона есть — пометка остаётся честной.
///
/// P3-05 / AUD-18-10 (REDESIGN-30): условие переведено с `quoteRef == null` на
/// `sourceExcerpt == null`. Production-нормализатор `CardContentValidator`
/// никогда не заполняет `quoteRef` (поле v3-схемы, в канонической схеме v13 его
/// нет), зато `sourceExcerpt` заполняется **только** проверенной по материалу
/// цитатой (SPEC A8.1 правило 8, A8.4; «Почему?» — A6.4). Прежнее условие
/// было истинно на каждой карточке материального прогона; новое — только там,
/// где источник действительно не подтверждён.
List<Widget> previewMarks(
  AppLocalizations l10n,
  GeneratedCard card, {
  bool showNoSource = true,
  bool showDiagnosticMarks = true,
}) {
  final List<Widget> marks = <Widget>[];
  if (card.issues.contains(CardIssueCode.possibleDuplicate)) {
    marks.add(
      AppStatusChip(
        key: const ValueKey<String>('generation-mark-possible-duplicate'),
        label: l10n.generationIssuePossibleDuplicate,
        tone: AppStatusTone.info,
        dense: true,
      ),
    );
  }
  if (card.cardType == CardType.basicReversed) {
    marks.add(
      AppStatusChip(
        key: const ValueKey<String>('generation-mark-reverse-side'),
        label: l10n.generationMarkReverseSide,
        dense: true,
      ),
    );
  }
  final int warnings = card.issues
      .where((CardIssueCode issue) => issue != CardIssueCode.possibleDuplicate)
      .length;
  final int reasons = card.gateReasons.length;
  if (showDiagnosticMarks && warnings + reasons > 0) {
    marks.add(
      AppStatusChip(
        key: const ValueKey<String>('generation-mark-warning'),
        label: l10n.generationMarkWarning(warnings + reasons),
        tone: AppStatusTone.warning,
        dense: true,
      ),
    );
  }
  // Срез 10: карточка без цитаты — «без источника». Это пометка, а не
  // блокировка: карточка остаётся в предпросмотре и доступна для правки.
  // CF-20: у прогона без материалов пометка не показывается — иначе она
  // читается как ошибка отсутствия источника там, где источника и не было.
  final bool hasVerifiedSource =
      card.sourceExcerpt != null && card.sourceExcerpt!.trim().isNotEmpty;
  if (showDiagnosticMarks && showNoSource && !hasVerifiedSource) {
    marks.add(
      AppStatusChip(
        key: const ValueKey<String>('generation-mark-no-source'),
        label: l10n.generationMarkNoSource,
        tone: AppStatusTone.neutral,
        dense: true,
      ),
    );
  }
  return marks;
}

/// Подпись машинной причины недобора (срез 9): только строки ARB.
String shortfallReasonLabel(AppLocalizations l10n, ShortfallKind kind) {
  return switch (kind) {
    ShortfallKind.exhaustedMaterial =>
      l10n.generationShortfallExhaustedMaterial,
    ShortfallKind.providerError => l10n.generationShortfallProviderError,
    ShortfallKind.truncated => l10n.generationShortfallTruncated,
    ShortfallKind.validationRejects =>
      l10n.generationShortfallValidationRejects,
    ShortfallKind.duplicates => l10n.generationShortfallDuplicates,
    ShortfallKind.roundsExhausted => l10n.generationShortfallRoundsExhausted,
    ShortfallKind.noProgress => l10n.generationShortfallNoProgress,
    ShortfallKind.cancelled => l10n.generationShortfallCancelled,
  };
}

/// Отчёт прогона v3 в предпросмотре (TASK «Срез 11», п. 9).
///
/// Числа — из [GenerationReport], а не из счётчиков экрана: причины недобора
/// **с числами**, покрытие единиц знания и расход токенов по этапам. Счётчик
/// «принято N из M» и причина недобора вынесены в сводку над списком
/// (`GenerationResultSummary`), поэтому здесь их нет — чтобы не дублировать.
class _RunReportSummary extends StatelessWidget {
  const _RunReportSummary({
    required this.report,
    required this.l10n,
    this.showImageStage = true,
    this.showTechnical = false,
  });

  final GenerationReport report;
  final AppLocalizations l10n;

  /// Показывать строку стадии изображений; false — её уже объяснила сводка.
  final bool showImageStage;

  /// P4 (ADR-090): технические строки отчёта (токены, ёмкость материала,
  /// покрытие единиц, извлечение) — не для пользователя. Строка причины
  /// отсутствия картинки остаётся видимой всегда: это объяснение реального
  /// сбоя, а не счётчик конвейера.
  final bool showTechnical;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final int tokens = _tokensOf(report);
    final ImageStageReport? imageStage = report.imageStage;
    return Column(
      key: const ValueKey<String>('generation-preview-report'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (report.understandingFailures.isNotEmpty)
          _VerdictLine(
            key: const ValueKey<String>('generation-preview-understanding'),
            text: report.understandingFailures.contains(kNoTextLayerCode)
                ? l10n.generationUnderstandingNoText
                : l10n.generationUnderstandingFailed(
                    report.understandingFailures.length,
                  ),
            color: scheme.error,
          ),
        if (report.shortfallReasons.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.xxs),
          Text(
            l10n.generationShortfallReasonsTitle,
            style: theme.textTheme.labelMedium?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          for (final MapEntry<ShortfallKind, int> entry
              in report.shortfallReasons.entries)
            _VerdictLine(
              text: l10n.generationReportShortfall(
                shortfallReasonLabel(l10n, entry.key),
                entry.value,
              ),
              color: scheme.onSurfaceVariant,
            ),
        ],
        // Заказ больше различимой ёмкости материала (срез 14): число — из
        // плана, а не «догадка по принятому». Рядом с причиной, чтобы
        // «материал исчерпан» не читалось как сбой.
        if (showTechnical && report.extraction != null)
          _VerdictLine(
            key: const ValueKey<String>('generation-preview-extraction'),
            text: l10n.generationReportExtraction(report.extraction!.pairs),
            color: scheme.onSurfaceVariant,
          ),
        if (showTechnical &&
            report.materialCapacity != null &&
            report.materialCapacity! > 0)
          _VerdictLine(
            key: const ValueKey<String>('generation-preview-material-capacity'),
            text: l10n.generationReportMaterialCapacity(
              report.materialCapacity!,
            ),
            color: scheme.onSurfaceVariant,
          ),
        const SizedBox(height: AppSpacing.xxs),
        if (showTechnical)
          _VerdictLine(
            key: const ValueKey<String>('generation-preview-report-coverage'),
            text: l10n.generationReportCoverage(
              report.coveredUnits,
              report.unitCoverage.length,
            ),
            color: scheme.onSurfaceVariant,
          ),
        if (showTechnical && tokens > 0)
          _VerdictLine(
            key: const ValueKey<String>('generation-preview-report-tokens'),
            text: l10n.generationReportTokens(tokens),
            color: scheme.onSurfaceVariant,
          ),
        // S2-DoD-4: реальная цена прогона в ¥, доля cache-hit и время.
        // Цена nullable: неизвестный расход не показывается как «¥0».
        if (showTechnical && report.costCny != null)
          _VerdictLine(
            key: const ValueKey<String>('generation-preview-report-cost'),
            text: l10n.generationReportCost(
              report.costCny!.toStringAsFixed(4),
              report.cacheHitPercent?.toString() ??
                  l10n.generationReportCacheUnknown,
              _formatRunDuration(report.duration),
            ),
            color: scheme.onSurfaceVariant,
          ),
        if (showImageStage && imageStage != null && imageStage.withoutImage > 0)
          _VerdictLine(
            key: const ValueKey<String>('generation-preview-images'),
            text: l10n.generationImageStageWithoutImage(
              imageStage.withoutImage,
              _imageStageReason(l10n, imageStage),
            ),
            color: scheme.onSurfaceVariant,
          ),
      ],
    );
  }

  /// Главная причина «без картинки» для строки отчёта (P8).
  static String _imageStageReason(
    AppLocalizations l10n,
    ImageStageReport report,
  ) {
    ImageStageReason? dominant;
    var max = 0;
    for (final MapEntry<ImageStageReason, int> entry
        in report.reasons.entries) {
      if (entry.value > max) {
        max = entry.value;
        dominant = entry.key;
      }
    }
    return switch (dominant) {
      ImageStageReason.classifierUnavailable =>
        l10n.generationImageStageReasonClassifierUnavailable,
      ImageStageReason.noQuery => l10n.generationImageStageReasonNoQuery,
      ImageStageReason.rejected => l10n.generationImageStageReasonRejected,
      ImageStageReason.duplicate => l10n.generationImageStageReasonDuplicate,
      ImageStageReason.storeFailed =>
        l10n.generationImageStageReasonStoreFailed,
      ImageStageReason.budgetExhausted =>
        l10n.generationImageStageReasonBudgetExhausted,
      ImageStageReason.searchFailed =>
        l10n.generationImageStageReasonSearchFailed,
      ImageStageReason.notFound ||
      null => l10n.generationImageStageReasonNotFound,
      ImageStageReason.strategyNone => l10n.generationImageStageReasonNone,
    };
  }

  /// Известная часть расхода: неизвестное слагаемое не превращается в ноль.
  static int _tokensOf(GenerationReport report) {
    var total = 0;
    for (final TokenUsage usage in report.tokensByStage.values) {
      total += usage.totalTokens ?? 0;
    }
    return total;
  }

  /// Время прогона для технической строки: `0:03`, `1:02:03`.
  ///
  /// Пустых/отрицательных длительностей в отчёте не бывает; кламп нужен
  /// только чтобы формат не «съел» часы при аномальном значении из теста.
  static String _formatRunDuration(Duration duration) {
    final int totalSeconds = duration.inSeconds.clamp(0, 359999);
    final int hours = totalSeconds ~/ 3600;
    final int minutes = (totalSeconds % 3600) ~/ 60;
    final int seconds = totalSeconds % 60;
    final String tail = '$minutes:${seconds.toString().padLeft(2, '0')}';
    if (hours > 0) {
      return '$hours:${minutes.toString().padLeft(2, '0')}:'
          '${seconds.toString().padLeft(2, '0')}';
    }
    return tail;
  }
}

/// Итог прогона без отчёта: причины недобора из [CompletionVerdict].
///
/// Счётчик «принято N из M» уже показан сводкой над списком; здесь — только
/// причины, чтобы не дублировать числа.
class _RunVerdictSummary extends StatelessWidget {
  const _RunVerdictSummary({required this.verdict, required this.l10n});

  final CompletionVerdict verdict;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    return Column(
      key: const ValueKey<String>('generation-preview-verdict'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (verdict.reasons.isNotEmpty || verdict.requestsWithoutCards > 0) ...[
          const SizedBox(height: AppSpacing.xxs),
          Text(
            l10n.generationShortfallReasonsTitle,
            style: theme.textTheme.labelMedium?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          for (final ShortfallKind reason in verdict.reasons)
            _VerdictLine(
              text: shortfallReasonLabel(l10n, reason),
              color: scheme.onSurfaceVariant,
            ),
          if (verdict.requestsWithoutCards > 0)
            _VerdictLine(
              text: l10n.generationShortfallNoCards,
              color: scheme.onSurfaceVariant,
            ),
        ],
      ],
    );
  }
}

/// Строка причины недобора с точкой-маркером (без литералов в UI).
class _VerdictLine extends StatelessWidget {
  const _VerdictLine({super.key, required this.text, required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Icon(Icons.circle, size: 6, color: color),
        const SizedBox(width: AppSpacing.xxs),
        Expanded(
          child: Text(
            text,
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: color),
          ),
        ),
      ],
    );
  }
}

/// Текст листа «Почему?»: проверенный фрагмент источника.
///
/// [GeneratedCard.sourceAnchorText] заполняет production-путь из проверенной
/// цитаты (SPEC A8.1 правило 8, A8.4): она дословно входит в текст своего юнита.
/// Для карточек, созданных до CF-39, и для старых черновиков запасной источник —
/// [GeneratedCard.sourceExcerpt]: та же проверенная при приёме цитата. Нет ни
/// якоря, ни цитаты — действия «Почему?» нет, пустой лист не открывается.
String? whySourceTextOf(GeneratedCard card) {
  final String? anchor = card.sourceAnchorText;
  if (anchor != null && anchor.trim().isNotEmpty) return anchor;
  final String? excerpt = card.sourceExcerpt;
  if (excerpt != null && excerpt.trim().isNotEmpty) return excerpt;
  return null;
}

/// Bottom sheet «Почему эта карточка?» с проверенным фрагментом источника.
///
/// Показывается дословный фрагмент, на котором основана карточка (см.
/// [whySourceTextOf]); раздел — заголовок своего юнита. Нет фрагмента — кнопка
/// не появляется, выдуманный текст не подставляется.
Future<void> showGenerationSourceBlock(
  BuildContext context,
  GeneratedCard card,
) {
  final String? text = whySourceTextOf(card);
  if (text == null) return Future<void>.value();
  final AppLocalizations l10n = AppLocalizations.of(context);
  final String? section = card.sourceAnchorSection;
  return showAppSheet<void>(
    context: context,
    builder: (BuildContext sheetContext) {
      final ThemeData theme = Theme.of(sheetContext);
      return Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          0,
          AppSpacing.lg,
          AppSpacing.lg,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            AppSheetHeader(
              title: l10n.reviewWhySheetTitle,
              icon: Icons.format_quote,
            ),
            if (section != null && section.trim().isNotEmpty) ...<Widget>[
              Text(
                l10n.generationWhySourceSection(section),
                key: const ValueKey<String>('generation-why-section'),
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: AppSpacing.xxs),
            ],
            SingleChildScrollView(
              child: Text(
                text,
                key: const ValueKey<String>('generation-why-block'),
              ),
            ),
          ],
        ),
      );
    },
  );
}
