import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/api/generation/generation_prompt.dart';
import 'package:tezo/domain/generation/generation_request.dart';

/// S2-R2 §6.2: блок `<units>` с квотами юнитов общего запроса.
///
/// Блок живёт **только** в изменяемом хвосте `<task>` сразу после `<cards>`:
/// системный промпт не меняется, префикс кэширования не ломается. Пустой
/// список и один юнит дают **байт-в-байт** прежний промпт (S1-контроль).
void main() {
  String render({
    List<GenerationUnitQuota> unitQuotas = const <GenerationUnitQuota>[],
  }) {
    return buildGenerationUserContent(
      materialsText: 'Файл: a.txt\n## [unit:1] Тема\nТекст раздела.',
      wishes: 'Пожелание',
      limit: 3,
      outline: '- Работа · Тема',
      coverage: 'не покрыто: definition (якорь: x)',
      unitQuotas: unitQuotas,
    );
  }

  // Эталон текущей реализации (до блока `<units>`): любое изменение здесь —
  // регрессия байтов промпта, а не «косметика».
  const String baseline =
      '<materials>\n'
      'Файл: a.txt\n'
      '## [unit:1] Тема\n'
      'Текст раздела.\n'
      '</materials>\n'
      '<images></images>\n'
      '<outline>\n'
      '- Работа · Тема\n'
      '</outline>\n'
      '<wishes>\n'
      'Пожелание\n'
      '</wishes>\n'
      '<task>\n'
      '<cards>3</cards>\n'
      '<coverage>\n'
      'не покрыто: definition (якорь: x)\n'
      '</coverage>\n'
      '</task>';

  test('пустой список квот → промпт байт-в-байт прежний, <units> нет', () {
    final String content = render();
    expect(content, baseline);
    expect(content, isNot(contains('<units>')));
  });

  test('один юнит в паке → <units> нет, промпт байт-в-байт', () {
    final String content = render(
      unitQuotas: const <GenerationUnitQuota>[
        GenerationUnitQuota(unitId: 'unit:1', cards: 3),
      ],
    );
    expect(content, baseline);
    expect(content, isNot(contains('<units>')));
  });

  test('2+ юнита → блок после <cards>, id и квоты в порядке пака', () {
    final String content = render(
      unitQuotas: const <GenerationUnitQuota>[
        GenerationUnitQuota(unitId: 'unit:1', cards: 2),
        GenerationUnitQuota(unitId: 'unit:2', cards: 1),
      ],
    );
    const String expectedBlock =
        '<units>\n'
        'Карточки делай блоком на каждый юнит ниже: сначала все карточки '
        'первого, затем второго и так далее. Блоки не смешивай, порядок '
        'блоков — как в материалах. Число карточек в блоке — не больше '
        'указанного. Цитата source_excerpt каждой карточки — дословно из '
        'текста своего блока.\n'
        '- unit:1 — 2\n'
        '- unit:2 — 1\n'
        '</units>';
    expect(content, contains(expectedBlock));
    final int cardsAt = content.indexOf('<cards>3</cards>');
    final int unitsAt = content.indexOf('<units>');
    final int coverageAt = content.indexOf('<coverage>');
    expect(cardsAt, greaterThanOrEqualTo(0));
    expect(unitsAt, greaterThan(cardsAt), reason: 'блок сразу после <cards>');
    expect(coverageAt, greaterThan(unitsAt), reason: '<units> до <coverage>');
  });

  test('блок не попадает в <materials>/<wishes> (префикс кэша не тронут)', () {
    final List<GenerationUnitQuota> quotas = const <GenerationUnitQuota>[
      GenerationUnitQuota(unitId: 'unit:1', cards: 2),
      GenerationUnitQuota(unitId: 'unit:2', cards: 1),
    ];
    final String content = render(unitQuotas: quotas);
    final String prefix = generationUserContentPrefix(content);
    expect(prefix, isNot(contains('<units>')));
    final int materialsEnd = content.indexOf('</materials>');
    final int wishesEnd = content.indexOf('</wishes>');
    final int unitsAt = content.indexOf('<units>');
    expect(unitsAt, greaterThan(materialsEnd));
    expect(unitsAt, greaterThan(wishesEnd));
    expect(prefix, generationUserContentPrefix(render()));
  });

  test('renderUnitQuotas: <2 юнитов → пустая строка', () {
    expect(renderUnitQuotas(const <GenerationUnitQuota>[]), isEmpty);
    expect(
      renderUnitQuotas(const <GenerationUnitQuota>[
        GenerationUnitQuota(unitId: 'unit:1', cards: 1),
      ]),
      isEmpty,
    );
  });
}
