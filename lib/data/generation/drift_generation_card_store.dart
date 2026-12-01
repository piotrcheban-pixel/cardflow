/// Импорт сгенерированных карточек в drift-БД (SPEC A8.5 шаги 9–11, ADR-015).
library;

import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import 'package:cardflow/data/db/app_database.dart';
import 'package:cardflow/data/db/epoch.dart';
import 'package:cardflow/data/transfer/media_store.dart';
import 'package:cardflow/domain/cards/card.dart';
import 'package:cardflow/domain/cards/card_media_json.dart';
import 'package:cardflow/domain/cards/card_scheduling.dart';
import 'package:cardflow/domain/cards/content_hash.dart';
import 'package:cardflow/domain/cards/media_metadata.dart';
import 'package:cardflow/domain/generation/generated_card.dart';
import 'package:cardflow/domain/generation/generated_card_image.dart';
import 'package:cardflow/domain/generation/generated_card_json.dart';
import 'package:cardflow/domain/generation/generation_card_store.dart';
import 'package:cardflow/domain/generation/generation_error.dart';
import 'package:cardflow/domain/generation/generation_failure_reason.dart';
import 'package:cardflow/domain/generation/storage_failure.dart';
import 'package:cardflow/domain/generation/image_bytes.dart';

/// Импорт карточек поверх drift-БД.
///
/// Всё пишется одной транзакцией: создание/выбор колоды, дедупликация внутри
/// транзакции, карточки и обновление `generation_jobs.result_deck_id`.
/// `basic_reversed` создаёт две строки с взаимными `sibling_id` (SPEC A5).
class DriftGenerationCardStore implements GenerationCardStore {
  /// Создаёт хранилище поверх БД.
  ///
  /// [mediaStore] нужен для записи найденных иллюстраций (итерация 7.9).
  DriftGenerationCardStore(this.database, {this.mediaStore});

  /// БД приложения.
  final AppDatabase database;

  /// Файловое хранилище иллюстраций карточек.
  final MediaStore? mediaStore;

  static const Uuid _uuid = Uuid();

  @override
  Future<Set<String>> existingContentHashes(String deckId) async {
    try {
      final List<CardRow> rows = await (database.select(
        database.cards,
      )..where((table) => table.deckId.equals(deckId))).get();
      return _hashesOf(rows);
    } on Object catch (error) {
      // Сбой чтения БД — доменный код: UI покажет «хранилище недоступно», а не
      // общую строку. Пишется только тип/текст локальной ошибки, без карточек.
      throw GenerationException(
        GenerationErrorCode.storageUnavailable,
        details: 'read cards for dedup: ${error.runtimeType}: $error',
        failureReason: GenerationFailureReason.storage,
      );
    }
  }

