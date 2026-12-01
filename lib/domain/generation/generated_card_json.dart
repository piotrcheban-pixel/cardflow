/// JSON-формат сгенерированной карточки для черновика прогона (TASK «Срез 8»).
///
/// Черновик хранится в БД в момент принятия (`card_drafts.card_json`), поэтому
/// структура карточки должна пережить перезапуск приложения. Байты изображений
/// **не** сериализуются: файл-хранилище не дублируется в БД. Начиная с версии 2
/// (P8) карточка хранит **относительный путь** локального файла, а не URL:
/// URL ротируется, локальный файл — нет. По пути импорт читает байты и пишет их
/// в `media/` уже при создании карточки в колоде.
///
/// Формат (версия 2) — плоский объект с `version`; версия 1 (без изображений)
/// читается для уже сохранённых черновиков. Неизвестный тип карточки или
/// версия — [FormatException]: черновик, который нельзя понять, не подменяется
/// «примерно такой» карточкой.
library;

import 'dart:typed_data';

import 'package:cardflow/domain/cards/card.dart';
import 'package:cardflow/domain/generation/card_image_kind.dart';
import 'package:cardflow/domain/generation/generated_card.dart';
import 'package:cardflow/domain/generation/generated_card_image.dart';
import 'package:cardflow/domain/generation/generated_card_image_side.dart';
import 'package:cardflow/domain/generation/generation_attachment.dart';
import 'package:cardflow/domain/generation/images/image_strategy.dart';

/// Версия формата JSON черновика карточки.
const int generatedCardJsonVersion = 2;

/// Первая версия черновика (без изображений); читается, но не пишется.
const int generatedCardJsonLegacyVersion = 1;

/// Кодирует [card] в JSON-объект формата v2 (без байтов изображений).
Map<String, Object?> encodeGeneratedCardJson(GeneratedCard card) {
  return <String, Object?>{
    'version': generatedCardJsonVersion,
    'front': card.front,
    'back': card.back,
    'card_type': card.cardType.wireName,
    'hint': card.hint,
    'tags': card.tags,
    'source_excerpt': card.sourceExcerpt,
    'source_file': card.sourceFile,
    'issues': <String>[
      for (final CardIssueCode issue in card.issues) issue.name,
    ],
    'image_query': card.imageQuery,
    'image_fallback_query': card.imageFallbackQuery,
    'image_kind': card.imageKind.wireName,
    'image_side': card.imageSide.wireName,
    'image_strategy': card.imageStrategy?.wireName,
    'question_image_ids': card.questionImageIds,
    'answer_image_ids': card.answerImageIds,
    'question_images': <Object?>[
      for (final GeneratedCardImage image in card.questionImages)
        if (image.localPath != null) _encodeImage(image),
    ],
    'answer_images': <Object?>[
      for (final GeneratedCardImage image in card.answerImages)
        if (image.localPath != null) _encodeImage(image),
    ],
    'is_occlusion': card.isOcclusion,
    'occlusion_json': card.occlusionJson,
    'section_id': card.sectionId,
    'unit_id': card.unitId,
    'angle': card.angle,
    'quote_ref': card.quoteRef,
  };
}

