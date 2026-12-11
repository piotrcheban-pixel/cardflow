/// S6-P5.1b: стадия приёмки над жёсткими ограничениями на тип содержимого.
///
/// Проверяется шов между чистыми правилами (`ContentTypeGate`) и конвейером
/// приёмки: отказ приходит кодом `contentTypeForbidden`, а не «тихой» потерей
/// карточки; evidence каждого отказа уходит в аудит
/// (`ContentTypeGateAuditSink`), иначе машинный код не объясняет, **какое**
/// ограничение нарушено.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/api/generation/acceptance/content_type_gate_stage.dart';
import 'package:tezo/core/intent/content_type_gate_audit.dart';
import 'package:tezo/core/intent/user_hard_constraints.dart';
import 'package:tezo/domain/generation/acceptance/pipeline.dart';
import 'package:tezo/domain/generation/card_reason_code.dart';

void main() {
  AcceptanceCard card(
    String front, {
    String back = 'Ответ',
    String? cardType = 'basic',
    String? excerpt,
    String? cardId,
  }) => AcceptanceCard(<String, Object?>{
    'front': front,
    'back': back,
    'card_type': ?cardType,
    'source_excerpt': ?excerpt,
    'card_id': ?cardId,
  });

  test('allowed={formulas}: карточка без формулы отклонена', () async {
    final _RecordingSink audit = _RecordingSink();
    final ContentTypeGateStage stage = ContentTypeGateStage(
      constraints: const UserHardConstraints(
        allowedContentTypes: <ContentTypeConstraint>{
          ContentTypeConstraint.formulas,
        },
      ),
      runId: 'run-1',
      audit: audit,
    );
    final CardVerdict verdict = await stage.evaluate(
      card('Что такое фотосинтез?'),
    );
    expect(verdict.isRejected, isTrue);
    expect(verdict.reason, CardReasonCode.contentTypeForbidden);
    expect(stage.rejected, 1);
    expect(audit.records, hasLength(1));
    final ContentTypeGateAuditRecord record = audit.records.single;
    expect(record.runId, 'run-1');
    expect(record.violated, ContentTypeConstraint.formulas);
    expect(record.evidence.trim(), isNotEmpty);
    expect(record.detectorVersion, kContentTypeGateDetectorVersion);
  });

  test(
    'allowed={formulas}: карточка с формулой принята и не аудируется',
    () async {
      final _RecordingSink audit = _RecordingSink();
      final ContentTypeGateStage stage = ContentTypeGateStage(
        constraints: const UserHardConstraints(
          allowedContentTypes: <ContentTypeConstraint>{
            ContentTypeConstraint.formulas,
          },
        ),
        runId: 'run-2',
        audit: audit,
      );
      final CardVerdict verdict = await stage.evaluate(
        card(
          'Каким уравнением описывают второй закон Ньютона?',
          back: r'$F = ma$',
          excerpt: r'$F = ma$',
        ),
      );
      expect(verdict.isAccepted, isTrue);
      expect(stage.rejected, 0);
      expect(audit.records, isEmpty);
    },
  );

  test('forbidden={numbers} сильнее allowed={formulas}', () async {
    final ContentTypeGateStage stage = ContentTypeGateStage(
      constraints: const UserHardConstraints(
        allowedContentTypes: <ContentTypeConstraint>{
          ContentTypeConstraint.formulas,
        },
        forbiddenContentTypes: <ContentTypeConstraint>{
          ContentTypeConstraint.numbers,
        },
      ),
      runId: 'run-3',
    );
    final CardVerdict verdict = await stage.evaluate(
      card(
        'Сколько электронов переносит молекула?',
        back: r'2 электрона, $n = 2$',
      ),
    );
    expect(verdict.isRejected, isTrue);
    expect(verdict.reason, CardReasonCode.contentTypeForbidden);
  });

  test('definitionsOnly принимает определение по cardType', () async {
    final ContentTypeGateStage stage = ContentTypeGateStage(
      constraints: const UserHardConstraints(
        allowedContentTypes: <ContentTypeConstraint>{
          ContentTypeConstraint.definitionsOnly,
        },
      ),
      runId: 'run-4',
    );
    final CardVerdict definition = await stage.evaluate(
      card(
        'Опишите фотосинтез.',
        back: 'Процесс преобразования энергии света',
        cardType: 'definition',
      ),
    );
    expect(definition.isAccepted, isTrue);
    final CardVerdict plain = await stage.evaluate(
      card('Опишите фотосинтез.', back: 'Процесс преобразования энергии света'),
    );
    expect(plain.isRejected, isTrue);
  });

  test('card_id из payload доезжает до записи аудита', () async {
    final _RecordingSink audit = _RecordingSink();
    final ContentTypeGateStage stage = ContentTypeGateStage(
      constraints: const UserHardConstraints(
        allowedContentTypes: <ContentTypeConstraint>{
          ContentTypeConstraint.formulas,
        },
      ),
      runId: 'run-5',
      audit: audit,
    );
    await stage.evaluate(card('Вопрос без формулы', cardId: 'card-42'));
    expect(audit.records.single.cardId, 'card-42');
    expect(audit.records.single.toJson(), containsPair('violated', 'formulas'));
  });

  test('пустые ограничения не отклоняют ни одной карточки', () async {
    final _RecordingSink audit = _RecordingSink();
    final ContentTypeGateStage stage = ContentTypeGateStage(
      constraints: UserHardConstraints.none,
      runId: 'run-6',
      audit: audit,
    );
    final CardVerdict verdict = await stage.evaluate(
      card('Лекция 12.05.2020.', back: 'Дата'),
    );
    expect(verdict.isAccepted, isTrue);
    expect(audit.records, isEmpty);
  });
}

/// Запоминающий sink: записи доступны тесту без файлового I/O.
final class _RecordingSink implements ContentTypeGateAuditSink {
  final List<ContentTypeGateAuditRecord> records =
      <ContentTypeGateAuditRecord>[];

  @override
  void record(ContentTypeGateAuditRecord record) => records.add(record);
}
