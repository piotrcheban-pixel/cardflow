import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/api/generation/generation_images.dart';
import 'package:tezo/api/generation/generation_prompt.dart';
import 'package:tezo/api/prompts/system_prompt.dart';
import 'package:tezo/domain/generation/document_image.dart';
import 'package:tezo/domain/generation/generation_attachment.dart';
import 'package:tezo/domain/generation/plan/unit.dart';

/// Guard L1 (ADR-040 §7; A3.3): префикс запроса кэш-дружелюбен.
///
/// `<materials>` → `<images>` → `<outline>` → `<wishes>` — байт-в-байт одна и
/// та же часть для всех вызовов юнита (квоты, части, волны); меняются только
/// `<cards>`/`<coverage>` в хвосте `<task>`, system — константа без дат/UUID.
void main() {
  // Формат — `coverage_prompt.dart:154-179`: волна 2 — `definition` покрыт.
  const String wave1 =
      'не покрыто: definition (якорь: Сила — это векторная величина), '
      'formula (якорь: F = ma)';
  const String wave2 =
      'не покрыто: formula (якорь: F = ma); покрыто: definition ×1';

  final Unit unit = Unit(
    id: 'unit:000000000000001',
    fileId: 'file-a.docx',
    fileName: 'file-a.docx',
    headingPath: <String>['Лабораторная работа № 5', 'Сила и масса'],
    pageFrom: 3,
    pageTo: 4,
    charStart: 0,
    charEnd: 100,
    tokenEstimate: 30,
    mass: 1,
    kind: UnitKind.theory,
    text:
        'Сила — это векторная величина, измеряется в ньютонах (Н).\n'
        'Масса — мера инертности, килограмм (кг).',
  );
  DocumentImage image(String caption, String context, int page, int seed) =>
      DocumentImage(
        fileName: 'file-a.docx',
        bytes: Uint8List.fromList(<int>[seed, seed + 1, seed + 2]),
        mediaType: AttachmentMediaType.jpeg,
        caption: caption,
        context: context,
        page: page,
      );
  final List<DocumentImage> images = <DocumentImage>[
    image('Рис. 3. Вектор силы', 'На рисунке показана сила.', 3, 1),
    image('Рис. 4. Масса тела', 'Масса измеряется на весах.', 4, 4),
  ];

  /// Вызов части/волны юнита: производство рендерит материал и `<outline>`
  /// один раз на юнит (`unit_cards_generator.dart:185-187`).
  String userContent({required int limit, required String coverage}) =>
      buildGenerationUserContentFromUnits(
        units: <Unit>[unit],
        wishes: 'Акцент на формулах',
        limit: limit,
        imagesCatalog: buildImageCatalog(withCatalogIds(images)),
        coverage: coverage,
      );
  String prefixOf(String content) => generationUserContentPrefix(content);
  String tailOf(String content) => content.substring(prefixOf(content).length);

  test('квоты 25/10 и две волны одного юнита: префикс одинаков', () {
    final String part = userContent(limit: 25, coverage: wave1);
    final String topUp = userContent(limit: 10, coverage: wave1);
    final String nextWave = userContent(limit: 10, coverage: wave2);
    expect(prefixOf(topUp), prefixOf(part), reason: 'квота сдвинула префикс');
    expect(
      prefixOf(nextWave),
      prefixOf(part),
      reason: 'волна сдвинула префикс',
    );

    // Хвост обязан различаться, иначе тест ничего не ловит.
    final String tailPart = tailOf(part);
    final String tailTopUp = tailOf(topUp);
    final String tailWave = tailOf(nextWave);
    expect(tailPart, isNot(tailTopUp));
    expect(tailTopUp, isNot(tailWave));
    // Между частями квоты меняется ровно число в `<cards>`…
    expect(
      tailPart.replaceFirst('<cards>25</cards>', '<cards>10</cards>'),
      tailTopUp,
      reason: 'между частями изменилось что-то кроме <cards>',
    );
    // …между волнами — ровно содержимое `<coverage>`.
    expect(
      tailTopUp.replaceFirst(wave1, wave2),
      tailWave,
      reason: 'между волнами изменилось что-то кроме <coverage>',
    );
  });

  test('порядок стабильной части; `<task>` и хвост только после неё', () {
    final String prefix = prefixOf(userContent(limit: 10, coverage: wave1));
    final List<int> order = <String>[
      '<materials>',
      '<images>',
      '<outline>',
      '<wishes>',
    ].map(prefix.indexOf).toList();
    expect(
      order,
      List<int>.of(order)..sort(),
      reason: 'порядок блоков сдвинут',
    );
    expect(order, everyElement(isNonNegative), reason: 'блок потерян');
    for (final String marker in <String>['<task>', '<cards>', '<coverage>']) {
      expect(prefix, isNot(contains(marker)), reason: '$marker в префиксе');
    }
  });

  test('<images>: id по порядку списка, каталог стабилен между вызовами', () {
    final List<DocumentImage> first = withCatalogIds(images);
    final List<DocumentImage> second = withCatalogIds(images);
    final List<String> ids = first.map((DocumentImage i) => i.id).toList();
    expect(ids, <String>['img1', 'img2'], reason: 'id не по порядку списка');
    expect(buildImageCatalog(second), buildImageCatalog(first));
    expect(
      userContent(limit: 25, coverage: wave1),
      contains('<images>\n${buildImageCatalog(first)}\n</images>'),
    );
  });

  test('system: production-версия v13, без дат/времени/UUID/интерполяции', () {
    // S3-REVERT (A6): production снова baseline-промпт v13; v15 — шов.
    expect(systemPrompt, systemPromptGenRuV13);
    expect(systemPromptVersion, 'gen-ru-v13');
    final RegExp dynamic = RegExp(
      r'DateTime|\d{4}-\d{2}-\d{2}|\d{2}:\d{2}|[0-9a-f]{8}-[0-9a-f]{4}',
    );
    expect(dynamic.hasMatch(systemPrompt), isFalse, reason: 'дата в system');
    expect(systemPrompt, isNot(contains(r'${')));
  });
}
