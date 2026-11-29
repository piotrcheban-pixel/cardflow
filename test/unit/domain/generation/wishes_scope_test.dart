import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:cardflow/domain/generation/document_image.dart';
import 'package:cardflow/domain/generation/generation_attachment.dart';
import 'package:cardflow/domain/generation/wishes_scope.dart';
import 'package:cardflow/domain/text/document_format.dart';
import 'package:cardflow/domain/text/parsed_document.dart';

/// Раздел — трёхстрочный блок; `start/end` считаются построителем ниже.
ParsedDocument docOf(List<String> sections, {List<int>? imageSections}) {
  final StringBuffer buffer = StringBuffer();
  final List<ParsedSection> parsed = <ParsedSection>[];
  for (final String section in sections) {
    if (buffer.isNotEmpty) buffer.write('\n\n');
    final int start = buffer.length;
    buffer.write(section);
    parsed.add(ParsedSection(start: start, end: buffer.length));
  }
  final String text = buffer.toString();
  return ParsedDocument(
    format: DocumentFormat.pdf,
    fileName: 'журнал.pdf',
    text: text,
    sections: parsed,
    images: <DocumentImage>[
      for (var index = 0; index < (imageSections?.length ?? 0); index++)
        DocumentImage(
          id: 'img$index',
          fileName: 'журнал.pdf',
          bytes: Uint8List.fromList(<int>[index]),
          mediaType: AttachmentMediaType.png,
          sectionIndex: imageSections![index],
          order: index,
        ),
    ],
  );
}