  @override
  Future<GenerationImportResult> importGeneratedCards({
    required String? deckId,
    required String deckName,
    required List<GeneratedCard> cards,
    required String jobId,
    required DateTime now,
  }) async {
    if (cards.isEmpty) {
      return GenerationImportResult(
        deckId: deckId ?? '',
        importedCards: 0,
        skippedDuplicates: 0,
      );
    }
    final String trimmedName = deckName.trim();
    if (deckId == null && trimmedName.isEmpty) {
      throw ArgumentError.value(
        deckName,
        'deckName',
        'Имя новой колоды обязательно',
      );
    }
    final DateTime utcNow = now.toUtc();
    final int epochNow = toEpochMs(utcNow);

    final List<String> writtenPaths = <String>[];
    final List<String> consumedStaging = <String>[];
    var failedImages = 0;
    try {
      final GenerationImportResult
      result = await database.transaction<GenerationImportResult>(() async {
        final String resolvedDeckId = await _resolveDeck(
          deckId: deckId,
          trimmedName: trimmedName,
          epochNow: epochNow,
        );

        final Set<String> existing = await existingContentHashes(
          resolvedDeckId,
        );
        final List<GeneratedCard> accepted = <GeneratedCard>[];
        var skippedDuplicates = 0;
        for (final GeneratedCard card in cards) {
          if (_isDuplicate(card, existing)) {
            skippedDuplicates++;
            continue;
          }
          accepted.add(card);
        }

        for (final GeneratedCard card in accepted) {
          // 7.19 (ADR-042): изображения вопроса и ответа пишутся независимо;
          // пустые/повреждённые байты не сохраняются (ADR-041).
          final List<_PreparedImage> questionImages = <_PreparedImage>[];
          for (final GeneratedCardImage image in card.questionImages) {
            final _PreparedImage? prepared = await _writeImage(
              image,
              writtenPaths,
              onStorageFailure: () => failedImages++,
              consumedStaging: consumedStaging,
            );
            if (prepared != null) questionImages.add(prepared);
          }
          final List<_PreparedImage> answerImages = <_PreparedImage>[];
          for (final GeneratedCardImage image in card.answerImages) {
            final _PreparedImage? prepared = await _writeImage(
              image,
              writtenPaths,
              onStorageFailure: () => failedImages++,
              consumedStaging: consumedStaging,
            );
            if (prepared != null) answerImages.add(prepared);
          }
          final String cardId = await _insertCard(
            card: card,
            deckId: resolvedDeckId,
            epochNow: epochNow,
            questionMediaIds: <String>[
              for (final _PreparedImage image in questionImages) image.id,
            ],
            answerMediaIds: <String>[
              for (final _PreparedImage image in answerImages) image.id,
            ],
          );
          for (final _PreparedImage image in questionImages) {
            await _insertMedia(image, cardId);
          }
          for (final _PreparedImage image in answerImages) {
            await _insertMedia(image, cardId);
          }
        }

        await _markJobResultDeck(jobId, resolvedDeckId);

        return GenerationImportResult(
          deckId: resolvedDeckId,
          importedCards: accepted.length,
          skippedDuplicates: skippedDuplicates,
          failedImages: failedImages,
        );
      });
      await _deleteStaging(consumedStaging);
      return result;
    } on Object catch (error) {
      await _deleteFiles(writtenPaths);
      throw _importFailure(error);
    }
  }

