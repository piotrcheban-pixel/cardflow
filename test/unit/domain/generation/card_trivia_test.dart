import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/domain/generation/card_trivia.dart';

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

  group('параметры варианта задания (итерация «Скептический прогон») ', () {
    test('числа конкретного варианта — не знание', () {
      final List<(String, String, CardTriviaReason)>
      blocked = <(String, String, CardTriviaReason)>[
        (
          'Чему равны размеры сторон \$l_1\$ и \$l_2\$ в заданном варианте?',
          r'$l_1 = 1$, $l_2 = 1$',
          CardTriviaReason.variantData,
        ),
        (
          'С какими значениями \$n_1\$ и \$n_2\$ решают задачу на ЭВМ?',
          r'$n_1 = 8$, $n_2 = 6$',
          CardTriviaReason.variantData,
        ),
        (
          'Сколько итераций достаточно выполнить при ручном счёте '
              'по заданию?',
          'три итерации (1, 2, 3)',
          CardTriviaReason.variantData,
        ),
        (
          'Какой номер варианта у работы?',
          '12',
          // Ловится правилом «вопрос о номере» — вердикт тот же.
          CardTriviaReason.documentNumber,
        ),
        (
          'Чему равны шаги сетки по варианту?',
          r'$h_1=0{,}25$, $h_2=0{,}5$',
          CardTriviaReason.variantData,
        ),
      ];
      for (final (String front, String back, CardTriviaReason reason)
          in blocked) {
        final CardTriviaVerdict verdict = detectCardTrivia(
          front: front,
          back: back,
        );
        expect(verdict.isTrivia, isTrue, reason: front);
        expect(verdict.reason, reason, reason: front);
      }
    });

    test('вопрос про метод/формулу по заданию остаётся', () {
      // Содержательные слова в ответе — это знание, а не параметр варианта.
      final List<(String, String)> allowed = <(String, String)>[
        (
          'Каким численным методом решают краевую задачу по заданию работы?',
          'Методом конечных разностей.',
        ),
        (
          'По какой формуле вычисляют приближение при решении по варианту?',
          r'$u_{i,j}^{(k)} = \frac{16(...) + 4(...) + f_{i,j}}{40}$',
        ),
      ];
      for (final (String front, String back) in allowed) {
        final CardTriviaVerdict verdict = detectCardTrivia(
          front: front,
          back: back,
        );
        expect(verdict.isTrivia, isFalse, reason: front);
      }
    });
  });

  // P1 (ADR-089): материл владельца — лабораторный журнал с требованиями к
  // отчёту, подписями преподавателя и зачётом. Модель охотно спрашивает про
  // процедуру вместо предмета; такие вопросы не должны попадать в колоду.
  group('служебные категории P1: защита, преподаватель, баллы, срок', () {
    const Map<String, CardTriviaReason> blocked = <String, CardTriviaReason>{
      'Как защищать отчёт по лабораторной работе?': CardTriviaReason.defense,
      'Что спросят на защите лабораторной работы?': CardTriviaReason.defense,
      'Какие вопросы зададут на защите работы?': CardTriviaReason.defense,
      'Кто ведёт лабораторные работы по электротехнике?':
          CardTriviaReason.teacher,
      'Кто преподаватель по дисциплине?': CardTriviaReason.teacher,
      'Как зовут преподавателя?': CardTriviaReason.teacher,
      'Кто принимает зачёт по лабораторным работам?': CardTriviaReason.teacher,
      'Сколько баллов дают за лабораторную работу?': CardTriviaReason.grading,
      'Какая оценка за отчёт?': CardTriviaReason.grading,
      'Как зачитывается лабораторная работа?': CardTriviaReason.grading,
      'Когда сдавать отчёт по работе?': CardTriviaReason.deadline,
      'До какого числа нужно сдать работу?': CardTriviaReason.deadline,
      'Титульный лист отчёта — что на нём указывают?':
          CardTriviaReason.reportFormatting,
      'Кто подписывает отчёт?': CardTriviaReason.reportFormatting,
      'Что должно быть в отчёте?': CardTriviaReason.reportFormatting,
    };
    for (final MapEntry<String, CardTriviaReason> entry in blocked.entries) {
      test('«${entry.key}»', () {
        final CardTriviaVerdict verdict = detectCardTrivia(
          front: entry.key,
          back: 'По требованиям методички.',
        );
        expect(verdict.isTrivia, isTrue, reason: entry.key);
        expect(verdict.reason, entry.value, reason: entry.key);
      });
    }

    // Контроль ложных срабатываний: слова «защита», «кто», «когда», «сколько»
    // в предметном вопросе не делают карточку служебной.
    const List<String> allowed = <String>[
      'Как защитить двигатель от перегрузки?',
      'Чем обеспечивается защита двигателя от самозапуска?',
      'Когда срабатывает тепловое реле в цепи двигателя?',
      'Сколько опытов включает исследование трёхфазной цепи?',
      'Кто потребляет реактивную мощность в цепи с двигателем?',
      'Какие элементы включает трёхфазная цепь при соединении звездой?',
      'Что происходит с ротором при увеличении нагрузки на валу?',
    ];
    for (final String front in allowed) {
      test('контроль: $front', () {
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
}
