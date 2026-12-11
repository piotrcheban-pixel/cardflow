/// Экран «Генерация карточек» (SPEC A6.8, ADR-015).
///
/// Поток: прикрепить файлы (picker/DnD) → дождаться локального парсинга →
/// пожелания, провайдер/модель, имя колоды → оценка токенов → генерация с
/// прогрессом/отменой → экран предпросмотра. Все тексты — из ARB; ошибки
/// файлов и провайдера показываются кодами без сырых исключений.
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'package:tezo/api/generation/generation_audit.dart';
import 'package:tezo/api/generation/generation_cancellation.dart';
import 'package:tezo/api/generation/generation_diagnostics.dart'
    show redactedDiagnosticText;
import 'package:tezo/api/generation/generation_runner.dart';
import 'package:tezo/api/generation/generation_plan_builder.dart';
import 'package:tezo/api/generation/generation_plan_entry.dart';
import 'package:tezo/api/models/model_capability_service.dart';
import 'package:tezo/domain/generation/model_capability_cache.dart';
import 'package:tezo/domain/generation/model_limits.dart';
import 'package:tezo/domain/generation/token_calibration.dart';
import 'package:tezo/ui/generation/generation_plan_details.dart';
import 'package:tezo/ui/generation/generation_technical_ui.dart';
import 'package:tezo/ui/generation/generation_section_label.dart';
import 'package:tezo/ui/generation/plan_warning_message.dart';
import 'package:tezo/ui/components/app_dialogs.dart';
import 'package:tezo/api/parsers/file_parsing_service.dart';
import 'package:tezo/api/parsers/pdf_page_classifier.dart';
import 'package:tezo/api/parsers/pdf_scan_pages.dart';
import 'package:tezo/domain/decks/deck.dart';
import 'package:tezo/domain/generation/api_key_store.dart';
import 'package:tezo/domain/generation/document_gateway.dart';
import 'package:tezo/domain/generation/document_image.dart';
import 'package:tezo/domain/generation/generation_attachment.dart';
import 'package:tezo/domain/generation/deck_name.dart';
import 'package:tezo/domain/generation/deepseek_pricing.dart';
import 'package:tezo/domain/generation/generated_card.dart';
import 'package:tezo/domain/generation/generated_card_image.dart';
import 'package:tezo/domain/generation/generation_card_limit.dart';
import 'package:tezo/domain/generation/generation_card_store.dart';
import 'package:tezo/domain/generation/generation_error.dart';
import 'package:tezo/domain/generation/generation_plan.dart';
import 'package:tezo/domain/generation/generation_run.dart';
import 'package:tezo/domain/generation/model_capabilities.dart';
import 'package:tezo/domain/generation/provider_account.dart';
import 'package:tezo/domain/generation/provider_preset.dart';
import 'package:tezo/domain/text/document_format.dart';
import 'package:tezo/domain/text/parsed_document.dart';
import 'package:tezo/domain/text/parser_exception.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/cards/content/card_image_view.dart';
import 'package:tezo/ui/components/app_buttons.dart';
import 'package:tezo/ui/components/app_layout.dart';
import 'package:tezo/ui/components/app_surfaces.dart';
import 'package:tezo/ui/decks/deck_actions.dart' show showAppMessage;
import 'package:tezo/ui/settings/provider_labels.dart';
import 'package:tezo/ui/generation/generation_error_message.dart';
import 'package:tezo/ui/generation/generation_diagnostics_screen.dart';
import 'package:tezo/ui/generation/generation_peak_tariff_hint.dart';
import 'package:tezo/ui/generation/generation_preview_screen.dart';
import 'package:tezo/ui/generation/generation_v3_progress.dart';
import 'package:tezo/ui/generation/intent_preview_service.dart';
import 'package:tezo/ui/generation/intent_preview_sheet.dart';
import 'package:tezo/ui/generation/parser_error_message.dart';
import 'package:tezo/ui/router/app_router.dart';
import 'package:tezo/ui/state/app_providers.dart';
import 'package:tezo/ui/state/decks_ui_providers.dart';
import 'package:tezo/ui/theme/app_tokens.dart';

/// Порог «PDF-скан»: меньше символов текста — отправляем страницы как PNG
/// (итерация 7.9, ADR-023).
const int kPdfScanMinTextLength = kPdfPageTextMinLength;

/// Минимальная высота зоны загрузки материалов.
///
/// Аудит v4 (V34): зона занимала 272 лог. px — при иконке и двух строках
/// текста это 78 % пустоты. 168 px: компактно, но по-прежнему удобная цель
/// для клика и drag-n-drop; на узком экране зона растёт по контенту.
const double _attachZoneMinHeight = 168;

/// Статус локального парсинга прикреплённого файла.
enum _FileStatus { parsing, parsed, image, scanned, pdfPages, failed }

/// Прикреплённый файл и результат его парсинга.
class _AttachedFile {
  _AttachedFile(this.picked);

  final PickedDocument picked;
  _FileStatus status = _FileStatus.parsing;
  ParsedDocument? document;

  /// Вложения файла: JPG/PNG, PDF-скан или отрендеренные страницы PDF.
  List<GenerationAttachment> attachments = const <GenerationAttachment>[];

  /// Значимые области страниц скана (итерация L76, ADR-037): уходят в каталог
  /// `<images>` и vision-частью запроса, карточка может вернуть `image_id`.
  List<DocumentImage> documentImages = const <DocumentImage>[];

  ParserErrorCode? errorCode;

  /// Для скана: сколько всего страниц в PDF (0 — неизвестно).
  int scanTotalPages = 0;

  /// Для скана: какие страницы выбраны и уйдут модели (1-based).
  List<int> scanPageNumbers = const <int>[];
}

/// Экран генерации карточек.
class GenerationScreen extends ConsumerStatefulWidget {
  /// Создаёт экран; [deckId] задан — карточки добавляются в существующую колоду.
  const GenerationScreen({this.deckId, super.key});

  /// Целевая колода; `null` — создать новую.
  final String? deckId;

  @override
  ConsumerState<GenerationScreen> createState() => _GenerationScreenState();
}

class _GenerationScreenState extends ConsumerState<GenerationScreen> {
  /// P4 (ADR-090): технические детали плана и расхода скрыты от пользователя.
  bool get _technicalUi => ref.watch(generationTechnicalUiProvider);
  final TextEditingController _wishesController = TextEditingController();
  final TextEditingController _deckNameController = TextEditingController();

  /// Фокус поля пожеланий: диалог «уточните» возвращает пользователя туда.
  final FocusNode _wishesFocus = FocusNode();

  /// Числовое поле количества карточек (TASK 03, L132).
  final TextEditingController _cardCountController = TextEditingController();

  /// Кэш предпросмотра плана: ключ входов и сам план (строится до запуска).
  String? _planCacheKey;
  GenerationPlan? _planPreview;

  /// Данные планирования из тех же источников, что у конвейера: лимиты из
  /// кэша discovery (ADR-039), калибровка `tokensPerCard` (ADR-040 §9) и
  /// builder с ней. Ключ — `accountId|modelId`, чтобы не показывать чужие числа.
  String? _planningKey;
  ModelCapabilities? _planCapabilities;
  ModelLimits? _planLimits;
  GenerationPlanBuilder _planBuilder = const GenerationPlanBuilder();

  final List<_AttachedFile> _files = <_AttachedFile>[];

  /// Наличие ключей по id аккаунта (только present/absent, без значений).
  Map<String, bool> _keyConfigured = <String, bool>{};

  /// Настроенные провайдеры (ADR-020).
  ProviderAccounts _accounts = ProviderAccounts.empty;

  /// Выбранный аккаунт; `null` — провайдеры не настроены.
  ProviderAccount? _account;
  String? _modelId;
  bool _loading = true;
  bool _configError = false;
  bool _generating = false;
  bool _dragging = false;
  GenerationCancellation? _cancellation;
  GenerationProgress? _progress;
  int? _actualTokens;

  /// Сохранённый прогон для баннера «Продолжить» (P7.3, ADR-076).
  GenerationResumeInfo? _resumable;

  @override
  void initState() {
    super.initState();
    _wishesController.addListener(_onWishesChanged);
    _cardCountController.addListener(_onWishesChanged);
    _loadProviderConfig();
    unawaited(_loadResumable());
  }

  @override
  void dispose() {
    _wishesController
      ..removeListener(_onWishesChanged)
      ..dispose();
    _cardCountController
      ..removeListener(_onWishesChanged)
      ..dispose();
    _deckNameController.dispose();
    _wishesFocus.dispose();
    super.dispose();
  }

  /// Пересчитывает оценку токенов при вводе темы (prompt-only, ADR-024).
  void _onWishesChanged() {
    if (mounted && !_generating) setState(() {});
  }