  /// Импортирует в колоду черновики прогона [runId] — одной транзакцией.
  ///
  /// TASK «Срез 8»: импорт идемпотентен по (`run_id`, `content_hash`).
  /// Импортируются только ещё не импортированные черновики (второй рубеж —
  /// дедупликация по хешу колоды, как у [importGeneratedCards]); отметка об
  /// импорте (`imported_card_id`, `imported_at`) пишется в **той же**
  /// транзакции, поэтому повторный вызов не создаёт дублей, а первый —
  /// атомарен: либо карточки и отметки, либо ничего.
  Future<GenerationImportResult> importRunCards({
    required String runId,
    required String? deckId,
    required String deckName,
    required DateTime now,
  }) async {
    final String trimmedName = deckName.trim();
    if (deckId == null && trimmedName.isEmpty) {
      throw ArgumentError.value(
        deckName,
        'deckName',
        'Имя новой колоды обязательно',
      );
    }
    final DateTime utcNow = now.toUtc();
    final int epochNow = toEpochMs(utcNow);

    final List<String> writtenPaths = <String>[];
    final List<String> consumedStaging = <String>[];
    var failedImages = 0;
    try {
      final GenerationImportResult result = await database
          .transaction<GenerationImportResult>(() async {
            final List<CardDraftRow> pendingRows =
                await (database.select(database.cardDrafts)..where(
                      (table) =>
                          table.runId.equals(runId) & table.importedAt.isNull(),
                    ))
                    .get();
            final GenerationRunRow? run = await (database.select(
              database.generationRuns,
            )..where((table) => table.id.equals(runId))).getSingleOrNull();
            if (run == null) {
              throw StateError('Прогон не найден: $runId');
            }
            // Порядок — порядок принятия карточек: стабилен между вызовами.
            pendingRows.sort((CardDraftRow a, CardDraftRow b) {
              final int byTime = a.createdAt.compareTo(b.createdAt);
              return byTime != 0 ? byTime : a.id.compareTo(b.id);
            });

            final String resolvedDeckId = await _resolveDeck(
              deckId: deckId,
              trimmedName: trimmedName,
              epochNow: epochNow,
            );
            final Set<String> existing = await existingContentHashes(
              resolvedDeckId,
            );
            final List<CardDraftRow> accepted = <CardDraftRow>[];
            var skippedDuplicates = 0;
            for (final CardDraftRow row in pendingRows) {
              final GeneratedCard card = _decodeDraft(row);
              if (_isDuplicate(card, existing)) {
                skippedDuplicates++;
                continue;
              }
              accepted.add(row);
            }

            for (final CardDraftRow row in accepted) {
              final GeneratedCard card = _decodeDraft(row);
              final List<_PreparedImage> questionImages = <_PreparedImage>[];
              for (final GeneratedCardImage image in card.questionImages) {
                final _PreparedImage? prepared = await _writeImage(
                  image,
                  writtenPaths,
                  onStorageFailure: () => failedImages++,
                  consumedStaging: consumedStaging,
                );
                if (prepared != null) questionImages.add(prepared);
              }
              final List<_PreparedImage> answerImages = <_PreparedImage>[];
              for (final GeneratedCardImage image in card.answerImages) {
                final _PreparedImage? prepared = await _writeImage(
                  image,
                  writtenPaths,
                  onStorageFailure: () => failedImages++,
                  consumedStaging: consumedStaging,
                );
                if (prepared != null) answerImages.add(prepared);
              }
              final String cardId = await _insertCard(
                card: card,
                deckId: resolvedDeckId,
                epochNow: epochNow,
                questionMediaIds: <String>[
                  for (final _PreparedImage image in questionImages) image.id,
                ],
                answerMediaIds: <String>[
                  for (final _PreparedImage image in answerImages) image.id,
                ],
              );
              for (final _PreparedImage image in questionImages) {
                await _insertMedia(image, cardId);
              }
              for (final _PreparedImage image in answerImages) {
                await _insertMedia(image, cardId);
              }
              await (database.update(
                database.cardDrafts,
              )..where((table) => table.id.equals(row.id))).write(
                CardDraftsCompanion(
                  importedCardId: Value<String>(cardId),
                  importedAt: Value<int>(epochNow),
                ),
              );
            }

            await (database.update(
              database.generationRuns,
            )..where((table) => table.id.equals(runId))).write(
              GenerationRunsCompanion(
                deckId: Value<String>(resolvedDeckId),
                updatedAt: Value<int>(epochNow),
              ),
            );
            await _markJobResultDeck(runId, resolvedDeckId);

            return GenerationImportResult(
              deckId: resolvedDeckId,
              importedCards: accepted.length,
              skippedDuplicates: skippedDuplicates,
              failedImages: failedImages,
            );
          });
      await _deleteStaging(consumedStaging);
      return result;
    } on Object catch (error) {
      await _deleteFiles(writtenPaths);
      throw _importFailure(error);
    }
  }

  /// Карточка из строки черновика; битый JSON — [StateError] вызывающего слоя.
  GeneratedCard _decodeDraft(CardDraftRow row) {
    final Object? decoded = jsonDecode(row.cardJson);
    if (decoded is! Map<String, Object?>) {
      throw StateError('Черновик карточки повреждён: ${row.id}');
    }
    return decodeGeneratedCardJson(decoded);
  }

