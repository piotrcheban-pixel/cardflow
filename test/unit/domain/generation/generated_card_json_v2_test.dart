import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:cardflow/domain/cards/card.dart';
import 'package:cardflow/domain/generation/card_image_kind.dart';
import 'package:cardflow/domain/generation/generated_card.dart';
import 'package:cardflow/domain/generation/generated_card_image.dart';
import 'package:cardflow/domain/generation/generated_card_json.dart';
import 'package:cardflow/domain/generation/generation_attachment.dart';

void main() {
  final Uint8List bytes = Uint8List.fromList(<int>[
    0x89,
    0x50,
    0x4E,
    0x47,
    0x0D,
    0x0A,
    0x1A,
    0x0A,
    1,
    2,
    3,
  ]);

  GeneratedCard cardWithImage() => GeneratedCard(
    front: 'Вопрос',
    back: 'Ответ',
    cardType: CardType.basic,
    tags: const <String>['тема'],
    questionImages: <GeneratedCardImage>[
      GeneratedCardImage(
        bytes: bytes,
        mediaType: AttachmentMediaType.png,
        query: 'truss bridge diagram',
        fallbackQuery: 'truss',
        kind: GeneratedCardImageKind.diagram,
        provider: 'wikimedia',
        author: 'Иван',
        license: 'CC BY-SA 4.0',
        attribution: 'Иван · CC BY-SA 4.0',
        localPath: 'image-staging/run-1/img-1.png',
      ),
    ],
  );

  test('v2: путь локального файла, без URL и байтов', () {
    final Map<String, Object?> json = encodeGeneratedCardJson(cardWithImage());
    expect(json['version'], 2);
    final String text = jsonEncode(json);
    expect(text, isNot(contains('source_url')));
    expect(text, isNot(contains('http')));
    final List<Object?> images = json['question_images']! as List<Object?>;
    final Map<String, Object?> first = images.single! as Map<String, Object?>;
    expect(first['path'], 'image-staging/run-1/img-1.png');
    expect(first['mime_type'], 'image/png');
    expect(first['kind'], 'diagram');
    expect(first['query'], 'truss bridge diagram');
    expect(first.containsKey('bytes'), isFalse);
  });

  test('v2 → decode восстанавливает путь и сторону', () {
    final GeneratedCard decoded = decodeGeneratedCardJson(
      encodeGeneratedCardJson(cardWithImage()),
    );
    expect(decoded.front, 'Вопрос');
    expect(decoded.questionImages, hasLength(1));
    final GeneratedCardImage image = decoded.questionImages.single;
    expect(image.localPath, 'image-staging/run-1/img-1.png');
    expect(image.mediaType, AttachmentMediaType.png);
    expect(image.kind, GeneratedCardImageKind.diagram);
    expect(image.provider, 'wikimedia');
    expect(image.bytes, isEmpty);
    expect(decoded.answerImages, isEmpty);
  });

  test('v1 остаётся читаемым: изображений нет, байты не выдумываются', () {
    final Map<String, Object?> legacy = <String, Object?>{
      'version': 1,
      'front': 'Старый вопрос',
      'back': 'Старый ответ',
      'card_type': 'basic',
      'tags': <Object?>[],
    };
    final GeneratedCard decoded = decodeGeneratedCardJson(legacy);
    expect(decoded.front, 'Старый вопрос');
    expect(decoded.questionImages, isEmpty);
    expect(decoded.answerImages, isEmpty);
  });

  test('v2 без path — FormatException (битый черновик не подменяется)', () {
    final Map<String, Object?> json = encodeGeneratedCardJson(cardWithImage());
    final List<Object?> images = json['question_images']! as List<Object?>;
    (images.single! as Map<String, Object?>).remove('path');
    expect(
      () => decodeGeneratedCardJson(json),
      throwsA(isA<FormatException>()),
    );
  });

  test('неизвестная версия — FormatException', () {
    expect(
      () => decodeGeneratedCardJson(<String, Object?>{
        'version': 99,
        'front': 'Вопрос',
        'back': 'Ответ',
        'card_type': 'basic',
      }),
      throwsA(isA<FormatException>()),
    );
  });
}