/// Декодирует карточку из JSON-объекта формата v1/v2.
GeneratedCard decodeGeneratedCardJson(Map<String, Object?> json) {
  final Object? version = json['version'];
  if (version != generatedCardJsonLegacyVersion &&
      version != generatedCardJsonVersion) {
    throw FormatException('Неизвестная версия черновика карточки: $version');
  }
  final Object? rawFront = json['front'];
  final Object? rawBack = json['back'];
  if (rawFront is! String || rawBack is! String) {
    throw const FormatException('У черновика карточки нет front/back');
  }
  final Object? rawType = json['card_type'];
  if (rawType is! String) {
    throw const FormatException('У черновика карточки нет card_type');
  }
  final List<String> tags = _strings(json['tags']);
  final List<String> questionImageIds = _strings(json['question_image_ids']);
  final List<String> answerImageIds = _strings(json['answer_image_ids']);
  final List<CardIssueCode> issues = <CardIssueCode>[];
  for (final String name in _strings(json['issues'])) {
    for (final CardIssueCode issue in CardIssueCode.values) {
      if (issue.name == name) {
        issues.add(issue);
        break;
      }
    }
  }
  final bool v2 = version == generatedCardJsonVersion;
  return GeneratedCard(
    front: rawFront,
    back: rawBack,
    cardType: CardType.fromWire(rawType),
    hint: _stringOrNull(json['hint']),
    tags: tags,
    sourceExcerpt: _stringOrNull(json['source_excerpt']),
    sourceFile: _stringOrNull(json['source_file']),
    issues: issues,
    imageQuery: _stringOrNull(json['image_query']),
    imageFallbackQuery: _stringOrNull(json['image_fallback_query']),
    imageKind:
        GeneratedCardImageKind.tryParse(json['image_kind']) ??
        GeneratedCardImageKind.photo,
    imageSide: GeneratedCardImageSide.parseOrDefault(json['image_side']),
    imageStrategy: ImageStrategy.tryParse(json['image_strategy']),
    questionImageIds: questionImageIds,
    answerImageIds: answerImageIds,
    questionImages: v2
        ? _decodeImages(json['question_images'])
        : const <GeneratedCardImage>[],
    answerImages: v2
        ? _decodeImages(json['answer_images'])
        : const <GeneratedCardImage>[],
    isOcclusion: json['is_occlusion'] == true,
    occlusionJson: _stringOrNull(json['occlusion_json']),
    sectionId: _stringOrNull(json['section_id']),
    unitId: _stringOrNull(json['unit_id']),
    angle: _stringOrNull(json['angle']),
    quoteRef: _stringOrNull(json['quote_ref']),
  );
}

/// Изображение → JSON: путь и метаданные, без URL и байтов.
Map<String, Object?> _encodeImage(GeneratedCardImage image) {
  final String? query = image.query.trim().isEmpty ? null : image.query;
  return <String, Object?>{
    'path': image.localPath,
    'mime_type': image.mimeType,
    'kind': image.kind.wireName,
    'query': query,
    'fallback_query': image.fallbackQuery,
    'attribution': image.attribution,
    'provider': image.provider,
    'author': image.author,
    'license': image.license,
  };
}

/// Разбор изображений стороны; битое описание — [FormatException].
List<GeneratedCardImage> _decodeImages(Object? raw) {
  if (raw == null) return const <GeneratedCardImage>[];
  if (raw is! List<Object?>) {
    throw const FormatException('question_images/answer_images — не массив');
  }
  return <GeneratedCardImage>[
    for (final Object? item in raw) _decodeImage(item),
  ];
}

/// Одно изображение из JSON черновика.
GeneratedCardImage _decodeImage(Object? raw) {
  if (raw is! Map<String, Object?>) {
    throw const FormatException('Изображение черновика — не объект');
  }
  final Object? rawPath = raw['path'];
  if (rawPath is! String || rawPath.trim().isEmpty) {
    throw const FormatException('У изображения черновика нет path');
  }
  final Object? rawMime = raw['mime_type'];
  if (rawMime is! String) {
    throw const FormatException('У изображения черновика нет mime_type');
  }
  final AttachmentMediaType mediaType = _mediaTypeOf(rawMime);
  final Object? rawKind = raw['kind'];
  final GeneratedCardImageKind kind =
      GeneratedCardImageKind.tryParse(rawKind) ??
      (throw FormatException('Неизвестный вид изображения: $rawKind'));
  return GeneratedCardImage(
    bytes: Uint8List(0),
    mediaType: mediaType,
    query: _stringOrNull(raw['query']) ?? '',
    kind: kind,
    fallbackQuery: _stringOrNull(raw['fallback_query']),
    attribution: _stringOrNull(raw['attribution']),
    provider: _stringOrNull(raw['provider']),
    author: _stringOrNull(raw['author']),
    license: _stringOrNull(raw['license']),
    localPath: rawPath,
  );
}

/// MIME → тип вложения; неизвестный MIME — [FormatException].
AttachmentMediaType _mediaTypeOf(String mime) {
  for (final AttachmentMediaType type in AttachmentMediaType.values) {
    if (type.mimeType == mime) return type;
  }
  throw FormatException('Неизвестный MIME изображения: $mime');
}

List<String> _strings(Object? raw) {
  if (raw is! List<Object?>) return const <String>[];
  return <String>[
    for (final Object? value in raw)
      if (value is String) value,
  ];
}

String? _stringOrNull(Object? raw) => raw is String ? raw : null;
