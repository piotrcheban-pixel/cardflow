import 'package:flutter_test/flutter_test.dart';

import 'package:cardflow/domain/generation/coverage/section_assignment.dart';

/// P3: `section_id` проставляет приложение по термам, а не модель.
void main() {
  final SectionTextIndex index = SectionTextIndex(const <SectionText>[
    SectionText(
      id: 's1',
      title: 'Импульс',
      text:
          'Импульс — это произведение массы на скорость. Импульс сохраняется.',
    ),
    SectionText(
      id: 's2',
      title: 'Энергия',
      text:
          'Кинетическая энергия равна половине произведения массы на '
          'квадрат скорости.',
    ),
  ]);

  test('карточка о первом разделе получает его id', () {
    expect(
      index.assign(
        front: 'Что такое импульс тела?',
        back: 'Произведение массы на скорость.',
      ),
      's1',
    );
  });

  test('совпадение только в back тоже назначает раздел', () {
    expect(
      index.assign(
        front: 'Как называется эта величина?',
        back: 'Кинетическая энергия.',
      ),
      's2',
    );
  });

  test('нет общих термов — null', () {
    expect(index.assign(front: 'Столица Франции?', back: 'Париж.'), isNull);
  });

  test('только стоп-слова — null', () {
    expect(
      index.assign(front: 'Что это и в чем?', back: 'Это и в том.'),
      isNull,
    );
  });

  test('пустой индекс — null', () {
    expect(
      SectionTextIndex(const <SectionText>[])
          .assign(front: 'Вопрос', back: 'Ответ'),
      isNull,
    );
  });

  test('доля совпадений важнее числа совпадений', () {
    final SectionTextIndex byRatio = SectionTextIndex(const <SectionText>[
      SectionText(id: 'a', text: 'Импульс скорости'),
      SectionText(id: 'b', text: 'импульс масса энергия работа сила давление'),
    ]);
    // В карточке два терма: «импульс» и «скорость»; раздел «a» покрывает оба
    // (1.0), раздел «b» — один (0.5).
    expect(byRatio.assign(front: 'Импульс', back: 'Скорость'), 'a');
  });

  test('заголовок раздела участвует в сопоставлении', () {
    final SectionTextIndex byTitle = SectionTextIndex(const <SectionText>[
      SectionText(id: 't1', title: 'Кинематика', text: 'Материал раздела.'),
      SectionText(id: 't2', title: 'Динамика', text: 'Материал раздела.'),
    ]);
    expect(
      byTitle.assign(front: 'Что изучает кинематика?', back: 'Движение.'),
      't1',
    );
  });
}