  /// Колода результата: существующая [deckId] или новая с именем [trimmedName].
  Future<String> _resolveDeck({
    required String? deckId,
    required String trimmedName,
    required int epochNow,
  }) async {
    if (deckId == null) {
      final String resolvedDeckId = _uuid.v4();
      await database
          .into(database.decks)
          .insert(
            DecksCompanion.insert(
              id: resolvedDeckId,
              name: trimmedName,
              createdAt: epochNow,
              updatedAt: epochNow,
            ),
          );
      return resolvedDeckId;
    }
    final DeckRow? deck = await (database.select(
      database.decks,
    )..where((table) => table.id.equals(deckId))).getSingleOrNull();
    if (deck == null) {
      throw StateError('Колода не найдена: $deckId');
    }
    await (database.update(database.decks)
          ..where((table) => table.id.equals(deckId)))
        .write(DecksCompanion(updatedAt: Value<int>(epochNow)));
    return deckId;
  }

  /// Сбой импорта → доменный код хранилища, если причина в локальном
  /// хранилище (ADR-059).
  ///
  /// Раньше сбой транзакции доходил до UI сырым исключением, и предпросмотр
  /// показывал общую строку «Не удалось добавить карточки». Теперь
  /// `storageUnavailable` говорит, что именно недоступно; собственные ошибки
  /// (`StateError` про ненайденную колоду) остаются как есть.
  Object _importFailure(Object error) {
    if (error is GenerationException) return error;
    if (!isStorageFailure(error)) return error;
    return GenerationException(
      GenerationErrorCode.storageUnavailable,
      details: 'import cards: ${error.runtimeType}: $error',
      failureReason: GenerationFailureReason.storage,
    );
  }

  /// Пишет колоду результата в журнал задания; сбой не отменяет импорт.
  ///
  /// Карточки к этому моменту уже записаны, а указатель колоды — диагностика
  /// (A8.5 шаг 12). Откатывать из-за него данные пользователя нельзя (ADR-059).
  Future<void> _markJobResultDeck(String jobId, String deckId) async {
    try {
      await (database.update(database.generationJobs)
            ..where((table) => table.id.equals(jobId)))
          .write(GenerationJobsCompanion(resultDeckId: Value<String>(deckId)));
    } on Object {
      // Журнал недоступен — указатель не критичен для карточек.
    }
  }

  /// Пишет иллюстрацию в `MediaStore` и готовит строку `media`.
  /// С 7.14 рядом с файлом пишутся метаданные атрибуции и флаг заглушки
  /// (`<путь>.meta.json`): провайдер, ссылка, автор, лицензия, запрос модели.
  ///
  /// ADR-059: сбой записи файла (нет прав на каталог, занятый путь, нет места)
  /// **не отменяет карточку** — иллюстрация пропускается, импорт продолжается,
  /// [onStorageFailure] считает потерю для UI. Метаданные не критичны: их сбой
  /// карточку и файл не трогает.
  Future<_PreparedImage?> _writeImage(
    GeneratedCardImage? image,
    List<String> writtenPaths, {
    void Function()? onStorageFailure,
    List<String>? consumedStaging,
  }) async {
    if (image == null) return null;
    final MediaStore? store = mediaStore;
    final String? stagingPath = image.localPath;
    // v2-черновик хранит путь, а не байты: читаем файл из staging. Пропавший
    // файл — потеря картинки, но не карточки (ADR-059).
    var bytes = image.bytes;
    MediaMetadata? stagedMetadata;
    if (bytes.isEmpty && stagingPath != null) {
      if (store == null) {
        onStorageFailure?.call();
        return null;
      }
      try {
        final List<int>? read = await store.readMedia(stagingPath);
        if (read == null) {
          onStorageFailure?.call();
          return null;
        }
        bytes = Uint8List.fromList(read);
        stagedMetadata = await store.readMetadata(stagingPath);
      } on Object {
        onStorageFailure?.call();
        return null;
      }
    }
    // Пустые/повреждённые байты или MIME, не совпадающий с сигнатурой, — не
    // изображение: не пишем файл и не создаём строку `media` (7.19).
    if (!isSupportedImageBytes(bytes) ||
        !imageBytesMatchMediaType(bytes, image.mediaType)) {
      return null;
    }
    if (store == null) {
      // Отсутствие MediaStore — ошибка проводки, но карточка важнее картинки:
      // фиксируем потерю числом, а не отменой всей транзакции.
      onStorageFailure?.call();
      return null;
    }
    final String id = _uuid.v4();
    final String path = 'media/$id.${image.fileExtension}';
    try {
      await store.writeMedia(relativePath: path, bytes: bytes);
    } on Object {
      onStorageFailure?.call();
      return null;
    }
    writtenPaths.add(path);
    if (stagingPath != null) consumedStaging?.add(stagingPath);
    try {
      await store.writeMetadata(
        relativePath: path,
        metadata: MediaMetadata(
          provider: image.provider,
          sourceUrl: stagedMetadata?.sourceUrl ?? image.sourceUrl,
          author: image.author,
          license: image.license,
          query: image.query.trim().isEmpty
              ? stagedMetadata?.query
              : image.query.trim(),
          fallbackQuery: image.fallbackQuery,
          kind: image.kind,
        ),
      );
    } on Object {
      // Метаданные атрибуции — побочный файл: без них иллюстрация остаётся.
    }
    return _PreparedImage(
      id: id,
      path: path,
      mimeType: image.mimeType,
      size: bytes.length,
    );
  }

