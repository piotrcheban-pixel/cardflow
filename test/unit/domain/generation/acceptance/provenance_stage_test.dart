import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/domain/generation/acceptance/pipeline.dart';
import 'package:tezo/domain/generation/acceptance/provenance_stage.dart';
import 'package:tezo/domain/generation/card_reason_code.dart';

/// P5, п. 4: происхождение карточки определяет приложение.
///
/// Пять подпунктов задания:
/// а) sourceUnitId назначает приложение, поле модели не читается;
/// б) цитата нормализуется и проверяется в своём unit (подстрока / термы);
/// в) не найдена нигде → excerptNotInUnit;
/// г) найдена в другом unit → excerptFromOtherUnit + crossUnitLeak;
/// д) crossUnitLeak в GenerationRunResult и отчёте прогона (см. отдельный тест).
void main() {
  const String unitA =
      'Импульс — это произведение массы тела на его скорость. '
      'Единица измерения импульса — килограмм-метр в секунду. '
      'Закон сохранения импульса выполняется в замкнутой системе тел.';
  const String unitB =
      'Сила — это мера взаимодействия тел. '
      'Второй закон Ньютона связывает силу, массу и ускорение. '
      'Ускорение обратно пропорционально массе тела.';

  SourceProvenanceStage stage() => SourceProvenanceStage(
    unitTexts: const <String, String>{'A': unitA, 'B': unitB},
  );

  AcceptanceCard card(
    String? excerpt, {
    String? sourceUnitId = 'A',
    Map<String, Object?> extra = const <String, Object?>{},
  }) {
    return AcceptanceCard(<String, Object?>{
      'front': 'Вопрос',
      'back': 'Ответ',
      'card_type': 'basic',
      'source_excerpt': excerpt,
      ...extra,
    }, sourceUnitId: sourceUnitId);
  }

  group('а) sourceUnitId назначает приложение, поле модели не читается', () {
    test(
      'карточка с source_unit_id модели и цитатой своего unit принята',
      () async {
        final CardVerdict verdict = await stage().evaluate(
          card(
            'Импульс — это произведение массы тела на его скорость.',
            sourceUnitId: 'A',
            extra: <String, Object?>{'source_unit_id': 'B'},
          ),
        );
        expect(verdict.isAccepted, isTrue);
      },
    );

    test('withSourceUnit перекрывает значение адаптера', () {
      final AcceptanceCard base = card('цитата', sourceUnitId: 'B');
      expect(base.withSourceUnit('A').sourceUnitId, 'A');
      expect(base.sourceUnitId, 'B');
    });
  });

  group('б) цитата проверяется в тексте своего unit', () {
    test('длинная цитата (>=40) — подстрокой после нормализации', () async {
      final CardVerdict verdict = await stage().evaluate(
        card(
          '  Импульс — это произведение массы тела\n'
          'на его скорость.  ',
        ),
      );
      expect(verdict.isAccepted, isTrue);
    });

    test('короткая цитата (<40) — каждый терм обязан быть в unit', () async {
      final CardVerdict verdict = await stage().evaluate(
        card('произведение массы скорость'),
      );
      expect(verdict.isAccepted, isTrue);
    });
  });

  group('в) не найдена нигде — excerptNotInUnit', () {
    test('цитата чужой темы отклонена и посчитана', () async {
      final SourceProvenanceStage provenance = stage();
      final CardVerdict verdict = await provenance.evaluate(
        card('квантовая запутанность описывает корреляцию состояний'),
      );
      expect(verdict.isRejected, isTrue);
      expect(verdict.reason, CardReasonCode.excerptNotInUnit);
      expect(provenance.excerptNotInUnitDropped, 1);
      expect(provenance.crossUnitLeak, 0);
    });

    test('нет source_excerpt — excerptNotInUnit', () async {
      final CardVerdict verdict = await stage().evaluate(card(null));
      expect(verdict.reason, CardReasonCode.excerptNotInUnit);
    });

    test('нет назначенного приложением unit — excerptNotInUnit', () async {
      final CardVerdict verdict = await stage().evaluate(
        card(
          'Импульс — это произведение массы тела на его скорость.',
          sourceUnitId: null,
        ),
      );
      expect(verdict.reason, CardReasonCode.excerptNotInUnit);
    });
  });

  group('г) найдена в другом unit — excerptFromOtherUnit + crossUnitLeak', () {
    test('длинная цитата из B при unit A', () async {
      final SourceProvenanceStage provenance = stage();
      final CardVerdict verdict = await provenance.evaluate(
        card('Второй закон Ньютона связывает силу, массу и ускорение.'),
      );
      expect(verdict.reason, CardReasonCode.excerptFromOtherUnit);
      expect(provenance.crossUnitLeak, 1);
      expect(provenance.excerptNotInUnitDropped, 0);
    });

    test('короткая цитата из B при unit A', () async {
      final SourceProvenanceStage provenance = stage();
      final CardVerdict verdict = await provenance.evaluate(
        card('сила взаимодействия'),
      );
      expect(verdict.reason, CardReasonCode.excerptFromOtherUnit);
      expect(provenance.crossUnitLeak, 1);
    });

    test('цитата своего unit не инкрементит crossUnitLeak', () async {
      final SourceProvenanceStage provenance = stage();
      final CardVerdict verdict = await provenance.evaluate(
        card('произведение массы скорость'),
      );
      expect(verdict.isAccepted, isTrue);
      expect(provenance.crossUnitLeak, 0);
    });
  });

  test('стадия подключается в CardAcceptancePipeline', () async {
    final CardAcceptancePipeline pipeline = CardAcceptancePipeline(
      <CardAcceptanceStage>[stage()],
    );
    final CardVerdict verdict = await pipeline.evaluate(
      card('Второй закон Ньютона связывает силу, массу и ускорение.'),
    );
    expect(verdict.reason, CardReasonCode.excerptFromOtherUnit);
  });

  group('д) excerptMatchesUnit — публичный предикат маршрутизации S2-R2', () {
    test('длинная цитата: подстрока после нормализации', () {
      expect(
        excerptMatchesUnit(
          '  Импульс — это произведение массы тела\nна его скорость.  ',
          unitA,
        ),
        isTrue,
      );
    });

    test('длинная цитата отсутствует — false', () {
      expect(
        excerptMatchesUnit(
          'квантовая запутанность описывает корреляцию состояний частиц',
          unitA,
        ),
        isFalse,
      );
    });

    test('короткая цитата: все термы обязаны быть в тексте', () {
      expect(excerptMatchesUnit('произведение массы скорость', unitA), isTrue);
      expect(
        excerptMatchesUnit('произведение импульса энтропия', unitA),
        isFalse,
      );
    });

    test('пустая/пробельная цитата — false', () {
      expect(excerptMatchesUnit('', unitA), isFalse);
      expect(excerptMatchesUnit('   \n ', unitA), isFalse);
    });

    test('эквивалентность поведению стадии на таблице «цитата/юнит»', () async {
      final List<({String excerpt, bool inA})> table =
          <({String excerpt, bool inA})>[
            (
              excerpt: 'Импульс — это произведение массы тела на его скорость.',
              inA: true,
            ),
            (
              excerpt:
                  'Второй закон Ньютона связывает силу, массу и ускорение.',
              inA: false,
            ),
            (excerpt: 'произведение массы скорость', inA: true),
            (excerpt: 'сила взаимодействия', inA: false),
            (
              excerpt: 'квантовая запутанность описывает корреляцию состояний',
              inA: false,
            ),
          ];
      for (final ({String excerpt, bool inA}) row in table) {
        final SourceProvenanceStage provenance = stage();
        final CardVerdict verdict = await provenance.evaluate(
          card(row.excerpt, sourceUnitId: 'A'),
        );
        expect(
          verdict.isAccepted,
          excerptMatchesUnit(row.excerpt, unitA),
          reason: 'стадия и предикат обязаны совпадать: ${row.excerpt}',
        );
        expect(
          verdict.isAccepted,
          row.inA,
          reason: 'ожидаемая таблица: ${row.excerpt}',
        );
      }
    });

    test(
      'карточки уже разложены маршрутизацией → crossUnitLeak == 0',
      () async {
        // Маршрутизатор назначает карточку юниту B (цитата из B); стадия
        // принимает её без счётчика утечки.
        final SourceProvenanceStage provenance = stage();
        final CardVerdict verdict = await provenance.evaluate(
          card(
            'Второй закон Ньютона связывает силу, массу и ускорение.',
            sourceUnitId: 'B',
          ),
        );
        expect(verdict.isAccepted, isTrue);
        expect(provenance.crossUnitLeak, 0);
        expect(provenance.excerptNotInUnitDropped, 0);
      },
    );
  });
}
