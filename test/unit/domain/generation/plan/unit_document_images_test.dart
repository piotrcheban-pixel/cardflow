import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/domain/generation/document_image.dart';
import 'package:tezo/domain/generation/generation_attachment.dart';
import 'package:tezo/domain/generation/plan/unit.dart';
import 'package:tezo/domain/generation/plan/unit_document_images.dart';
import 'package:tezo/domain/text/document_format.dart';
import 'package:tezo/domain/text/parsed_document.dart';

/// GH-04: каталог изображений по юнитам.
///
/// Собственные картинки файла — всегда; картинки другого документа — только
/// при смысловой связи (пересечение значимых слов), а не все подряд.
void main() {
  final Uint8List bytes = Uint8List.fromList(<int>[1, 2, 3]);

  DocumentImage image({
    required String fileName,
    String? caption,
    String? context,
    int? page,
    int order = 0,
    int sectionIndex = 0,
  }) {
    return DocumentImage(
      fileName: fileName,
      bytes: bytes,
      mediaType: AttachmentMediaType.png,
      caption: caption,
      context: context,
      page: page,
      order: order,
      sectionIndex: sectionIndex,
    );
  }

  Unit unit({
    required String id,
    required String fileName,
    required String text,
    int? pageFrom,
    int? pageTo,
    int charStart = 0,
    int? charEnd,
  }) {
    return Unit(
      id: id,
      fileId: fileName,
      fileName: fileName,
      headingPath: const <String>['Работа 5'],
      pageFrom: pageFrom,
      pageTo: pageTo,
      charStart: charStart,
      charEnd: charEnd ?? text.length,
      tokenEstimate: 10,
      mass: 1,
      kind: UnitKind.theory,
      text: text,
    );
  }

  test('собственные изображения файла входят в юнит', () {
    final Map<String, List<DocumentImage>> result = unitDocumentImages(
      units: <Unit>[
        unit(
          id: 'u1',
          fileName: 'A.pdf',
          text: 'Схема двигателя постоянного тока и коллектор',
        ),
      ],
      images: <DocumentImage>[
        image(fileName: 'A.pdf', caption: 'Схема двигателя', order: 1),
        image(fileName: 'A.pdf', caption: 'Коллектор', order: 0),
        image(fileName: 'B.pdf', caption: 'Посторонний график'),
      ],
    );
    expect(result['u1'], hasLength(2));
    expect(result['u1']!.first.caption, 'Коллектор');
    expect(result['u1']!.last.caption, 'Схема двигателя');
  });

  test('страницы юнита фильтруют собственные изображения', () {
    final Map<String, List<DocumentImage>> result = unitDocumentImages(
      units: <Unit>[
        unit(
          id: 'u1',
          fileName: 'A.pdf',
          text: 'Теоретический материал',
          pageFrom: 3,
          pageTo: 4,
        ),
      ],
      images: <DocumentImage>[
        image(fileName: 'A.pdf', page: 1),
        image(fileName: 'A.pdf', page: 3),
        image(fileName: 'A.pdf', page: 4),
      ],
    );
    expect(result['u1'], hasLength(2));
    expect(result['u1']!.map((DocumentImage i) => i.page), <int>[3, 4]);
  });

  test('кросс-документное изображение добавляется только по смыслу', () {
    final Map<String, List<DocumentImage>> result = unitDocumentImages(
      units: <Unit>[
        unit(
          id: 'u1',
          fileName: 'A.pdf',
          text:
              'Устройство асинхронного двигателя и вращающееся магнитное поле',
        ),
      ],
      images: <DocumentImage>[
        image(
          fileName: 'B.pdf',
          caption: 'Асинхронный двигатель',
          context: 'Вращающееся магнитное поле статора',
        ),
        image(fileName: 'B.pdf', caption: 'Тепловой насос'),
      ],
    );
    expect(result['u1'], hasLength(1));
    expect(result['u1']!.single.caption, 'Асинхронный двигатель');
  });

  test('лимит изображений на юнит соблюдается', () {
    final Map<String, List<DocumentImage>> result = unitDocumentImages(
      units: <Unit>[
        unit(id: 'u1', fileName: 'A.pdf', text: 'Материал раздела'),
      ],
      images: <DocumentImage>[
        for (var index = 0; index < 30; index++)
          image(fileName: 'A.pdf', order: index),
      ],
      maxPerUnit: 5,
    );
    expect(result['u1'], hasLength(5));
  });

  test('разделы документа разделяют свои изображения (B2)', () {
    const String firstText = 'Первый раздел про статор и обмотку.';
    const String secondText = 'Второй раздел про ротор и подшипники.';
    final String text = '$firstText\n$secondText';
    final int split = firstText.length + 1;
    final ParsedDocument document = ParsedDocument(
      format: DocumentFormat.docx,
      fileName: 'A.docx',
      text: text,
      sections: <ParsedSection>[
        ParsedSection(start: 0, end: split, title: 'Статор'),
        ParsedSection(start: split, end: text.length, title: 'Ротор'),
      ],
      images: <DocumentImage>[
        image(fileName: 'A.docx', caption: 'Схема статора', sectionIndex: 0),
        image(fileName: 'A.docx', caption: 'Схема ротора', sectionIndex: 1),
      ],
    );
    final Map<String, List<DocumentImage>> result = unitDocumentImages(
      units: <Unit>[
        unit(
          id: 'u1',
          fileName: 'A.docx',
          text: firstText,
          charStart: 0,
          charEnd: split,
        ),
        unit(
          id: 'u2',
          fileName: 'A.docx',
          text: secondText,
          charStart: split,
          charEnd: text.length,
        ),
      ],
      images: document.images,
      documents: <String, ParsedDocument>{'A.docx': document},
    );
    expect(result['u1']!.single.caption, 'Схема статора');
    expect(result['u2']!.single.caption, 'Схема ротора');
    expect(result['u1'], hasLength(1));
    expect(result['u2'], hasLength(1));
  });
  test('пустой каталог: у каждого юнита пустой список', () {
    final Map<String, List<DocumentImage>> result = unitDocumentImages(
      units: <Unit>[
        unit(id: 'u1', fileName: 'A.pdf', text: 'Текст'),
        unit(id: 'u2', fileName: 'B.pdf', text: 'Текст'),
      ],
      images: const <DocumentImage>[],
    );
    expect(result['u1'], isEmpty);
    expect(result['u2'], isEmpty);
  });
}
