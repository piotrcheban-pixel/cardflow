import 'package:flutter_test/flutter_test.dart';

import 'package:cardflow/domain/generation/card_trivia.dart';

/// Итерация «Качество карточек и изображения»: служебные вопросы о документе
/// (номер работы в журнале, страница, название, объём, оформление) не должны
/// попадать в колоду, а вопросы о предмете — должны оставаться.
void main() {
  group('detectCardTrivia: отбрасывает служебные вопросы', () {
    const Map<String, CardTriviaReason> blocked = <String, CardTriviaReason>{
      'Под каким номером в журнале работа?': CardTriviaReason.documentNumber,
      'Под каким номером зарегистрирована лабораторная работа в журнале?':
          CardTriviaReason.documentNumber,
      'На какой странице находится лабораторная работа №5?':
          CardTriviaReason.documentNumber,
      'Какой номер у этой лабораторной работы?':
          CardTriviaReason.documentNumber,
      'В каком разделе находится описание двигателя?':
          CardTriviaReason.documentNumber,
      'Сколько лабораторных работ в методичке?':
          CardTriviaReason.documentVolume,
      'Сколько пунктов содержит методичка?': CardTriviaReason.documentVolume,
      'Сколько страниц в журнале?': CardTriviaReason.documentVolume,
      'Как называется данный документ?': CardTriviaReason.documentIdentity,
      'Как называется эта лабораторная работа?':
          CardTriviaReason.documentIdentity,
      'Кто автор методички?': CardTriviaReason.documentIdentity,
      'Какой вуз издал пособие?': CardTriviaReason.documentIdentity,
      'В каком порядке расположены разделы методички?':
          CardTriviaReason.documentOrder,
      'Как оформляется титульный лист отчёта?':
          CardTriviaReason.reportFormatting,
      'Какие поля должны быть у отчёта?': CardTriviaReason.reportFormatting,
      'Что говорится в данной лабораторной работе?':
          CardTriviaReason.metaQuestion,
      'О чём эта работа?': CardTriviaReason.metaQuestion,
    };
    for (final MapEntry<String, CardTriviaReason> entry in blocked.entries) {
      test('«${entry.key}»', () {
        final CardTriviaVerdict verdict = detectCardTrivia(
          front: entry.key,
          back: '5',
        );
        expect(verdict.isTrivia, isTrue, reason: entry.key);
        expect(verdict.reason, entry.value, reason: entry.key);
      });
    }

    test('вопрос, повторяющий заголовок раздела, — не карточка', () {
      final CardTriviaVerdict verdict = detectCardTrivia(
        front: 'ЛАБОРАТОРНАЯ РАБОТА №5 · Вопросы к работе',
        sectionTitle: 'ЛАБОРАТОРНАЯ РАБОТА №5 · Вопросы к работе',
      );
      expect(verdict.isTrivia, isTrue);
    });
  });

  group('detectCardTrivia: оставляет вопросы о предмете', () {
    const List<String> allowed = <String>[
      'Почему в начальный момент пуска скольжение ротора равно единице?',
      'Как называется прибор для измерения силы тока в цепи?',
      'Сколько опытов проводится при снятии характеристики холостого хода?',
      'По какой формуле вычисляют мощность на валу двигателя?',
      'Для чего нужен блокировочный контакт K в цепи управления?',
      'Чем обеспечивается защита двигателя от самозапуска после перерыва питания?',
      'Каково назначение теплового реле в цепи двигателя?',
      'Какая опасность возникает при коротком замыкании одной из фаз?',
      'Как читать график механической характеристики двигателя?',
      'Что произойдёт при увеличении тормозного момента на валу?',
      'Чему равна синхронная частота вращения при 50 Гц и двух парах полюсов?',
    ];
    for (final String front in allowed) {
      test(front, () {
        final CardTriviaVerdict verdict = detectCardTrivia(
          front: front,
          back: 'Ответ по существу предмета.',
        );
        expect(
          verdict.isTrivia,
          isFalse,
          reason: 'ложное срабатывание: $front (${verdict.reason.name})',
        );
      });
    }
  });

  test('пустой вопрос не считается служебным (другие проверки)', () {
    expect(detectCardTrivia(front: '').isTrivia, isFalse);
  });
}
