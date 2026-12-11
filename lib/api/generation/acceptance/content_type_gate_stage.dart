/// Стадия приёмки P5: жёсткие ограничения пользователя на тип содержимого.
///
/// UICE (`intent_router.dart`) разбирает фразу «только формулы и определения»
/// в `UserHardConstraints.allowedContentTypes`/`forbiddenContentTypes`, но
/// модель эти ограничения не гарантирует: блок `<wishes>` — просьба, а не
/// контракт. Фильтр по готовой карточке — единственная детерминированная
/// проверка, поэтому она стоит стадией конвейера приёмки.
///
/// Место выбрано до критика: per-card стадии выполняются раньше всех
/// батч-стадий (`lib/domain/generation/acceptance/pipeline.dart:199-221`),
/// значит отклонённая карточка не тратит токены семантического ревью и не
/// занимает слот — недостачу закрывает добор (`GenerationRoundLoop`).
///
/// Правила — в чистом [ContentTypeGate]; стадия только проецирует вердикт в
/// [CardVerdict] и пишет запись аудита при каждом отказе
/// ([ContentTypeGateAuditSink]).
library;

import 'package:tezo/core/intent/content_type_gate.dart';
import 'package:tezo/core/intent/content_type_gate_audit.dart';
import 'package:tezo/core/intent/user_hard_constraints.dart';
import 'package:tezo/domain/generation/acceptance/pipeline.dart';
import 'package:tezo/domain/generation/card_reason_code.dart';

/// Детерминированная проверка карточки по ограничениям типа содержимого.
final class ContentTypeGateStage implements CardAcceptanceStage {
  /// Создаёт стадию.
  ///
  /// [constraints] — разобранные жёсткие ограничения прогона (пустые сюда не
  /// передаются: стадия создаётся только при `hasContentFilter`); [runId] —
  /// прогон для аудита; [audit] — приёмник записей, production-дефолт — тихий.
  ContentTypeGateStage({
    required this.constraints,
    required this.runId,
    this.gate = const ContentTypeGate(),
    this.audit = const NullContentTypeGateAuditSink(),
  });

  /// Ограничения пользователя, по которым судится каждая карточка.
  final UserHardConstraints constraints;

  /// Идентификатор прогона для записей аудита.
  final String runId;

  /// Чистый фильтр (детерминированные детекторы).
  final ContentTypeGate gate;

  /// Приёмник записей аудита.
  final ContentTypeGateAuditSink audit;

  var _rejected = 0;

  /// Сколько карточек отклонено этой стадией за жизнь стадии.
  int get rejected => _rejected;

  @override
  Future<CardVerdict> evaluate(AcceptanceCard card) async {
    final FilterResult result = gate.filter(<CardCandidate>[
      _candidateOf(card),
    ], constraints);
    if (result.rejected.isEmpty) return const CardVerdict.accepted();
    final GateViolation violation = result.rejected.first;
    _rejected++;
    audit.record(
      ContentTypeGateAuditRecord(
        runId: runId,
        cardId: _cardIdOf(card),
        violated: violation.violated,
        evidence: violation.evidence,
      ),
    );
    return const CardVerdict.rejected(CardReasonCode.contentTypeForbidden);
  }

  /// Карточка приёмки (payload A8.4) → кандидат гейта.
  static CardCandidate _candidateOf(AcceptanceCard card) {
    final Object? excerpt = card.payload['source_excerpt'];
    return CardCandidate(
      front: card.front,
      back: card.back,
      cardType: card.cardType,
      sourceExcerpt: excerpt is String ? excerpt : null,
    );
  }

  /// Id карточки, если модель/вызывающий слой его прислал (A8.4 его не имеет:
  /// id назначает приложение при принятии, у отклонённой карточки его нет).
  static String? _cardIdOf(AcceptanceCard card) {
    final Object? value = card.payload['card_id'];
    if (value is! String) return null;
    final String trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }
}