  /// Читает настроенных провайдеров и наличие их ключей.
  ///
  /// [preserveSelection] — не сбрасывать выбранного провайдера/модель после
  /// возврата с экрана настроек (A6.8, ADR-020).
  Future<void> _loadProviderConfig({bool preserveSelection = false}) async {
    try {
      final ProviderAccounts accounts = await ref.read(
        providerAccountsProvider.future,
      );
      final ApiKeyStore keyStore = ref.read(apiKeyStoreProvider);
      final Map<String, bool> configured = <String, bool>{};
      for (final ProviderAccount account in accounts.accounts) {
        final String? key = await keyStore.read(account.id);
        configured[account.id] = key != null && key.isNotEmpty;
      }
      if (!mounted) return;
      final ProviderAccount? previous = preserveSelection ? _account : null;
      final ProviderAccount? selected =
          (previous == null ? null : accounts.accountById(previous.id)) ??
          accounts.active;
      setState(() {
        _accounts = accounts;
        _keyConfigured = configured;
        _account = selected;
        _modelId = selected?.modelId;
        _loading = false;
        _configError = false;
      });
      unawaited(_loadPlanningData());
    } on Object {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _configError = true;
      });
    }
  }

  /// Читает сохранённый прогон для баннера «Продолжить» (P7.3, ADR-076).
  ///
  /// Ошибка чтения не блокирует экран: баннер — дополнительная возможность,
  /// а не условие генерации. Во время прогона баннер не обновляется, чтобы не
  /// мигать поверх прогресса.
  Future<void> _loadResumable() async {
    try {
      final GenerationResumeInfo? info = await ref
          .read(generationRunnerProvider)
          .resumableRun();
      if (!mounted || _generating) return;
      setState(() => _resumable = info);
    } on Object {
      // Экран работает и без сохранённого плана; сообщение покажет resume.
    }
  }

  /// Аккаунт для запроса: выбранная модель с контекстом из каталога.
  ///
  /// Vision: явная настройка пользователя главнее каталога; при **неизвестной**
  /// поддержке запрос всё равно разрешает попытку (7.18.3 §4) — так
  /// предпросмотр и production строят одинаковый план и отправляют те же части.
  ProviderAccount? get _requestAccount {
    final ProviderAccount? account = _account;
    if (account == null) return null;
    final String modelId = (_modelId ?? account.modelId).trim();
    final ProviderPresetModel? model = account.preset?.modelById(modelId);
    final bool knownVision = account.visionConfigured
        ? account.supportsVision
        : (model?.supportsVision ?? account.supportsVision);
    return account.copyWith(
      modelId: modelId,
      contextTokens: model?.contextTokens ?? account.contextTokens,
      supportsVision:
          knownVision || _visionSupport(account) == ImageInputSupport.unknown,
    );
  }

  /// Трёхзначная поддержка изображений для выбранной модели (7.18.3 §4).
  ///
  /// Источники по приоритету: явная настройка пользователя, разрешённые
  /// лимиты (кэш discovery/каталог), затем пресет. Неизвестность остаётся
  /// неизвестностью и запуск не блокирует.
  ImageInputSupport _visionSupport(ProviderAccount account) {
    if (account.visionConfigured) {
      return account.supportsVision
          ? ImageInputSupport.supported
          : ImageInputSupport.unsupported;
    }
    final ModelLimits? limits = _planLimitsFor(account);
    if (limits != null) return limits.imageInputSupport;
    final ProviderPresetModel? model = account.preset?.modelById(
      account.modelId,
    );
    if (model == null) return ImageInputSupport.unknown;
    return model.sourceRef != null && model.verifiedOn != null
        ? (model.supportsVision
              ? ImageInputSupport.supported
              : ImageInputSupport.unsupported)
        : (model.supportsVision
              ? ImageInputSupport.supported
              : ImageInputSupport.unknown);
  }

  /// Провайдеры не настроены.
  bool get _noProvider => _account == null;

  /// Аккаунт неполный (нет адреса/модели).
  bool get _accountNotConfigured => _account != null && !_account!.isConfigured;

  bool get _providerNeedsKey {
    final ProviderAccount? account = _account;
    if (account == null) return false;
    return account.requiresApiKey && !(_keyConfigured[account.id] ?? false);
  }

  List<ParsedDocument> get _parsedDocuments => <ParsedDocument>[
    for (final _AttachedFile file in _files)
      if (file.status == _FileStatus.parsed && file.document != null)
        file.document!,
  ];

  /// Вложения: изображения, PDF-сканы и страницы PDF-сканов.
  List<GenerationAttachment> get _attachments => <GenerationAttachment>[
    for (final _AttachedFile file in _files)
      if (file.status == _FileStatus.image ||
          file.status == _FileStatus.scanned ||
          file.status == _FileStatus.pdfPages)
        ...file.attachments,
  ];

  /// Значимые области страниц скана (итерация L76, ADR-037).
  List<DocumentImage> get _scanDocumentImages => <DocumentImage>[
    for (final _AttachedFile file in _files) ...file.documentImages,
  ];

  /// Есть ли материалы для генерации (текст или вложения).
  bool get _hasContent =>
      _parsedDocuments.isNotEmpty || _attachments.isNotEmpty;

  /// Есть ли тема/описание для генерации без файлов (ADR-024).
  bool get _hasWishes => _wishesController.text.trim().isNotEmpty;

  /// Есть ли файлы, которые ещё читаются/парсятся.
  bool get _anyParsing =>
      _files.any((_AttachedFile file) => file.status == _FileStatus.parsing);

  /// Явно заданное число карточек (TASK 03, L132); `null` — не задано.
  int? get _requestedCards {
    final String text = _cardCountController.text.trim();
    if (text.isEmpty) return null;
    final BigInt? value = BigInt.tryParse(text);
    if (value == null || value <= BigInt.zero) return null;
    if (value > BigInt.from(kMaxRepresentableRequestedCards)) {
      return kMaxRepresentableRequestedCards;
    }
    return value.toInt();
  }

  /// Поле количества заполнено не целым положительным числом.
  bool get _cardCountInvalid {
    final String text = _cardCountController.text.trim();
    if (text.isEmpty) return false;
    final BigInt? value = BigInt.tryParse(text);
    return value == null || value <= BigInt.zero;
  }

  /// Число больше технического предела `int` (не продуктовый лимит карточек).
  bool get _cardCountTooLarge {
    final String text = _cardCountController.text.trim();
    final BigInt? value = BigInt.tryParse(text);
    return value != null &&
        value > BigInt.from(kMaxRepresentableRequestedCards);
  }

  /// Загружает возможности/лимиты из кэша и калибровку — источники конвейера.
  Future<void> _loadPlanningData() async {
    final ProviderAccount? account = _requestAccount;
    if (account == null) return;
    final String key = '${account.id}|${account.modelId}';
    try {
      final ModelCapabilityService service = ref.read(
        modelCapabilityServiceProvider,
      );
      final ModelCapabilityRecord? record = await service.recordFor(account);
      final ModelLimits limits = await service.limitsFor(account);
      final ModelCapabilities capabilities = resolveModelCapabilities(
        account,
        cached: record,
      );
      TokenCalibration? calibration;
      try {
        calibration = await ref
            .read(tokenCalibrationStoreProvider)
            .read(accountId: account.id, model: account.modelId);
      } on Object {
        calibration = null;
      }
      if (!mounted) return;
      setState(() {
        _planningKey = key;
        _planCapabilities = capabilities;
        _planLimits = limits;
        _planBuilder = generationPlanBuilderFor(calibration);
        _planCacheKey = null;
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _planningKey = key;
        _planCapabilities = resolveModelCapabilities(account);
        _planLimits = null;
        _planBuilder = const GenerationPlanBuilder();
        _planCacheKey = null;
      });
    }
  }

  /// Лимиты активного аккаунта для блока «Подробнее»; `null` — не загружены.
  ModelLimits? _planLimitsFor(ProviderAccount? account) {
    if (account == null) return null;
    final String key = '${account.id}|${account.modelId}';
    return _planningKey == key ? _planLimits : null;
  }

  /// Предпросмотр плана до запуска: тот же `GenerationPlanBuilder`, что и в
  /// production-пути (TASK 03, D1–D3/D20/D25). Кэшируется по входам, чтобы не
  /// перестраивать план на каждую перерисовку.
  GenerationPlan? get _currentPlanPreview {
    final ProviderAccount? account = _requestAccount;
    if (account == null) return null;
    final String wishes = _wishesController.text.trim();
    if (!_hasContent && wishes.isEmpty) return null;
    if (_cardCountInvalid || _cardCountTooLarge) return null;
    final int? requested = _requestedCards;
    final String key = _planKey(account, wishes, requested);
    if (key == _planCacheKey) return _planPreview;
    _planCacheKey = key;
    try {
      final ModelCapabilities capabilities =
          _planningKey == '${account.id}|${account.modelId}'
          ? _planCapabilities ?? resolveModelCapabilities(account)
          : resolveModelCapabilities(account);
      final GenerationPlanBuilder builder =
          _planningKey == '${account.id}|${account.modelId}'
          ? _planBuilder
          : const GenerationPlanBuilder();
      // Единая точка построения плана: предпросмотр и конвейер используют
      // один builder, одну тему/материалы и один GenerationPlan (§0.11).
      _planPreview = buildRunPlan(
        builder: builder,
        request: GenerationRunRequest(
          documents: _parsedDocuments,
          images: _attachments,
          documentImages: _scanDocumentImages,
          account: account,
          deckName: _deckNameController.text.trim(),
          wishes: wishes.isEmpty ? null : wishes,
          requestedCards: requested,
        ),
        capabilities: capabilities,
      );
    } on Object {
      _planPreview = null;
    }
    return _planPreview;
  }

  /// Ключ входов предпросмотра плана (содержимое файлов и настройки).
  String _planKey(ProviderAccount account, String wishes, int? requested) {
    final StringBuffer buffer = StringBuffer()
      ..write(account.id)
      ..write('|')
      ..write((_modelId ?? account.modelId).trim())
      ..write('|')
      ..write(wishes)
      ..write('|')
      ..write(requested ?? 'auto')
      ..write('|')
      ..write(_planningKey ?? 'catalog');
    for (final _AttachedFile file in _files) {
      buffer
        ..write('|')
        ..write(file.picked.path)
        ..write(':')
        ..write(file.status.index)
        ..write(':')
        ..write(file.document?.text.length ?? 0)
        ..write(':')
        ..write(file.document?.images.length ?? 0)
        ..write(':')
        ..write(file.attachments.length)
        ..write(':')
        ..write(file.documentImages.length);
    }
    return buffer.toString();
  }

  /// Причина невыполнимости плана для UI (только строки ARB).
  String _planReason(AppLocalizations l10n, PlanInvalidReason reason) {
    return switch (reason) {
      PlanInvalidReason.contextWindowTooSmall =>
        l10n.generationPlanReasonContextWindow,
      PlanInvalidReason.unitTooLarge => l10n.generationPlanReasonUnitTooLarge,
      PlanInvalidReason.payloadTooLarge =>
        l10n.generationPlanReasonPayloadTooLarge,
      PlanInvalidReason.imagesWithoutVision =>
        l10n.generationPlanReasonImagesWithoutVision,
      PlanInvalidReason.tooManyChunks => l10n.generationPlanReasonTooManyChunks,
    };
  }

  Future<void> _pickFiles() async {
    final AppLocalizations l10n = AppLocalizations.of(context);
    try {
      final List<PickedDocument> picked = await ref
          .read(documentGatewayProvider)
          .pickDocuments();
      if (!mounted) return;
      if (picked.isNotEmpty) await _attach(picked);
    } on ParserException catch (error) {
      // TASK 04: у отказа доступа/размера есть собственный код и строка ARB;
      // общая «Не удалось прочитать файл» скрывала причину.
      if (!mounted) return;
      showAppMessage(context, parserErrorCodeMessage(l10n, error.code));
    } on Object {
      if (!mounted) return;
      showAppMessage(context, l10n.parserErrorUnreadableFile);
    }
  }

  /// Обрабатывает drag-n-drop на ПК (директории пропускаются).
  Future<void> _handleDrop(DropDoneDetails details) async {
    if (_generating) return;
    final picked = <PickedDocument>[];
    for (final DropItem item in details.files) {
      if (item is DropItemDirectory) continue;
      final int length = await item.length();
      picked.add(
        PickedDocument(
          path: item.path,
          name: item.name.isEmpty ? p.basename(item.path) : item.name,
          sizeBytes: length,
        ),
      );
    }
    if (picked.isNotEmpty && mounted) await _attach(picked);
  }

  /// Добавляет файлы (без дублей по пути) и запускает парсинг.
  Future<void> _attach(List<PickedDocument> picked) async {
    final List<_AttachedFile> added = <_AttachedFile>[];
    for (final PickedDocument document in picked) {
      final bool exists = _files.any(
        (_AttachedFile file) => file.picked.path == document.path,
      );
      if (exists) continue;
      final _AttachedFile file = _AttachedFile(document);
      _files.add(file);
      added.add(file);
    }
    if (added.isEmpty) return;
    setState(() {});
    for (final _AttachedFile file in added) {
      await _parse(file);
    }
  }

  /// Парсит один файл; изображения и PDF-сканы сохраняются как вложения.
  ///
  /// Временная копия URI (`content://`) удаляется в `finally`: она нужна только
  /// парсеру (TASK 04, часть 2).
  Future<void> _parse(_AttachedFile file) async {
    final DocumentGateway gateway = ref.read(documentGatewayProvider);
    try {
      final bytes = await gateway.readDocument(file.picked);
      if (!mounted) return;
      final AttachmentMediaType? imageType = attachmentMediaTypeForFileName(
        file.picked.name,
      );
      if (imageType != null) {
        final bool valid = hasValidAttachmentSignature(imageType, bytes);
        setState(() {
          if (!valid) {
            file
              ..status = _FileStatus.failed
              ..errorCode = ParserErrorCode.unreadableFile;
            return;
          }
          file
            ..status = _FileStatus.image
            ..attachments = <GenerationAttachment>[
              GenerationAttachment(
                fileName: file.picked.name,
                mediaType: imageType,
                bytes: bytes,
              ),
            ];
        });
        return;
      }
      final ParsingOutcome outcome = await ref
          .read(fileParsingServiceProvider)
          .parseFile(
            FileParsingInput(
              fileName: file.picked.name,
              bytes: bytes,
              mimeType: file.picked.mimeType,
            ),
          );
      if (!mounted) return;
      if (outcome is ParsedFileSuccess) {
        final bool shortPdfScan =
            outcome.document.format == DocumentFormat.pdf &&
            outcome.document.text.trim().length < kPdfScanMinTextLength;
        if (shortPdfScan) {
          await _attachPdfPages(file, bytes);
          return;
        }
        setState(() {
          file
            ..status = _FileStatus.parsed
            ..document = outcome.document;
        });
        return;
      }
      final ParsedFileFailure failure = outcome as ParsedFileFailure;
      final bool scannedPdf =
          failure.code == ParserErrorCode.scannedPdf &&
          documentFormatFromFileName(file.picked.name) == DocumentFormat.pdf;
      if (scannedPdf) {
        // PDF без текстового слоя: сначала пробуем отрендерить страницы в PNG
        // для Vision-моделей; при неудаче — fallback на PDF-документ для
        // протоколов Anthropic/Gemini (ADR-022/ADR-023).
        await _attachPdfPages(file, bytes);
        return;
      }
      setState(() {
        file
          ..status = _FileStatus.failed
          ..errorCode = failure.code;
      });
    } on ParserException catch (error) {
      if (!mounted) return;
      setState(() {
        file
          ..status = _FileStatus.failed
          ..errorCode = error.code;
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        file
          ..status = _FileStatus.failed
          ..errorCode = ParserErrorCode.unreadableFile;
      });
    } finally {
      // Временная копия URI больше не нужна: байты уже в памяти/парсере.
      await gateway.releaseDocument(file.picked);
    }
  }

  /// Рендерит страницы PDF-скана в PNG и выделяет визуальные области.
  ///
  /// При неудаче — fallback на PDF-документ (ADR-022/ADR-023). Области
  /// сохраняются как `DocumentImage` (итерация L76, ADR-037): модель видит их
  /// как картинки и может вернуть `image_id`.
  Future<void> _attachPdfPages(_AttachedFile file, Uint8List bytes) async {
    try {
      final PdfScanDocument scan = await ref
          .read(fileParsingServiceProvider)
          .extractScanPages(bytes, fileName: file.picked.name);
      if (!mounted) return;
      final List<GenerationAttachment> attachments = <GenerationAttachment>[
        for (final PdfScanPage page in scan.pages)
          if (hasValidAttachmentSignature(page.mediaType, page.bytes))
            GenerationAttachment(
              fileName: file.picked.name,
              mediaType: page.mediaType,
              bytes: page.bytes,
              pageNumber: page.pageNumber,
              groupKey: file.picked.path,
            ),
      ];
      if (attachments.isNotEmpty) {
        setState(() {
          file
            ..status = _FileStatus.pdfPages
            ..attachments = List<GenerationAttachment>.unmodifiable(attachments)
            ..documentImages = scan.documentImages()
            ..scanTotalPages = scan.totalPages
            ..scanPageNumbers = scan.pageNumbers;
        });
        return;
      }
    } on Object {
      // Ниже — fallback на PDF-документ, если протокол его принимает.
    }
    if (!mounted) return;
    setState(() {
      file
        ..status = _FileStatus.scanned
        ..documentImages = const <DocumentImage>[]
        ..attachments = <GenerationAttachment>[
          GenerationAttachment(
            fileName: file.picked.name,
            mediaType: AttachmentMediaType.pdf,
            bytes: bytes,
          ),
        ];
    });
  }

  void _removeFile(int index) {
    final _AttachedFile file = _files[index];
    unawaited(ref.read(documentGatewayProvider).releaseDocument(file.picked));
    setState(() => _files.removeAt(index));
  }

  Future<void> _openSettings() async {
    await context.push(AppRoutes.generationSettingsPath);
    if (mounted) await _loadProviderConfig(preserveSelection: true);
  }

  Future<void> _generate() async {
    final AppLocalizations l10n = AppLocalizations.of(context);
    if (_generating || _loading) return;
    if (_cardCountTooLarge) {
      showAppMessage(context, l10n.generationCardsCountTooLarge);
      return;
    }
    if (_cardCountInvalid) {
      showAppMessage(context, l10n.generationCardsCountInvalid);
      return;
    }
    final List<ParsedDocument> documents = _parsedDocuments;
    final List<GenerationAttachment> attachments = _attachments;
    final String wishes = _wishesController.text.trim();
    final int? requestedCards = _requestedCards;
    if (_anyParsing) {
      showAppMessage(context, l10n.generationFilesParsing);
      return;
    }
    // Файлы необязательны: достаточно темы/описания (итерация 7.10, ADR-024).
    if (documents.isEmpty && attachments.isEmpty && wishes.isEmpty) {
      showAppMessage(
        context,
        _files.isEmpty
            ? l10n.generationTopicRequired
            : l10n.generationNoParsedFilesError,
      );
      return;
    }
    if (_providerNeedsKey) {
      showAppMessage(context, l10n.generationKeyMissing);
      return;
    }
    final ProviderAccount? account = _requestAccount;
    if (account == null || !account.isConfigured) {
      showAppMessage(context, l10n.generationErrorProviderNotConfigured);
      return;
    }
    final bool hasPdfDocuments = attachments.any(
      (GenerationAttachment attachment) => attachment.isPdf,
    );
    final bool hasPdfPages = attachments.any(
      (GenerationAttachment attachment) => attachment.isPdfPage,
    );
    final ImageInputSupport visionSupport = _visionSupport(account);
    if (attachments.isNotEmpty &&
        visionSupport == ImageInputSupport.unsupported) {
      final String message;
      if (hasPdfPages) {
        message = l10n.generationErrorPdfScanVisionRequired;
      } else if (hasPdfDocuments) {
        message = l10n.generationErrorFileWithoutTextAndVision;
      } else {
        message = l10n.generationErrorVisionUnsupported;
      }
      showAppMessage(context, message);
      return;
    }
    if (hasPdfDocuments && !account.protocol.supportsPdfAttachments) {
      showAppMessage(context, l10n.generationErrorPdfScanUnsupported);
      return;
    }
    final String deckName = widget.deckId == null
        ? _resolveDeckName(l10n, documents, attachments)
        : '';
    // Невалидный план не тратит токены: показываем причину до запуска.
    final GenerationPlan? planPreview = _currentPlanPreview;
    if (planPreview != null && planPreview.validity.isInvalid) {
      showAppMessage(
        context,
        l10n.generationPlanInvalid(
          _planReason(l10n, planPreview.validity.reason!),
        ),
      );
      return;
    }
    final GenerationRunRequest request = GenerationRunRequest(
      documents: documents,
      images: attachments,
      documentImages: _scanDocumentImages,
      // §4: `_requestAccount` уже разрешает попытку при неизвестной поддержке
      // изображений, поэтому предпросмотр и production получают один аккаунт.
      account: account,
      deckName: deckName,
      wishes: wishes.isEmpty ? null : wishes,
      requestedCards: requestedCards,
      targetDeckId: widget.deckId,
    );

    // Новый прогон — это отказ от сохранённого: иначе старый план навсегда
    // останется в «Продолжить» (P7.3, ADR-076).
    await _discardResumableForNewRun();
    await _executeGeneration(request);
  }

  /// Открывает лист «Что я понял» (UI Ц5, S5-P4.1).
  ///
  /// Путь A брифа: разбор запроса строится по тапу, а не в `build` — форма
  /// перерисовывается на каждый символ пожеланий, и структуру документа
  /// нельзя пересчитывать на каждую перерисовку. Сеть и платные вызовы не
  /// используются (роутер без LLM-классификатора), а `_generate()` не меняется:
  /// preflight по-прежнему выполняется в раннере.
  Future<void> _openIntentPreview() async {
    final String wishes = _wishesController.text.trim();
    final String documentText = _parsedDocuments
        .map((ParsedDocument document) => document.text)
        .join('\n\n');
    if (wishes.isEmpty && documentText.trim().isEmpty) return;
    final IntentPreview preview = buildIntentPreview(
      requestText: wishes,
      documentText: documentText,
      // N из поля «количество» приоритетнее числа из текста пожеланий только
      // для чипа листа (S5-P4.1b, D-043): лист берёт `preview.requestedCards`,
      // а в `constraints` число не подменяется — валидатор считает по разбору
      // текста, как production-preflight, поэтому чип и вердикт могут называть
      // разные числа. Невалидное поле (ноль/не число/переполнение) не
      // участвует — так же, как в предпросмотре плана (`_currentPlanPreview`).
      requestedCards: _cardCountInvalid || _cardCountTooLarge
          ? null
          : _requestedCards,
    );
    if (!mounted) return;
    await showIntentPreviewSheet(
      context,
      preview: preview,
      onGenerate: _generating ? null : _generate,
    );
  }

  /// Отменяет сохранённый прогон перед запуском нового (P7.3).
  Future<void> _discardResumableForNewRun() async {
    final GenerationResumeInfo? stale = _resumable;
    if (stale == null) return;
    try {
      await ref.read(generationRunnerProvider).cancelRun(stale.jobId);
    } on Object {
      // Метаданные старого прогона не должны отменять новый запуск.
    }
    if (mounted) setState(() => _resumable = null);
  }

  /// Единый запуск/продолжение: прогресс, отмена и разбор исхода.
  ///
  /// [resumeJobId] задан — прогон продолжается по снимку плана: P-путь не
  /// парсит документ и не вызывает LLM-роутер повторно (P7.3).
  Future<void> _executeGeneration(
    GenerationRunRequest request, {
    String? resumeJobId,
  }) async {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final GenerationRunner runner = ref.read(generationRunnerProvider);
    final GenerationAuditLog audit = ref.read(generationAuditLogProvider);
    final ProviderAccount account = request.account;
    final ModelCapabilities auditCapabilities = resolveModelCapabilities(
      account,
    );
    if (resumeJobId == null) {
      audit.add(
        stage: 'run',
        message:
            'Старт генерации: путь=P (единственный), '
            'файлов=${request.documents.length}, пожелания="'
            '${redactedDiagnosticText(request.wishes ?? '', maxLength: 240)}"',
      );
    } else {
      audit.add(
        stage: 'run',
        message:
            'Продолжение P7: job=$resumeJobId, документ и роутер не '
            'вызываются повторно',
      );
    }
    audit.add(
      stage: 'provider',
      message:
          'провайдер=${account.protocol.name}, model=${account.modelId}, '
          'baseUrl=${account.baseUrl}, '
          'strictJsonSchema='
          '${auditCapabilities.supportsStrictJsonSchema?.toString() ?? 'неизвестно'}',
    );
    final GenerationCancellation cancellation = GenerationCancellation();
    setState(() {
      _generating = true;
      _progress = const GenerationProgress(
        phase: GenerationProgressPhase.chunking,
      );
      _cancellation = cancellation;
      _actualTokens = null;
    });
    try {
      final GenerationRunResult result = resumeJobId == null
          ? await runner.run(
              request,
              onProgress: (GenerationProgress progress) {
                if (mounted) setState(() => _progress = progress);
              },
              cancellation: cancellation,
            )
          : await runner.resume(
              resumeJobId,
              request,
              onProgress: (GenerationProgress progress) {
                if (mounted) setState(() => _progress = progress);
              },
              cancellation: cancellation,
            );
      if (!mounted) return;
      setState(() {
        _generating = false;
        _progress = null;
        _actualTokens = result.tokensUsed;
      });
      audit.add(
        stage: 'run',
        message:
            'Итог: карточек=${result.cards.length}, '
            'токенов=${result.tokensUsed}, статус=${result.status.name}',
      );
      if (result.cancelled && result.cards.isEmpty) {
        showAppMessage(context, l10n.generationCancelled);
        return;
      }
      if (result.fatalErrorCode != null && result.cards.isNotEmpty) {
        showAppMessage(
          context,
          generationErrorCodeMessage(
            l10n,
            result.fatalErrorCode!,
            providerReason: result.fatalProviderReason,
          ),
        );
      }
      if (result.cards.isEmpty) {
        if (result.failures.isNotEmpty) {
          // Все фрагменты упали: предпросмотр покажет ошибки и «Повторить
          // неудавшиеся» вместо ложного «пустого ответа» (A6.8).
          await _openPreview(request, result);
          return;
        }
        if (result.duplicatesRemoved > 0) {
          showAppMessage(
            context,
            l10n.generationDuplicatesRemoved(result.duplicatesRemoved),
          );
          return;
        }
        // Валидный ответ модели с пустым массивом cards (правило 13 промпта):
        // материалы без фактов (скан/пустая форма), а не пустой ответ
        // провайдера — повтор не поможет (ADR-021).
        showAppMessage(context, l10n.generationNoCardsFound);
        return;
      }
      // TASK 04, часть 4: если карточек меньше заказа, сообщаем это до
      // предпросмотра и просим подтверждение — без молчаливого «32 из 50».
      final bool proceed = await _confirmShortfallIfNeeded(result);
      if (!mounted || !proceed) return;
      // ADR-059: журнал не записан (нет прав на папку данных) — карточки
      // получены, но пользователь обязан знать, что попытка сохранения в
      // колоду тоже упрётся в запись.
      if (result.journalUnavailable) {
        showAppMessage(context, l10n.generationJournalUnavailable);
      }
      await _openPreview(request, result);
    } on AmbiguousWishesException catch (error) {
      // LLM-роутер не понял пожелание однозначно: генерацию не запускаем и
      // весь документ молча не подставляем. Пользователь уточняет разделы.
      audit.add(
        stage: 'run',
        message:
            'AmbiguousWishesException: ${error.details ?? 'без пояснения'}',
        level: GenerationAuditLevel.error,
      );
      if (!mounted) return;
      setState(() => _generating = false);
      await _showAmbiguousWishesDialog();
    } on GenerationException catch (error) {
      audit.add(
        stage: 'run',
        message:
            'Ошибка генерации: code=${error.code.name}'
            '${error.details == null ? '' : '; details=${error.details}'}'
            '${error.providerReason == null ? '' : '; provider=${error.providerReason}'}',
        level: GenerationAuditLevel.error,
      );
      if (!mounted) return;
      setState(() => _generating = false);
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
      audit.add(
        stage: 'run',
        message: 'Непредвиденная ошибка: ${error.runtimeType}: $error',
        level: GenerationAuditLevel.error,
      );
      // Непредвиденный сбой вне модели: в debug-лог — только тип (ADR-024),
      // пользователю — причина из доменного кода (например, недоступное
      // хранилище), общая строка остаётся последним резервом.
      ref
          .read(generationDiagnosticsProvider)
          .unexpectedFailure(
            operation: 'generation',
            errorType: error.runtimeType.toString(),
          );
      if (!mounted) return;
      setState(() => _generating = false);
      showAppMessage(context, generationErrorMessage(l10n, error));
    } finally {
      if (mounted) {
        setState(() {
          _generating = false;
          _cancellation = null;
        });
        // Сбой мог оставить прогон возобновляемым — баннер обновляется.
        unawaited(_loadResumable());
      }
    }
  }

  /// Продолжает сохранённый прогон (кнопка «Продолжить (N из M)»).
  Future<void> _resumeGeneration() async {
    final GenerationResumeInfo? info = _resumable;
    if (info == null || _generating) return;
    final AppLocalizations l10n = AppLocalizations.of(context);
    if (_anyParsing) {
      showAppMessage(context, l10n.generationFilesParsing);
      return;
    }
    if (_providerNeedsKey) {
      showAppMessage(context, l10n.generationKeyMissing);
      return;
    }
    final ProviderAccount? account = _requestAccount;
    if (account == null || !account.isConfigured) {
      showAppMessage(context, l10n.generationErrorProviderNotConfigured);
      return;
    }
    final String wishes = _wishesController.text.trim();
    final GenerationRunRequest request = GenerationRunRequest(
      // Документ не нужен: материал уже в снимке плана. Поля формы передаются
      // только для предпросмотра (имя колоды/пожелания) и аккаунта.
      documents: _parsedDocuments,
      images: _attachments,
      documentImages: _scanDocumentImages,
      account: account,
      deckName: widget.deckId == null ? _resumeDeckName(l10n, info) : '',
      wishes: wishes.isEmpty ? null : wishes,
      requestedCards: _requestedCards,
      targetDeckId: widget.deckId,
    );
    await _executeGeneration(request, resumeJobId: info.jobId);
  }

  /// Имя колоды для продолжения: поле формы → файл снимка → тема → дефолт.
  String _resumeDeckName(AppLocalizations l10n, GenerationResumeInfo info) {
    final String typed = _deckNameController.text.trim();
    if (typed.isNotEmpty) return typed;
    final String? suggested = info.suggestedDeckName?.trim();
    if (suggested != null && suggested.isNotEmpty) return suggested;
    final String topic = deckNameFromWishes(_wishesController.text);
    if (topic.isNotEmpty) return topic;
    return l10n.generationDeckDefaultName;
  }

  /// «Начать заново»: отменить сохранённый прогон и запустить новый.
  Future<void> _restartResumable() async {
    final GenerationResumeInfo? info = _resumable;
    if (info == null || _generating) return;
    final AppLocalizations l10n = AppLocalizations.of(context);
    try {
      await ref.read(generationRunnerProvider).cancelRun(info.jobId);
    } on Object catch (error) {
      if (!mounted) return;
      showAppMessage(context, generationErrorMessage(l10n, error));
      return;
    }
    if (!mounted) return;
    setState(() => _resumable = null);
    if (_hasContent || _hasWishes) {
      await _generate();
      return;
    }
    // После перезапуска приложения формы пусты: отменять прогон можно, а
    // начинать новый — только с материалами (никакой мёртвой кнопки).
    showAppMessage(context, l10n.generationResumeRestartStopped);
  }

  /// Диалог «пожелание не понято»: единственный выход — уточнить формулировку.
  ///
  /// Сгенерировать весь материал «по умолчанию» здесь нельзя: это вернуло бы
  /// ошибку, ради которой вводился LLM-роутер (ADR-072).
  Future<void> _showAmbiguousWishesDialog() async {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final bool? refine = await showAppDialog<bool>(
      context: context,
      title: l10n.generationWishesAmbiguousTitle,
      bodyBuilder: (BuildContext dialogContext) => Padding(
        padding: const EdgeInsets.only(top: AppSpacing.sm),
        child: Text(
          l10n.generationErrorWishesAmbiguous,
          key: const ValueKey<String>('generation-wishes-ambiguous-message'),
          style: Theme.of(dialogContext).textTheme.bodyMedium,
        ),
      ),
      actionsBuilder: (BuildContext dialogContext) => <Widget>[
        TextButton(
          key: const ValueKey<String>('generation-wishes-ambiguous-close'),
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey<String>('generation-wishes-ambiguous-refine'),
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: Text(l10n.generationWishesAmbiguousRefine),
        ),
      ],
    );
    if (refine == true && mounted) {
      _wishesFocus.requestFocus();
    }
  }

  /// Подтверждение честного недобора (TASK 04, часть 4).
  ///
  /// Пользователь видит «запрошено/создано» и причину (обрыв ответа по лимиту
  /// контекста, исчерпанный материал или иное) **до** предпросмотра: недобор
  /// больше не выглядит как полный успех. `false` — пользователь отказался
  /// продолжать (карточки не импортируются).
  Future<bool> _confirmShortfallIfNeeded(GenerationRunResult result) async {
    final int requested = result.requestedCards;
    final int created = result.cards.length;
    if (requested <= 0 || created >= requested) return true;
    final AppLocalizations l10n = AppLocalizations.of(context);
    final bool contextLimited =
        result.truncatedChunks > 0 ||
        result.failures.any(
          (GenerationChunkFailure failure) =>
              failure.code == GenerationErrorCode.truncated ||
              failure.code == GenerationErrorCode.contextOverflow,
        );
    final bool materialLimited =
        result.exhaustedSectionIds.isNotEmpty || result.skippedBatches > 0;
    final String message = contextLimited
        ? l10n.generationShortfallContext(requested, created)
        : materialLimited
        ? l10n.generationShortfallMaterial(requested, created)
        : l10n.generationShortfallGeneric(requested, created);
    final ThemeData theme = Theme.of(context);
    final bool? proceed = await showAppDialog<bool>(
      context: context,
      title: l10n.generationShortfallTitle,
      bodyBuilder: (BuildContext dialogContext) => Padding(
        padding: const EdgeInsets.only(top: AppSpacing.sm),
        child: Text(
          message,
          key: const ValueKey<String>('generation-shortfall-message'),
          style: theme.textTheme.bodyMedium,
        ),
      ),
      actionsBuilder: (BuildContext dialogContext) => <Widget>[
        TextButton(
          key: const ValueKey<String>('generation-shortfall-cancel'),
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey<String>('generation-shortfall-continue'),
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: Text(l10n.generationShortfallContinue),
        ),
      ],
    );
    return proceed ?? false;
  }

  /// Открывает предпросмотр и переходит в колоду после импорта.
  Future<void> _openPreview(
    GenerationRunRequest request,
    GenerationRunResult result,
  ) async {
    final GenerationImportResult? imported = await Navigator.of(context)
        .push<GenerationImportResult>(
          MaterialPageRoute<GenerationImportResult>(
            builder: (BuildContext context) =>
                GenerationPreviewScreen(request: request, result: result),
          ),
        );
    if (imported != null && mounted && GoRouter.maybeOf(context) != null) {
      // Аудит 2.0 (P1-02): `go` заменял весь стек — у экрана колоды не было
      // пути назад. `pushReplacement` оставляет под колодой точку входа
      // (список колод или экран исходной колоды), поэтому стрелка «назад»
      // работает, а экран генерации не остаётся в истории.
      context.pushReplacement(AppRoutes.deckPath(imported.deckId));
    }
  }

  String _resolveDeckName(
    AppLocalizations l10n,
    List<ParsedDocument> documents,
    List<GenerationAttachment> attachments,
  ) {
    final String typed = _deckNameController.text.trim();
    if (typed.isNotEmpty) return typed;
    final String? fileName = documents.isNotEmpty
        ? documents.first.fileName
        : attachments.isNotEmpty
        ? attachments.first.fileName
        : null;
    if (fileName != null) {
      final String base = p.basenameWithoutExtension(fileName);
      if (base.trim().isNotEmpty) return base.trim();
    }
    // Файлов нет — имя колоды из темы пожелания (fix-gen, Д1).
    final String topic = deckNameFromWishes(_wishesController.text);
    if (topic.isNotEmpty) return topic;
    return l10n.generationDeckDefaultName;
  }

  void _cancel() {
    _cancellation?.cancel();
  }

  /// Единая точка выхода с экрана (находка N1 аудита).
  ///
  /// Во время генерации выход не молчит и не теряет карточки: сначала
  /// подтверждение «Остановить генерацию?», где безопасное действие —
  /// продолжить. После подтверждения генерация отменяется и экран закрывается.
  ///
  /// Аудит v2 (N1): если пользователь уже ввёл тему/пожелания/имя колоды или
  /// прикрепил файлы, «←»/Esc тоже спрашивает — введённое не пропадает молча.
  Future<void> _confirmExit() async {
    final AppLocalizations l10n = AppLocalizations.of(context);
    if (_generating) {
      final bool? stop = await showAppDialog<bool>(
        context: context,
        title: l10n.generationExitRunningTitle,
        subtitle: l10n.generationExitRunningMessage,
        closeLabel: l10n.cancel,
        bodyBuilder: (BuildContext dialogContext) => const SizedBox.shrink(),
        actionsBuilder: (BuildContext dialogContext) => <Widget>[
          TextButton(
            key: const ValueKey<String>('generation-exit-stop'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.generationExitRunningConfirm),
          ),
          FilledButton(
            key: const ValueKey<String>('generation-exit-stay'),
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.generationExitRunningStay),
          ),
        ],
      );
      if (stop != true || !mounted) return;
      _cancellation?.cancel();
      _leave();
      return;
    }
    if (_isDirty) {
      final bool? leave = await showAppDialog<bool>(
        context: context,
        title: l10n.generationDiscardTitle,
        subtitle: l10n.generationDiscardMessage,
        closeLabel: l10n.cancel,
        bodyBuilder: (BuildContext dialogContext) => const SizedBox.shrink(),
        actionsBuilder: (BuildContext dialogContext) => <Widget>[
          TextButton(
            key: const ValueKey<String>('generation-discard-exit'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.generationDiscardExit),
          ),
          FilledButton(
            key: const ValueKey<String>('generation-discard-stay'),
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.generationDiscardStay),
          ),
        ],
      );
      if (leave != true || !mounted) return;
    }
    _leave();
  }

  /// Есть ли в форме введённые данные, которые пропадут при выходе.
  bool get _isDirty =>
      _files.isNotEmpty ||
      _wishesController.text.trim().isNotEmpty ||
      _deckNameController.text.trim().isNotEmpty ||
      _cardCountController.text.trim().isNotEmpty;

  void _leave() {
    final NavigatorState navigator = Navigator.of(context);
    if (navigator.canPop()) navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final Deck? targetDeck = widget.deckId == null
        ? null
        : ref.watch(deckProvider(widget.deckId!)).value;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (bool didPop, Object? result) {
        if (didPop) return;
        unawaited(_confirmExit());
      },
      child: Scaffold(
        // Закреплённая шапка: выход виден всегда, даже когда форма
        // прокручена к «3. Модель и параметры» (находка N1).
        appBar: AppBar(
          leading: IconButton(
            key: const ValueKey<String>('generation-back'),
            tooltip: l10n.generationBackTooltip,
            icon: const Icon(Icons.arrow_back, size: AppSizes.navIcon),
            onPressed: _confirmExit,
          ),
          title: Text(l10n.navAi),
          actions: <Widget>[
            IconButton(
              key: const ValueKey<String>('generation-diagnostics'),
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
        body: SafeArea(
          bottom: false,
          child: _loading
              ? _GenerationLoading(width: AppSizes.wideFormWidth(context))
              : _configError
              ? _buildConfigError(context, l10n)
              : _buildBody(context, l10n, targetDeck),
        ),
        bottomNavigationBar: _loading || _configError
            ? null
            : DecoratedBox(
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerLowest,
                  border: Border(
                    top: BorderSide(
                      color: Theme.of(context).colorScheme.outlineVariant,
                    ),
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
                      // heightFactor: 1 — панель не растягивается на весь
                      // экран (Scaffold даёт нижней панели неограниченную высоту).
                      heightFactor: 1,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: AppSizes.wideFormWidth(context),
                        ),
                        child: _buildActions(l10n),
                      ),
                    ),
                  ),
                ),
              ),
      ),
    );
  }

  /// Ошибка чтения ключей/настроек: сообщение ARB и повтор.
  Widget _buildConfigError(BuildContext context, AppLocalizations l10n) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: AppSizes.dialogMaxWidth),
          child: AppPanel(
            padding: const EdgeInsets.all(AppSpacing.xxl),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                AppIconBadge(
                  icon: Icons.error_outline,
                  color: Theme.of(context).colorScheme.error,
                  size: 48,
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(l10n.settingsLoadError, textAlign: TextAlign.center),
                const SizedBox(height: AppSpacing.md),
                OutlinedButton(
                  key: const ValueKey<String>('generation-config-retry'),
                  onPressed: () {
                    setState(() {
                      _loading = true;
                      _configError = false;
                    });
                    _loadProviderConfig();
                  },
                  child: Text(l10n.retry),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Нижняя панель действий: «Сгенерировать» или прогресс + «Отмена».
  Widget _buildActions(AppLocalizations l10n) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    if (_generating) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _ProgressView(progress: _progress, l10n: l10n),
          const SizedBox(height: AppSpacing.sm),
          // Во время генерации главное на экране — прогресс; «Отмена» —
          // вторичное действие и не спорит с ним по весу (аудит v4, V32).
          Align(
            alignment: Alignment.center,
            child: OutlinedButton.icon(
              key: const ValueKey<String>('generation-cancel'),
              onPressed: _cancel,
              icon: const Icon(Icons.stop_rounded, size: AppSizes.iconSmall),
              label: Text(l10n.cancel),
            ),
          ),
        ],
      );
    }
    // Причина блокировки — рядом с кнопкой (V32): без файлов и темы
    // генерировать нечего, во время локального парсинга нужно дождаться чтения.
    final bool canGenerate = _hasContent || _hasWishes;
    final bool blocked = _anyParsing || !canGenerate;
    final String? blockedReason = !blocked
        ? null
        : _anyParsing
        ? l10n.generationFilesParsing
        : l10n.generationTopicRequired;
    // Локальная переменная: продвижение типа для nullable-поля состояния.
    final ProviderAccount? tariffAccount = _account;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        // R8: перед стартом — предупреждение о пиковом тарифе DeepSeek
        // (цена ×2) и времени, когда станет дешевле. Только в пик и только
        // когда запуск возможен; в off-peak подсказки нет (см. виджет).
        if (canGenerate &&
            tariffAccount != null &&
            isDeepSeekAccount(tariffAccount))
          GenerationPeakTariffHint(
            now: ref.watch(clockProvider).now(),
            providerLabel: tariffAccount.label,
          ),
        // F30/F17: главное действие — кнопка 240–320, а не полоса на всю
        // нижнюю панель; на узком окне занимает доступную ширину.
        Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth:
                  300 * AppAdaptive.factorForContext(context).clamp(1.0, 1.15),
            ),
            child: FilledButton(
              key: const ValueKey<String>('generation-start'),
              onPressed: blocked ? null : _generate,
              // Отключённое состояние читаемо (V32): заливка surfaceContainerHigh,
              // подпись onSurfaceVariant — 7,64:1 в светлой и 8,36:1 в тёмной
              // теме вместо 2,51:1 у умолчания «12 % onSurface» на surface.
              // Для остальных состояний стиль берётся из темы (null → fallback).
              style: AppButtons.large(context).copyWith(
                backgroundColor: WidgetStateProperty.resolveWith<Color?>(
                  (Set<WidgetState> states) =>
                      states.contains(WidgetState.disabled)
                      ? scheme.surfaceContainerHigh
                      : null,
                ),
                foregroundColor: WidgetStateProperty.resolveWith<Color?>(
                  (Set<WidgetState> states) =>
                      states.contains(WidgetState.disabled)
                      ? scheme.onSurfaceVariant
                      : null,
                ),
              ),
              child: Text(l10n.generationStart),
            ),
          ),
        ),
        if (blockedReason != null)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.xs),
            child: Text(
              blockedReason,
              key: const ValueKey<String>('generation-start-hint'),
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
      ],
    );
  }

  /// Тело экрана: во время генерации над формой появляется живой список
  /// карточек (7.14) — колода видна сразу, картинки догружаются на месте.
  Widget _buildBody(
    BuildContext context,
    AppLocalizations l10n,
    Deck? targetDeck,
  ) {
    final Widget form = _buildForm(context, l10n, targetDeck);
    final List<GeneratedCard> liveCards =
        _progress?.cards ?? const <GeneratedCard>[];
    if (!_generating || liveCards.isEmpty) return form;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _LiveCardsStrip(
          cards: liveCards,
          imagesPending: _progress?.imagesPending ?? false,
        ),
        const Divider(height: 1),
        Expanded(child: form),
      ],
    );
  }

  Widget _buildForm(
    BuildContext context,
    AppLocalizations l10n,
    Deck? targetDeck,
  ) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final bool hasContent = _hasContent;
    final GenerationPlan? planPreview = _currentPlanPreview;
    // Оценка показывается только когда есть план: без провайдера/возможностей
    // «0 токенов» вводил бы в заблуждение.
    final bool showEstimate = (hasContent || _hasWishes) && planPreview != null;
    final int estimate = planPreview?.estimate.totalTokens ?? 0;

    final Widget materials = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        // Зона загрузки — одна цель для клика и DnD (V34): внутри нет
        // дублирующей ссылки «Выбрать файлы», высота 168 вместо 272.
        InkWell(
          key: const ValueKey<String>('generation-attach-zone'),
          onTap: _generating ? null : _pickFiles,
          borderRadius: BorderRadius.circular(AppRadii.input),
          child: AppDashedBorder(
            color: _dragging ? scheme.primary : scheme.outlineVariant,
            child: Container(
              constraints: const BoxConstraints(
                minHeight: _attachZoneMinHeight,
              ),
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.lg,
                vertical: AppSpacing.md,
              ),
              decoration: BoxDecoration(
                color: _dragging
                    ? scheme.surfaceContainer
                    : scheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(AppRadii.input),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  Icon(
                    Icons.upload_file_outlined,
                    size: AppSizes.iconLarge,
                    color: scheme.primary,
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  _AttachHint(text: l10n.generationAttachHint),
                ],
              ),
            ),
          ),
        ),
        if (_noProvider || _accountNotConfigured) ...<Widget>[
          const SizedBox(height: AppSpacing.sm),
          _KeyBanner(
            key: const ValueKey<String>('generation-provider-banner'),
            message: l10n.generationErrorProviderNotConfigured,
            actionLabel: l10n.generationOpenSettings,
            onAction: _openSettings,
          ),
        ] else if (_providerNeedsKey) ...<Widget>[
          const SizedBox(height: AppSpacing.sm),
          _KeyBanner(
            key: const ValueKey<String>('generation-key-banner'),
            message: l10n.generationKeyMissing,
            actionLabel: l10n.generationOpenSettings,
            onAction: _openSettings,
          ),
        ],
        const SizedBox(height: AppSpacing.sm),
        if (_files.isEmpty)
          Text(
            l10n.generationFilesEmpty,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          )
        else
          AppPanel(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.xs,
              vertical: AppSpacing.xxs,
            ),
            child: Column(
              children: <Widget>[
                for (var i = 0; i < _files.length; i++)
                  _FileTile(
                    key: ValueKey<String>('generation-file-tile-$i'),
                    file: _files[i],
                    index: i,
                    onRemove: _generating ? null : () => _removeFile(i),
                  ),
              ],
            ),
          ),
      ],
    );

    final Widget parameters = AppPanel(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (widget.deckId == null)
            TextField(
              key: const ValueKey<String>('generation-deck-name'),
              controller: _deckNameController,
              enabled: !_generating,
              decoration: InputDecoration(
                labelText: l10n.generationDeckNameLabel,
                hintText: l10n.generationDeckNameHint,
                border: _fieldBorder,
              ),
            )
          else
            Container(
              key: const ValueKey<String>('generation-target-deck'),
              padding: const EdgeInsets.all(AppSpacing.sm),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(AppRadii.input),
              ),
              child: Row(
                children: <Widget>[
                  Icon(
                    Icons.style_outlined,
                    size: AppSizes.navIcon,
                    color: scheme.primary,
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(
                    child: Text(
                      l10n.generationTargetDeck(targetDeck?.name ?? ''),
                      style: theme.textTheme.bodyMedium,
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: AppSpacing.md),
          TextField(
            key: const ValueKey<String>('generation-cards-count'),
            controller: _cardCountController,
            enabled: !_generating,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: l10n.generationCardsCountLabel,
              hintText: l10n.generationCardsCountHint,
              // Аудит 2.0 (P2-19): явный диапазон и подсказка «пусто — авто».
              helperText: l10n.generationCardsCountHelper,
              helperMaxLines: 2,
              errorText: _cardCountTooLarge
                  ? l10n.generationCardsCountTooLarge
                  : _cardCountInvalid
                  ? l10n.generationCardsCountInvalid
                  : null,
              border: _fieldBorder,
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          // Быстрые пресеты: один клик вместо набора числа. «Авто» очищает поле
          // и возвращает планировщику решение по материалу и бюджету модели.
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            children: <Widget>[
              ChoiceChip(
                key: const ValueKey<String>('generation-count-auto'),
                label: Text(l10n.generationCardsCountLabel),
                selected: _requestedCards == null,
                onSelected: _generating
                    ? null
                    : (bool selected) {
                        if (!selected) return;
                        _cardCountController.clear();
                      },
              ),
              for (final int preset in const <int>[10, 20, 50])
                ChoiceChip(
                  key: ValueKey<String>('generation-count-$preset'),
                  label: Text(l10n.generationCardsCountPreset(preset)),
                  selected: _requestedCards == preset,
                  onSelected: _generating
                      ? null
                      : (bool selected) {
                          if (!selected) return;
                          _cardCountController.text = preset.toString();
                        },
                ),
            ],
          ),
          // §4 задания 7.20: пользовательское значение не меняется и видно
          // строкой «Запрошено: N карточек» сразу под полем.
          if (_requestedCards case final int requested) ...<Widget>[
            const SizedBox(height: AppSpacing.xxs),
            Text(
              l10n.generationPlanRequestedCount(requested),
              key: const ValueKey<String>('generation-plan-requested'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          TextField(
            key: const ValueKey<String>('generation-wishes'),
            controller: _wishesController,
            focusNode: _wishesFocus,
            minLines: 3,
            maxLines: 6,
            enabled: !_generating,
            decoration: InputDecoration(
              labelText: l10n.generationWishesLabel,
              hintText: l10n.generationWishesHint,
              border: _fieldBorder,
            ),
          ),
        ],
      ),
    );

    // Один паттерн выбора (V33): подпись снаружи у обоих контролов,
    // провайдер — чипы по содержимому, модель — поле выбора той же высоты
    // (48 лог. px), без плавающей подписи. «Изменить» — одна текстовая
    // ссылка на настройки провайдеров и ключей.
    final TextStyle? fieldLabel = theme.textTheme.labelLarge?.copyWith(
      color: scheme.onSurfaceVariant,
    );
    // Высота поля выбора 48: контент max(иконка 24, текст 22) + padding
    // 2×11 + рамка 2. Множитель control держит пропорции на 2K/4K.
    final double control = AppAdaptive.factorForContext(context)
        .clamp(1.0, 1.3);
    final EdgeInsets selectContentPadding = EdgeInsets.symmetric(
      horizontal: AppSpacing.sm + AppSpacing.xxs,
      vertical: (AppSpacing.sm - AppSizes.borderWidth) * control,
    );

    final Widget model = AppPanel(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(l10n.generationProviderLabel, style: fieldLabel),
              ),
              // Ровно одна ссылка «Изменить» на блок (V33): настройки
              // провайдеров и ключей (находка F8).
              TextButton(
                key: const ValueKey<String>('generation-model-change'),
                onPressed: _generating ? null : _openSettings,
                child: Text(l10n.generationModelChange),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xxs),
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            children: <Widget>[
              for (final ProviderAccount account in _accounts.accounts)
                ChoiceChip(
                  key: ValueKey<String>('generation-provider-${account.id}'),
                  avatar: Icon(
                    providerProtocolIcon(account.protocol),
                    size: AppSizes.iconSmall,
                  ),
                  label: Text(providerAccountLabel(l10n, account)),
                  selected: _account?.id == account.id,
                  onSelected: _generating
                      ? null
                      : (bool selected) {
                          if (!selected) return;
                          setState(() {
                            _account = account;
                            _modelId = account.modelId;
                          });
                          unawaited(_loadPlanningData());
                        },
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Text(l10n.generationModelLabel, style: fieldLabel),
          const SizedBox(height: AppSpacing.xs),
          if (_account?.preset != null)
            DropdownButtonFormField<String>(
              key: ValueKey<String>('generation-model-${_account?.preset?.id}'),
              initialValue: _modelId ?? _account?.modelId,
              // Подпись уже снаружи: плавающего labelText нет (V33).
              isExpanded: true,
              decoration: InputDecoration(
                contentPadding: selectContentPadding,
                border: _fieldBorder,
              ),
              items: <DropdownMenuItem<String>>[
                for (final ProviderPresetModel model
                    in _account?.preset?.models ??
                        const <ProviderPresetModel>[])
                  DropdownMenuItem<String>(
                    value: model.id,
                    child: Text(model.label),
                  ),
              ],
              onChanged: _generating
                  ? null
                  : (String? value) {
                      setState(() => _modelId = value);
                      unawaited(_loadPlanningData());
                    },
            )
          else
            // Находка F8: раньше здесь было серое поле, которое нельзя было
            // редактировать (мёртвый контрол). Теперь — значение в рамке
            // того же вида, что поле выбора; правка — ссылкой «Изменить».
            Container(
              key: const ValueKey<String>('generation-model-fixed'),
              constraints: const BoxConstraints(
                minHeight: AppSizes.buttonHeightLarge,
              ),
              padding: selectContentPadding,
              decoration: BoxDecoration(
                color: scheme.surfaceContainerLowest,
                borderRadius: BorderRadius.circular(AppRadii.input),
                border: Border.all(
                  color: scheme.outlineVariant,
                  width: AppSizes.borderWidth,
                ),
              ),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      _account?.modelId ?? '',
                      style: theme.textTheme.bodyLarge,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Icon(
                    Icons.lock_outline,
                    size: AppSizes.iconSmall,
                    color: scheme.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          if (showEstimate) ...<Widget>[
            // P4 (ADR-090): оценка токенов и внутренности плана — технический
            // шум; пользователю остаются прогресс, действия и причины отказа.
            if (_technicalUi) ...<Widget>[
              const SizedBox(height: AppSpacing.md),
              Divider(color: scheme.outlineVariant),
              const SizedBox(height: AppSpacing.xs),
              Row(
                children: <Widget>[
                  Icon(
                    Icons.calculate_outlined,
                    size: AppSizes.icon,
                    color: scheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(
                    child: Text(
                      l10n.generationEstimate(estimate),
                      key: const ValueKey<String>('generation-estimate'),
                      style: theme.textTheme.bodyMedium,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.xxs),
              Text(
                _planSummary(l10n, planPreview),
                key: const ValueKey<String>('generation-plan-preview'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
            if (planPreview.validity.isInvalid)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.xxs),
                child: Text(
                  l10n.generationPlanInvalid(
                    _planReason(l10n, planPreview.validity.reason!),
                  ),
                  key: const ValueKey<String>('generation-plan-invalid'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.error,
                  ),
                ),
              )
            else
              // P4 (ADR-090): метод сам решает, что показать. Технические
              // предупреждения о характеристиках модели скрыты, сообщения о
              // потерях материала и его нехватке видны всегда — гейт стоит
              // внутри `_planWarningWidgets`, а не вокруг вызова.
              ..._planWarningWidgets(l10n, planPreview, theme),
            if (_technicalUi &&
                planPreview.validity.isValid &&
                planPreview.chunks.isNotEmpty)
              GenerationPlanDetails(
                plan: planPreview,
                model: (_modelId ?? _account?.modelId ?? '').trim(),
                // Лимиты — выбранной модели, а не исходного аккаунта: иначе
                // после смены модели блок показывал бы чужие/пустые данные.
                limits: _planLimitsFor(_requestAccount),
              ),
          ],
          if (_technicalUi && _actualTokens != null) ...<Widget>[
            const SizedBox(height: AppSpacing.xxs),
            Text(
              l10n.generationTokensUsed(_actualTokens!),
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );

    return DropTarget(
      onDragEntered: (_) => setState(() => _dragging = true),
      onDragExited: (_) => setState(() => _dragging = false),
      onDragDone: _handleDrop,
      enable: !_generating,
      child: ListView(
        padding: EdgeInsets.zero,
        children: <Widget>[
          AppContentWidth(
            maxWidth: AppSizes.wideFormWidth(context),
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.md,
              AppSpacing.xs,
              AppSpacing.md,
              AppSpacing.xxl,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                // Аудит 2.0 (P3-11): служебный надзаголовок «Нейросетевой
                // модуль» дублировал H1 и занимал вертикаль — убран.
                // P3-03 (REDESIGN-30): H1 переносится по словам, а не режется
                // ellipsis на 320 px при 150 % («Генерация карточек с…»).
                AppPageHeader(
                  title: l10n.generationPageTitle,
                  subtitle: Text(l10n.generationSubtitle),
                  wrapTitle: true,
                ),
                if (_resumable
                    case final GenerationResumeInfo info) ...<Widget>[
                  const SizedBox(height: AppSpacing.md),
                  _ResumeBanner(
                    info: info,
                    enabled: !_generating,
                    onContinue: _resumeGeneration,
                    onRestart: _restartResumable,
                  ),
                ],
                const SizedBox(height: AppSpacing.xl),
                GenerationSectionLabel(
                  label: l10n.generationSectionMaterials,
                  trailing: _files.isEmpty
                      ? null
                      : l10n.generationFilesAttached(_files.length),
                ),
                const SizedBox(height: AppSpacing.xs),
                materials,
                const SizedBox(height: AppSpacing.xl),
                GenerationSectionLabel(label: l10n.generationSectionParameters),
                const SizedBox(height: AppSpacing.xs),
                parameters,
                if (_wishesController.text.trim().isNotEmpty ||
                    _parsedDocuments.isNotEmpty) ...<Widget>[
                  const SizedBox(height: AppSpacing.md),
                  // UI Ц5 (S5-P4.1): строка-вход в лист «Что я понял».
                  // Разбор и summary строятся лениво — в обработчике тапа.
                  IntentPreviewRow(
                    summary: l10n.generationIntentRowSummary,
                    onTap: _openIntentPreview,
                  ),
                ],
                const SizedBox(height: AppSpacing.xl),
                GenerationSectionLabel(label: l10n.generationSectionModel),
                const SizedBox(height: AppSpacing.xs),
                model,
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Строка «запрошено/достижимо» под оценкой токенов (TASK 03).
  ///
  /// P2: перед планом — предварительная оценка с `≈` («если фактов больше,
  /// получится N»). Оценка не ограничивает запуск: план всё равно на N.
  String _planSummary(AppLocalizations l10n, GenerationPlan plan) {
    final String planLine;
    if (plan.requestedCards > 0) {
      planLine = l10n.generationPlanPreview(
        plan.chunks.length,
        plan.plannedRequests,
        plan.requestedCards,
        plan.achievableCards,
      );
    } else {
      planLine = l10n.generationPlanPreviewAuto(
        plan.chunks.length,
        plan.plannedRequests,
        plan.achievableCards,
      );
    }
    final int? capacity = plan.quotaCapacity;
    if (capacity == null || plan.requestedCards <= 0) return planLine;
    return '${l10n.generationPlanEstimate(capacity, plan.requestedCards)}\n'
        '$planLine';
  }

  /// Предупреждения плана до запуска: реальные причины ограничений.
  List<Widget> _planWarningWidgets(
    AppLocalizations l10n,
    GenerationPlan plan,
    ThemeData theme,
  ) {
    final List<String> messages = <String>[
      for (final PlanWarningCode code in plan.validity.warnings)
        // P4 (ADR-090): технические предупреждения о характеристиках модели
        // скрыты, сообщения о потерях материала и его нехватке — всегда видны.
        if (_technicalUi || !isTechnicalPlanWarning(code))
          if (planWarningMessage(l10n, plan, code) case final String message)
            message,
    ];
    return <Widget>[
      for (var index = 0; index < messages.length; index++)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            messages[index],
            key: ValueKey<String>('generation-plan-warning-$index'),
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.tertiary,
            ),
          ),
        ),
    ];
  }

  static OutlineInputBorder get _fieldBorder =>
      OutlineInputBorder(borderRadius: BorderRadius.circular(AppRadii.input));
}

/// Одна строка списка прикреплённых файлов со статусом парсинга.
class _FileTile extends StatelessWidget {
  const _FileTile({
    required this.file,
    required this.index,
    required this.onRemove,
    super.key,
  });

  final _AttachedFile file;
  final int index;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final ThemeData theme = Theme.of(context);
    final DocumentFormat? format = documentFormatFromFileName(file.picked.name);
    final AttachmentMediaType? imageType = attachmentMediaTypeForFileName(
      file.picked.name,
    );
    final String status = switch (file.status) {
      _FileStatus.parsing => l10n.generationFileParsing,
      _FileStatus.parsed => l10n.generationFileParsed,
      _FileStatus.image => l10n.generationFileImage,
      _FileStatus.scanned => l10n.generationFileScannedPdf,
      _FileStatus.pdfPages =>
        file.scanTotalPages > 0
            ? l10n.generationFilePdfPagesSelected(
                file.scanPageNumbers.join(', '),
                file.scanTotalPages,
              )
            : l10n.generationFilePdfPages,
      _FileStatus.failed => parserErrorCodeMessage(
        l10n,
        file.errorCode ?? ParserErrorCode.unreadableFile,
      ),
    };
    final String? size = file.picked.sizeBytes <= 0
        ? null
        : formatFileSize(l10n, file.picked.sizeBytes);
    return ListTile(
      leading: Icon(
        imageType == null ? _formatIcon(format) : Icons.image_outlined,
        size: AppSizes.iconLarge,
      ),
      title: Text(file.picked.name),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (size != null) Text(size),
          Text(
            status,
            style: file.status == _FileStatus.failed
                ? theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.error,
                  )
                : null,
          ),
        ],
      ),
      trailing: IconButton(
        key: ValueKey<String>('generation-file-remove-$index'),
        tooltip: l10n.generationFileRemoveTooltip,
        onPressed: onRemove,
        icon: const Icon(Icons.close, size: AppSizes.iconLarge),
      ),
    );
  }

  IconData _formatIcon(DocumentFormat? format) {
    return switch (format) {
      DocumentFormat.pdf => Icons.picture_as_pdf_outlined,
      DocumentFormat.docx || DocumentFormat.odt => Icons.description_outlined,
      DocumentFormat.xlsx => Icons.table_chart_outlined,
      DocumentFormat.pptx => Icons.slideshow_outlined,
      DocumentFormat.rtf ||
      DocumentFormat.txt ||
      DocumentFormat.md => Icons.text_snippet_outlined,
      DocumentFormat.doc ||
      DocumentFormat.ppt ||
      DocumentFormat.xls => Icons.block_outlined,
      null => Icons.insert_drive_file_outlined,
    };
  }
}

/// Форматирует размер файла строкой ARB.
String formatFileSize(AppLocalizations l10n, int sizeBytes) {
  if (sizeBytes < 1024) return l10n.generationFileSizeBytes(sizeBytes);
  if (sizeBytes < 1024 * 1024) {
    return l10n.generationFileSizeKb((sizeBytes / 1024).ceil());
  }
  return l10n.generationFileSizeMb((sizeBytes / (1024 * 1024)).ceil());
}

/// Подсказка зоны загрузки: инструкция и перечень форматов.
///
/// Строка ARB `generationAttachHint` уже перечисляет поддерживаемые форматы
/// (V34). Второе предложение показываем мелким кеглем — как отдельную строку
/// форматов, не добавляя новый ключ локализации: текст остаётся дословно
/// одним и тем же (его проверяют тесты), меняется только начертание.
class _AttachHint extends StatelessWidget {
  const _AttachHint({required this.text});

  /// Полный текст подсказки из ARB.
  final String text;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final TextStyle? instruction = theme.textTheme.bodyMedium?.copyWith(
      color: scheme.onSurface,
    );
    final TextStyle? formats = theme.textTheme.bodySmall?.copyWith(
      color: scheme.onSurfaceVariant,
    );
    // Делим по первому «. »: инструкция → форматная строка. Если формулировку
    // ARB изменят и разделителя не будет, рендерим текст целиком.
    final int split = text.indexOf('. ');
    final List<InlineSpan> spans = split > 0 && split + 2 < text.length
        ? <InlineSpan>[
            TextSpan(text: '${text.substring(0, split + 1)} '),
            TextSpan(text: text.substring(split + 2), style: formats),
          ]
        : <InlineSpan>[TextSpan(text: text)];
    return Text.rich(
      TextSpan(style: instruction, children: spans),
      textAlign: TextAlign.center,
    );
  }
}

/// Баннер сохранённого прогона «Продолжить (N из M)» / «Начать заново» (P7.3).
class _ResumeBanner extends StatelessWidget {
  const _ResumeBanner({
    required this.info,
    required this.enabled,
    required this.onContinue,
    required this.onRestart,
  });

  final GenerationResumeInfo info;
  final bool enabled;
  final Future<void> Function() onContinue;
  final Future<void> Function() onRestart;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    return Container(
      key: const ValueKey<String>('generation-resume-banner'),
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: scheme.secondaryContainer,
        borderRadius: BorderRadius.circular(AppRadii.input),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(
                Icons.restore_rounded,
                size: AppSizes.icon,
                color: scheme.onSecondaryContainer,
              ),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Text(
                  l10n.generationResumeTitle,
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: scheme.onSecondaryContainer,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xxs),
          Text(
            l10n.generationResumeProgress(
              info.acceptedCards,
              info.plannedCards,
            ),
            key: const ValueKey<String>('generation-resume-progress'),
            style: theme.textTheme.bodyMedium?.copyWith(
              color: scheme.onSecondaryContainer,
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          // Действия переносятся, а не сжимаются: длинная подпись «Продолжить
          // (N из M)» на узком экране не должна обрезаться.
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            alignment: WrapAlignment.end,
            children: <Widget>[
              TextButton(
                key: const ValueKey<String>('generation-resume-restart'),
                onPressed: enabled ? onRestart : null,
                child: Text(l10n.generationResumeRestart),
              ),
              FilledButton(
                key: const ValueKey<String>('generation-resume-continue'),
                onPressed: enabled ? onContinue : null,
                child: Text(
                  l10n.generationResumeContinue(
                    info.acceptedCards,
                    info.plannedCards,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Баннер «ключ не задан / сервер не настроен» с переходом в настройки.
class _KeyBanner extends StatelessWidget {
  const _KeyBanner({
    required this.message,
    required this.actionLabel,
    required this.onAction,
    super.key,
  });

  final String message;
  final String actionLabel;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    // Находка D15/A1 аудита: ссылка «Открыть настройки» сливалась с фоном
    // (контраст 1,36:1). Баннер — errorContainer, все элементы — на
    // onErrorContainer (≥ 4,5:1 в обеих темах).
    // TASK 04 (M-02-класс): на телефоне «иконка + текст + ссылка» в одном Row
    // отнимал у текста ширину, и баннер превращался в узкую колонку. На
    // мобильной ширине — вертикальный блок: текст на всю ширину, действие под
    // ним (то же правило, что у мобильного Empty State).
    final bool stacked =
        MediaQuery.sizeOf(context).width < AppSizes.mobileBreakpoint;
    final Widget icon = Icon(
      Icons.key_off_outlined,
      size: AppSizes.iconLarge,
      color: scheme.onErrorContainer,
    );
    final Widget text = Text(
      message,
      style: theme.textTheme.bodyMedium?.copyWith(
        color: scheme.onErrorContainer,
      ),
    );
    final Widget action = TextButton(
      key: const ValueKey<String>('generation-open-settings'),
      style: TextButton.styleFrom(
        foregroundColor: scheme.onErrorContainer,
        textStyle: theme.textTheme.labelLarge?.copyWith(
          decoration: TextDecoration.underline,
          decorationColor: scheme.onErrorContainer,
        ),
      ),
      onPressed: onAction,
      child: Text(actionLabel),
    );
    return Container(
      key: const ValueKey<String>('generation-key-missing'),
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.sm + 4,
        AppSpacing.xs,
        AppSpacing.xs,
        AppSpacing.xs,
      ),
      decoration: BoxDecoration(
        color: scheme.errorContainer,
        borderRadius: BorderRadius.circular(AppRadii.input),
      ),
      child: stacked
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    icon,
                    const SizedBox(width: AppSpacing.xs),
                    Expanded(child: text),
                  ],
                ),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: action,
                ),
              ],
            )
          : Row(
              children: <Widget>[
                icon,
                const SizedBox(width: AppSpacing.xs),
                Expanded(child: text),
                action,
              ],
            ),
    );
  }
}

/// Индикатор прогресса генерации (P-путь).
class _ProgressView extends StatelessWidget {
  const _ProgressView({required this.progress, required this.l10n});

  final GenerationProgress? progress;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final GenerationProgress? value = progress;
    final String text;
    switch (value?.phase) {
      case GenerationProgressPhase.sending:
        text = l10n.generationProgressSending(
          value?.chunkIndex ?? 1,
          value?.chunkCount ?? 1,
        );
      case GenerationProgressPhase.receiving:
        text = l10n.generationProgressReceiving;
      case GenerationProgressPhase.chunking:
      case null:
        text = l10n.generationProgressReading;
    }
    return Column(
      key: const ValueKey<String>('generation-progress'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const LinearProgressIndicator(minHeight: AppSizes.progressHeight),
        const SizedBox(height: AppSpacing.xs),
        Text(
          text,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurface),
        ),
        const SizedBox(height: AppSpacing.xs),
        GenerationV3ProgressView(
          phase: value?.phase,
          accepted: value?.cards.length ?? 0,
          requested: value?.requestedCards ?? 0,
        ),
      ],
    );
  }
}

/// Живой список принятых карточек во время генерации (7.14).
///
/// Показывает карточки сразу после ответа модели; у карточек без картинки —
/// скелетон, который заменяется изображением, как только его нашли/нарисовали.
class _LiveCardsStrip extends StatelessWidget {
  const _LiveCardsStrip({required this.cards, required this.imagesPending});

  final List<GeneratedCard> cards;
  final bool imagesPending;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final ThemeData theme = Theme.of(context);
    return SizedBox(
      // Высота полосы живых карточек: превью картинки 96 + две строки
      // текста + отступы. Размер осмысленный (карточка, а не типографика).
      height: 216,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.md,
              AppSpacing.xs,
              AppSpacing.md,
              AppSpacing.xxs,
            ),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    l10n.generationLiveCardsTitle(cards.length),
                    key: const ValueKey<String>('generation-live-title'),
                    style: theme.textTheme.titleSmall,
                  ),
                ),
                if (imagesPending)
                  Text(
                    l10n.generationLiveImagesPending,
                    key: const ValueKey<String>('generation-live-pending'),
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: ListView.separated(
              key: const ValueKey<String>('generation-live-cards'),
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.md,
                0,
                AppSpacing.md,
                AppSpacing.xs,
              ),
              itemCount: cards.length,
              separatorBuilder: (BuildContext context, int index) =>
                  const SizedBox(width: AppSpacing.xs),
              itemBuilder: (BuildContext context, int index) {
                final GeneratedCard card = cards[index];
                // Живая карточка — лицевая сторона: изображения ответа здесь
                // не показываются (ADR-042).
                final GeneratedCardImage? image = card.questionImages.isEmpty
                    ? null
                    : card.questionImages.first;
                return SizedBox(
                  // Ширина/высота превью — размер карточки полосы.
                  width: 190,
                  child: Card(
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        SizedBox(
                          height: 96,
                          child: image == null
                              ? Center(
                                  child: Icon(
                                    Icons.image_outlined,
                                    size: AppSizes.iconLarge,
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                )
                              : CardImageView(
                                  bytes: image.bytes,
                                  kind: image.kind,
                                  maxHeight: 96,
                                ),
                        ),
                        Padding(
                          padding: const EdgeInsets.all(AppSpacing.xs),
                          child: Text(
                            card.front,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// Скелетон экрана генерации: заголовок, зона файлов и группы параметров
/// вместо голого спиннера (F22).
class _GenerationLoading extends StatelessWidget {
  const _GenerationLoading({required this.width});

  final double width;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppSpacing.xl),
      child: Center(
        child: SizedBox(
          width: width,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              const AppSkeleton(width: 320, height: 40),
              const SizedBox(height: AppSpacing.sm),
              const AppSkeleton(width: 420, height: 16),
              const SizedBox(height: AppSpacing.xl),
              const AppSkeleton(height: 168),
              const SizedBox(height: AppSpacing.lg),
              const AppSkeleton(height: 64),
              const SizedBox(height: AppSpacing.sm),
              const AppSkeleton(height: 64),
              const SizedBox(height: AppSpacing.sm),
              const AppSkeleton(height: 96),
            ],
          ),
        ),
      ),
    );
  }
}
