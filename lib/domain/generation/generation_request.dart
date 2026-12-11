/// Запрос на генерацию карточек (SPEC A8.5 шаги 4–7).
///
/// Один вызов модели на один фрагмент; аккаунт провайдера несёт протокол,
/// адрес, модель и id для ключа (ADR-020). Вложения (картинки/PDF-сканы)
/// передаются как inline-части только при поддержке Vision (итерация 7.8).
library;

import 'package:tezo/domain/generation/document_image.dart';
import 'package:tezo/domain/generation/generation_attachment.dart';
import 'package:tezo/domain/generation/provider_account.dart';
import 'package:tezo/domain/generation/reasoning_mode.dart';

/// Квота карточек одного юнита в **общем** запросе (упаковка юнитов, S2-R2).
///
/// Отправляется только как блок `<units>` в изменяемом хвосте `<task>`
/// (схема ответа A8.4 не меняется): модель возвращает карточки всех юнитов
/// одним каноническим `cards`, а раскладывает их по юнитам приложение.
class GenerationUnitQuota {
  /// Создаёт квоту.
  const GenerationUnitQuota({required this.unitId, required this.cards})
    : assert(unitId != '', 'У квоты обязан быть id юнита'),
      assert(cards >= 1, 'Квота юнита не меньше одной карточки');

  /// Id юнита — тот же, что в заголовке `## [id]` материалов.
  final String unitId;

  /// Сколько карточек запрошено у модели для этого юнита.
  final int cards;

  @override
  String toString() => 'GenerationUnitQuota($unitId, $cards)';
}

/// Параметры одного вызова модели (чанкинг — в пайплайне).
class GenerationRequest {
  /// Создаёт запрос.
  const GenerationRequest({
    required this.account,
    required this.materialsText,
    required this.limit,
    this.wishes,
    this.images = const <GenerationAttachment>[],
    this.documentImages = const <DocumentImage>[],
    this.documentImageParts,
    this.continuation,
    this.maxOutputTokens,
    this.focusSectionIds = const <String>[],
    this.partIndexHint,
    this.partCountHint,
    this.contextOnly,
    this.alreadyCreated,
    this.coverage,
    this.outline,
    this.unitQuotas = const <GenerationUnitQuota>[],
    this.reasoningOverride,
    this.rulesBlock,
    this.skeletonBlock,
  });

  /// Провайдер: протокол, адрес, модель и id ключа.
  final ProviderAccount account;

  /// Текст фрагмента материалов (из парсеров A8.3). Пустой допустим, если
  /// есть [images]: тогда материалы — приложенные изображения/скан.
  final String materialsText;

  /// Максимальное число карточек в ответе (`<limit>`, A8.1).
  final int limit;

  /// Необязательные пожелания пользователя по содержанию (A6.8).
  final String? wishes;

  /// Вложения фрагмента: изображения или PDF-скан.
  final List<GenerationAttachment> images;

  /// Каталог изображений из документов с id (`img1…`) для `<images>` (fix-gen).
  final List<DocumentImage> documentImages;

  /// Изображения, которые план отправил image-частями (TASK 03).
  ///
  /// Контракт: это **префикс** [documentImages] в том же порядке. Планировщик
  /// строит `documentImages` как `imageParts + catalogOnly`, поэтому первые
  /// `documentImageParts.length` записей — части. `null` — легаси-режим: сервис
  /// сам выбирает части из каталога (`selectVisionDocumentImages`), как до
  /// TASK 03. Пустой список — «частей нет, только каталог».
  final List<DocumentImage>? documentImageParts;

  /// Компактное состояние уже созданных карточек (prompt-only, TASK 03).
  ///
  /// Сервис добавляет его в `<wishes>` после исходных пожеланий пользователя;
  /// исходный текст не переписывается. `null` — передавать нечего.
  final String? continuation;

  /// Короткие id разделов, по которым делать карточки (`<focus>`, v8).
  final List<String> focusSectionIds;

  /// Номер части входа (`<part>k из n</part>`); `null` — одна часть.
  final int? partIndexHint;

  /// Всего частей входа; `null` — одна часть.
  final int? partCountHint;

  /// Перекрытие с предыдущей частью (`<context_only>`, без карточек).
  final String? contextOnly;

  /// Компактный дайджест уже принятых карточек (`<already_created>`).
  final String? alreadyCreated;

  /// Компактный блок `<coverage>` (P3): непокрытые/частичные элементы.
  ///
  /// Собирается доменом (`buildPromptContextBlocks`) из принятых карточек
  /// текущей партии; `null` — блок не отправляется.
  final String? coverage;

  /// Компактное оглавление части (`<outline>`, только при дроблении).
  final String? outline;

  /// Квоты по юнитам общего запроса (`<units>` в хвосте `<task>`).
  ///
  /// Пустой список (прод-дефолт вне упаковки) — блок не выводится, байты
  /// промпта не меняются. Блок отправляется только при ≥ 2 юнитах.
  final List<GenerationUnitQuota> unitQuotas;

  /// Явный режим рассуждения для этого запроса (S3-A2); `null` — действующий
  /// режим аккаунта ([ProviderAccount.effectiveReasoning]).
  ///
  /// Гибрид S3-A2: первый запрос юнита — `lowEffort`, все последующие части и
  /// доборы — `disabled`. Поле не меняет ни схему, ни промпт.
  final ReasoningMode? reasoningOverride;

  /// Блок жёстких правил UICE (`<rules>`), собранный
  /// `PromptRulePrecedenceBuilder`; `null` — запрос без явных ограничений.
  ///
  /// Вставляется после `<wishes>` и до `<task>`: стабильный префикс
  /// `<materials>` не меняется, кэш промпта не ломается.
  final String? rulesBlock;

  /// Скелет концептов юнита (`<skeleton>`, W4): строки
  /// `- <id> | <kind> | <text>` либо готовый блок; `null` — подсказки нет.
  ///
  /// Живёт в стабильном префиксе (после `<rules>`, до `<task>`): скелет юнита
  /// одинаков во всех частях квоты и волнах, префиксный кэш не ломается.
  final String? skeletonBlock;

  /// Максимум токенов ответа для этого запроса (из плана, D.2).
  ///
  /// `null` — взять лимит аккаунта/сервиса. Планировщик ограничивает резерв
  /// ожидаемым выводом фрагмента, поэтому `max_tokens` соответствует плану и
  /// не резервирует всё окно маленьких моделей.
  final int? maxOutputTokens;
}