  /// Строка `media` для иллюстрации карточки.
  Future<void> _insertMedia(_PreparedImage image, String cardId) {
    return database
        .into(database.media)
        .insert(
          MediaCompanion(
            id: Value<String>(image.id),
            cardId: Value<String>(cardId),
            path: Value<String>(image.path),
            mimeType: Value<String>(image.mimeType),
            size: Value<int>(image.size),
          ),
        );
  }

  /// Удаляет записанные файлы после отката транзакции.
  Future<void> _deleteFiles(Iterable<String> paths) async {
    final MediaStore? store = mediaStore;
    if (store == null) return;
    for (final String path in paths) {
      try {
        await store.deleteMedia(path);
      } on Object {
        // Файл-сирота будет удалён консервативным GC при следующем старте.
      }
    }
  }

  /// Удаляет staging-файлы, перенесённые в `media/` после успешного импорта.
  ///
  /// Сбой удаления не откатывает импорт: файл-сирота в `image-staging/` не
  /// является медиа карточки и не влияет на показ.
  Future<void> _deleteStaging(Iterable<String> paths) async {
    final MediaStore? store = mediaStore;
    if (store == null) return;
    for (final String path in paths) {
      try {
        await store.deleteMedia(path);
      } on Object {
        // Staging-сирота не критична: импорт уже зафиксирован.
      }
    }
  }

  /// Вставляет одну логическую карточку (для reversed — две строки).
  ///
  /// Возвращает id карточки-владельца media (для reversed — первую строку).
  Future<String> _insertCard({
    required GeneratedCard card,
    required String deckId,
    required int epochNow,
    required List<String> questionMediaIds,
    required List<String> answerMediaIds,
  }) async {
    final String tagsJson = jsonEncode(card.tags);
    if (card.cardType == CardType.basicReversed) {
      final String firstId = _uuid.v4();
      final String secondId = _uuid.v4();
      await database
          .into(database.cards)
          .insert(
            _companion(
              id: firstId,
              deckId: deckId,
              front: card.front,
              back: card.back,
              card: card,
              tagsJson: tagsJson,
              questionMediaIds: questionMediaIds,
              answerMediaIds: answerMediaIds,
              siblingId: secondId,
              epochNow: epochNow,
            ),
          );
      // Обратная карточка пары: её вопрос — исходный ответ (ADR-042).
      await database
          .into(database.cards)
          .insert(
            _companion(
              id: secondId,
              deckId: deckId,
              front: card.back,
              back: card.front,
              card: card,
              tagsJson: tagsJson,
              questionMediaIds: answerMediaIds,
              answerMediaIds: questionMediaIds,
              siblingId: firstId,
              epochNow: epochNow,
            ),
          );
      return firstId;
    }
    final String cardId = _uuid.v4();
    await database
        .into(database.cards)
        .insert(
          _companion(
            id: cardId,
            deckId: deckId,
            front: card.front,
            back: card.back,
            card: card,
            tagsJson: tagsJson,
            questionMediaIds: questionMediaIds,
            answerMediaIds: answerMediaIds,
            siblingId: null,
            epochNow: epochNow,
          ),
        );
    return cardId;
  }