void main() {
  group('parseWishesScope — разбор ограничения', () {
    test('без ограничения пожелания не активны', () {
      expect(parseWishesScope(null).isActive, isFalse);
      expect(parseWishesScope('').isActive, isFalse);
      expect(
        parseWishesScope('Сделай 50 карточек по всему материалу').isActive,
        isFalse,
      );
    });

    test('«только по Работе №5» — ограничение на работу №5', () {
      final WishesScope scope = parseWishesScope(
        'Сделай карточки только по Работе №5, остальное не нужно',
      );
      expect(scope.isActive, isTrue);
      expect(scope.kind, WishesScopeKind.work);
      expect(scope.numbers, <int>{5});
    });

    test('«Только Работа № 5» в начале пожеланий', () {
      final WishesScope scope = parseWishesScope('Только Работа № 5');
      expect(scope.isActive, isTrue);
      expect(scope.kind, WishesScopeKind.work);
      expect(scope.numbers, <int>{5});
    });

    test('«только раздел 3» — ограничение на раздел', () {
      final WishesScope scope = parseWishesScope('только раздел 3');
      expect(scope.isActive, isTrue);
      expect(scope.kind, WishesScopeKind.section);
      expect(scope.numbers, <int>{3});
    });

    test('«только про трансформаторы» — тематическое ограничение', () {
      final WishesScope scope = parseWishesScope('Только про трансформаторы');
      expect(scope.isActive, isTrue);
      expect(scope.kind, WishesScopeKind.topic);
      expect(scope.stems, isNotEmpty);
      expect(scope.matchesText('Опыт холостого хода трансформатора'), isTrue);
      expect(
        scope.matchesText('Скольжение ротора асинхронного двигателя'),
        isFalse,
      );
    });

    test('ограничение по ЛР и по главе', () {
      expect(parseWishesScope('только ЛР №4').numbers, <int>{4});
      expect(parseWishesScope('только глава «Кинематика»').isActive, isTrue);
    });

    test('тема на «тем…» — это тема, а не слово «раздел»', () {
      // Префикс «тем» ловил «температуру», и ограничение молча пропадало.
      final WishesScope scope = parseWishesScope('только про температуру');
      expect(scope.isActive, isTrue);
      expect(scope.kind, WishesScopeKind.topic);
      expect(
        scope.matchesText('Температура плавления льда равна 0 °C'),
        isTrue,
      );
      expect(scope.matchesText('Резонанс напряжений в цепи'), isFalse);
    });

    test('«только тема 3» остаётся ограничением по разделу', () {
      final WishesScope scope = parseWishesScope('только тема 3');
      expect(scope.kind, WishesScopeKind.section);
      expect(scope.numbers, <int>{3});
    });
  });

  group('WishesScope.matchesSection', () {
    test('работа №5 совпадает в заголовке и в тексте', () {
      final WishesScope scope = parseWishesScope('только по работе №5');
      expect(
        scope.matchesSection(
          title: 'Работа №5. Асинхронный двигатель',
          text: 'Цель работы',
        ),
        isTrue,
      );
      expect(
        scope.matchesSection(
          title: null,
          text: 'Лабораторная работа № 5. Исследование двигателя',
        ),
        isTrue,
      );
      expect(
        scope.matchesSection(
          title: 'Работа №4. Трансформатор',
          text: 'Опыты холостого хода',
        ),
        isFalse,
      );
    });

    test('число без структурного слова не считается совпадением', () {
      final WishesScope scope = parseWishesScope('только по работе №5');
      expect(
        scope.matchesSection(
          title: null,
          text: 'Сопротивление 5 Ом, напряжение 220 В',
        ),
        isFalse,
      );
    });
  });

  group('restrictDocumentsToWishesScope', () {
    test('без ограничения документы не меняются', () {
      final ParsedDocument doc = docOf(<String>['Раздел A', 'Раздел B']);
      final ScopedDocuments scoped = restrictDocumentsToWishesScope(
        <ParsedDocument>[doc],
        parseWishesScope('Сделай 10 карточек'),
      );
      expect(scoped.documents.single, same(doc));
      expect(scoped.matched, isFalse);
      expect(scoped.applied, isFalse);
    });

    test('работа №5: остаются её страницы, остальные работы вырезаны', () {
      final ParsedDocument doc = docOf(<String>[
        'Оформление отчёта. Все надписи выполняют чернилами.',
        'Работа №3. Трёхфазная цепь звездой.',
        'Работа №4. Трансформатор. Опыт холостого хода.',
        'Работа №5. Асинхронный двигатель с короткозамкнутым ротором.',
        'Протокол измерений: n1 = 1500 об/мин, n2 = 1420 об/мин.',
        'Работа №6. Синхронный генератор.',
      ]);
      final ScopedDocuments scoped = restrictDocumentsToWishesScope(
        <ParsedDocument>[doc],
        parseWishesScope('Сделай 50 карточек только по Работе №5'),
      );
      expect(scoped.matched, isTrue);
      expect(scoped.applied, isTrue);
      expect(scoped.sectionsKept, 2);
      final ParsedDocument restricted = scoped.documents.single;
      expect(restricted.sections.length, 2);
      expect(restricted.text, contains('Работа №5'));
      expect(restricted.text, contains('Протокол измерений'));
      expect(restricted.text, isNot(contains('Трансформатор')));
      expect(restricted.text, isNot(contains('Синхронный генератор')));
      // Границы разделов консистентны с новым текстом.
      for (final ParsedSection section in restricted.sections) {
        expect(section.start, lessThan(section.end));
        expect(section.end, lessThanOrEqualTo(restricted.text.length));
      }
    });

    test('страницы без заголовков (PDF): совпадение по тексту раздела', () {
      final ParsedDocument doc = docOf(<String>[
        'Содержание журнала и требования к оформлению.',
        'Лабораторная работа №5. Цель: изучить асинхронный двигатель.',
        'Указания к работе №5: снять механическую характеристику.',
        'Лабораторная работа №2. Резонанс напряжений.',
      ]);
      final ScopedDocuments scoped = restrictDocumentsToWishesScope(
        <ParsedDocument>[doc],
        parseWishesScope('только по работе №5'),
      );
      expect(scoped.matched, isTrue);
      expect(scoped.documents.single.text, contains('асинхронный двигатель'));
      expect(scoped.documents.single.text, contains('механическую'));
      expect(scoped.documents.single.text, isNot(contains('Резонанс')));
    });

    test('тематическое ограничение вырезает чужие разделы', () {
      final ParsedDocument doc = docOf(<String>[
        'Трансформатор: коэффициент трансформации и опыт короткого замыкания.',
        'Асинхронный двигатель: скольжение и механическая характеристика.',
      ]);
      final ScopedDocuments scoped = restrictDocumentsToWishesScope(
        <ParsedDocument>[doc],
        parseWishesScope('Только про трансформаторы'),
      );
      expect(scoped.matched, isTrue);
      expect(
        scoped.documents.single.text,
        contains('коэффициент трансформации'),
      );
      expect(scoped.documents.single.text, isNot(contains('скольжение')));
    });

    test('если совпадений нет, материал остаётся целиком и это видно', () {
      final ParsedDocument doc = docOf(<String>[
        'Работа №1. Введение.',
        'Работа №2. Резонанс.',
      ]);
      final ScopedDocuments scoped = restrictDocumentsToWishesScope(
        <ParsedDocument>[doc],
        parseWishesScope('только по работе №5'),
      );
      expect(scoped.matched, isFalse);
      expect(scoped.applied, isFalse);
      expect(scoped.documents.single, same(doc));
    });

    test('изображения вырезанных разделов не остаются в каталоге', () {
      final ParsedDocument doc = docOf(
        <String>['Работа №4. Трансформатор.', 'Работа №5. Двигатель.'],
        imageSections: <int>[0, 1],
      );
      final ScopedDocuments scoped = restrictDocumentsToWishesScope(
        <ParsedDocument>[doc],
        parseWishesScope('только по работе №5'),
      );
      final ParsedDocument restricted = scoped.documents.single;
      expect(restricted.images.length, 1);
      expect(restricted.images.single.sectionIndex, 0);
      expect(restricted.images.single.id, 'img1');
    });

    test('несколько документов: ограничение применяется к каждому', () {
      final ParsedDocument first = docOf(<String>['Работа №5. Двигатель.']);
      final ParsedDocument second = docOf(<String>[
        'Работа №2. Резонанс напряжений.',
      ]);
      final ScopedDocuments scoped = restrictDocumentsToWishesScope(
        <ParsedDocument>[first, second],
        parseWishesScope('только по работе №5'),
      );
      expect(scoped.matched, isTrue);
      expect(scoped.documents.length, 2);
      expect(scoped.documents[0].text, contains('Двигатель'));
      // Во втором файле ограничения нет — он остаётся целым, чтобы не потерять
      // материал пользователя молча.
      expect(scoped.documents[1], same(second));
    });
  });
}
