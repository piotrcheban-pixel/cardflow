import 'package:flutter_test/flutter_test.dart';

import 'package:cardflow/domain/generation/answer_in_front.dart';
import 'package:cardflow/domain/generation/text/normalize.dart';

/// P5, п. 1: детектор «ответ уже в вопросе».
///
/// Ключевые термы `back` — слова длиной >= 4 вне стоп-листа; порог 0,6;
/// cloze не проверяется. Порог — предзарегистрированная константа, не
/// подгоняется под корпус (п. 5 задания).
void main() {
  group('answerInFrontOverlap: доля ключевых термов back во front', () {
    test('полное совпадение — 1.0', () {
      expect(
        answerInFrontOverlap(
          front: 'Импульс — это произведение массы на скорость?',
          back: 'произведение массы на скорость',
        ),
        closeTo(1.0, 1e-9),
      );
    });

    test('две трети — 2/3, выше порога', () {
      final double overlap = answerInFrontOverlap(
        front: 'Как связаны произведение и масса?',
        back: 'произведение массы на скорость',
      );
      expect(overlap, closeTo(2 / 3, 1e-9));
      expect(overlap >= kAnswerInFrontOverlapThreshold, isTrue);
    });

    test('ровно 0.6 — 3 из 5 термов, порог срабатывает', () {
      final double overlap = answerInFrontOverlap(
        front: 'полное сопротивление цепи',
        back: 'полное сопротивление цепи переменного тока',
      );
      expect(overlap, closeTo(0.6, 1e-9));
      expect(overlap >= kAnswerInFrontOverlapThreshold, isTrue);
    });

    test('одна треть — ниже порога', () {
      final double overlap = answerInFrontOverlap(
        front: 'Что называют массой?',
        back: 'произведение массы на скорость',
      );
      expect(overlap, closeTo(1 / 3, 1e-9));
      expect(overlap < kAnswerInFrontOverlapThreshold, isTrue);
    });

    test('слова короче 4 букв не считаются ключевыми термами', () {
      expect(
        answerInFrontOverlap(front: 'ток и оси', back: 'ток оси'),
        0,
        reason: '«ток», «оси» — 3 буквы, ключевых термов нет',
      );
    });

    test('стоп-слова не считаются ключевыми термами', () {
      expect(
        answerInFrontOverlap(front: 'это есть', back: 'это есть сила'),
        closeTo(0, 1e-9),
        reason: '«это», «есть» — стоп-лист; «сила» во front нет',
      );
    });

    test('пустой back — 0, без деления на ноль', () {
      expect(answerInFrontOverlap(front: 'любой вопрос', back: '   '), 0);
    });
  });

  group('detectAnswerInFront', () {
    test(
      'порог 0,6 — именованная константа с предзарегистрированным значением',
      () {
        expect(kAnswerInFrontOverlapThreshold, 0.6);
        expect(kAnswerInFrontMinTermLength, 4);
      },
    );

    test('basic с ответом во front отклоняется', () {
      expect(
        detectAnswerInFront(
          front: 'Импульс — это произведение массы на скорость?',
          back: 'произведение массы на скорость',
          cardType: 'basic',
        ),
        isTrue,
      );
    });

    test('cloze не проверяется: пропуск в вопросе — норма', () {
      expect(
        detectAnswerInFront(
          front: 'Импульс — это {{c1::произведение}} массы на скорость.',
          back: 'произведение массы на скорость',
          cardType: 'cloze',
        ),
        isFalse,
      );
    });

    test('basic с ответом вне front принимается', () {
      expect(
        detectAnswerInFront(
          front: 'Что такое импульс?',
          back: 'произведение массы на скорость',
          cardType: 'basic',
        ),
        isFalse,
      );
    });
  });

  group('normalizeTerms(minWordLength:) — общий нормализатор P3', () {
    test('minWordLength=4 отбрасывает короткие слова до стеммера', () {
      expect(
        normalizeTerms('ток оси сила скорость', minWordLength: 4),
        <String>['сил', 'скор'],
      );
    });

    test('по умолчанию поведение прежнее (слова от 2 букв)', () {
      expect(normalizeTerms('ток оси'), <String>['ток', 'оси']);
    });
  });
}