  /// Строка `cards` для новой сгенерированной карточки (SPEC A5).
  ///
  /// Итерация 7.11: `due` и `fsrs_json` заполняются начальным состоянием
  /// планировщика (`state = new`, шаг 0) сразу при импорте. Иначе новая
  /// карточка попадала в БД с `due = NULL`, и любой запрос «due <= now»
  /// (включая счётчики и будущие выборки) её не видел.
  CardsCompanion _companion({
    required String id,
    required String deckId,
    required String front,
    required String back,
    required GeneratedCard card,
    required String tagsJson,
    required List<String> questionMediaIds,
    required List<String> answerMediaIds,
    required String? siblingId,
    required int epochNow,
  }) {
    final scheduling = CardSchedulingMapper.initialScheduling(
      cardId: id,
      now: fromEpochMs(epochNow),
    );
    return CardsCompanion.insert(
      id: id,
      deckId: deckId,
      front: front,
      back: back,
      hint: Value<String?>(card.hint),
      cardType: card.cardType.wireName,
      tagsJson: Value<String>(tagsJson),
      mediaJson: Value<String>(
        CardMediaSides(
          question: questionMediaIds,
          answer: answerMediaIds,
        ).encode(),
      ),
      occlusionJson: Value<String?>(card.occlusionJson),
      sourceExcerpt: Value<String?>(card.sourceExcerpt),
      state: CardState.newCard.wireName,
      fsrsJson: Value<String?>(jsonEncode(scheduling.toJson())),
      due: Value<int?>(toEpochMs(scheduling.due)),
      siblingId: Value<String?>(siblingId),
      contentHash: Value<String>(contentHashOf(front: front, back: back)),
      createdAt: epochNow,
      updatedAt: epochNow,
    );
  }

  /// Проверяет дубликат и добавляет хеши карточки в [existing].
  ///
  /// Для `basic_reversed` учитываются обе стороны: парная карточка могла быть
  /// импортирована ранее отдельно.
  bool _isDuplicate(GeneratedCard card, Set<String> existing) {
    final String hash = contentHashOf(front: card.front, back: card.back);
    if (card.cardType == CardType.basicReversed) {
      final String reversed = contentHashOf(front: card.back, back: card.front);
      if (existing.contains(hash) || existing.contains(reversed)) return true;
      existing
        ..add(hash)
        ..add(reversed);
      return false;
    }
    if (existing.contains(hash)) return true;
    existing.add(hash);
    return false;
  }

  /// Хеши строк карточек; `content_hash = null` пересчитывается (M9).
  Set<String> _hashesOf(List<CardRow> rows) {
    final Set<String> hashes = <String>{};
    for (final CardRow row in rows) {
      final String? stored = row.contentHash;
      hashes.add(stored ?? contentHashOf(front: row.front, back: row.back));
    }
    return hashes;
  }
}

/// Подготовленная строка `media` для иллюстрации сгенерированной карточки.
class _PreparedImage {
  const _PreparedImage({
    required this.id,
    required this.path,
    required this.mimeType,
    required this.size,
  });

  final String id;
  final String path;
  final String mimeType;
  final int size;
}
