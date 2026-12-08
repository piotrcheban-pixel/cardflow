/// Фейк сетевого вызова для тестов происхождения карточки (CF-39).
///
/// Подменяется **только HTTP-вызов модели**: парсинг документа, план P1/P2,
/// приёмка P5, маппинг payload → `GeneratedCard`, запись черновиков и
/// возобновление прогона идут production-кодом. Цитата каждой карточки —
/// дословный фрагмент `materialsText` **своего** запроса (юнита), поэтому
/// проверка происхождения принимает карточку, а не пропускает фикцию.
library;

import 'dart:math' as math;

import 'package:dio/dio.dart';

import 'package:tezo/api/generation/payload_card_caller.dart';
import 'package:tezo/domain/generation/generated_card.dart';
import 'package:tezo/domain/generation/generation_provider.dart';
import 'package:tezo/domain/generation/generation_request.dart';
import 'package:tezo/domain/generation/generation_result.dart';

/// Вызов модели, отдающий карточки с цитатой из материала запроса.
class AnchorPayloadCaller implements PayloadCardCaller {
  /// Создаёт фейк; [cardsPerRequest] — ограничение числа карточек на запрос
  /// (`null` — ровно `request.limit`).
  AnchorPayloadCaller({this.cardsPerRequest});

  /// Сколько карточек вернуть на запрос; `null` — ровно `request.limit`.
  final int? cardsPerRequest;

  /// Все запросы к модели (материал каждого — свой юнит).
  final List<GenerationRequest> requests = <GenerationRequest>[];

  var _sequence = 0;

  @override
  String get promptVersion => 'gen-ru-v13';

  @override
  Future<GenerationResult> generate(
    GenerationRequest request, {
    CancelToken? cancelToken,
    CardPayloadSink? payloadSink,
  }) async {
    requests.add(request);
    final String body = materialBodyOf(request.materialsText);
    final List<String> fragments = sourceFragmentsOf(body);
    final int requested = request.limit;
    final int count = cardsPerRequest == null
        ? requested
        : (requested < cardsPerRequest! ? requested : cardsPerRequest!);
    final List<Map<String, Object?>> cards = <Map<String, Object?>>[
      for (var index = 0; index < count; index++)
        <String, Object?>{
          'front': 'Вопрос ${_sequence + index}: что утверждает фрагмент?',
          'back': 'Ответ ${_sequence + index}: положение из материала.',
          'card_type': 'basic',
          'tags': <String>['источник'],
          'source_excerpt': fragments.isEmpty
              ? null
              : fragments[index % fragments.length],
        },
    ];
    _sequence += count;
    payloadSink?.call(cards, null);
    return GenerationResult(
      provider: GenerationProvider.openai,
      model: request.account.modelId,
      promptVersion: promptVersion,
      cards: const <GeneratedCard>[],
      usage: const TokenUsage(
        promptTokens: 100,
        completionTokens: 50,
        totalTokens: 150,
      ),
    );
  }
}

/// Тело юнита из `<materials>`: после строки `## [id] …`.
///
/// Формат материалов — production (`SelectedUnits.renderMaterials`): строка
/// `Файл: …`, затем `## [unitId] заголовок` и текст юнита.
String materialBodyOf(String materials) {
  final List<String> lines = materials.split('\n');
  final int heading = lines.indexWhere(
    (String line) => line.trimLeft().startsWith('## ['),
  );
  return (heading >= 0 ? lines.sublist(heading + 1) : lines).join('\n').trim();
}

/// Дословные фрагменты тела юнита для цитат карточек.
///
/// Сначала берутся достаточно длинные строки (абзацы DOCX/TXT), затем — весь
/// текст (PDF-строка ≤ 400 символов) или его куски по 300 символов. Каждый
/// фрагмент — буквальная подстрока [body], а не пересказ.
List<String> sourceFragmentsOf(String body) {
  final List<String> paragraphs = body
      .split('\n')
      .map((String line) => line.trim())
      .where((String line) => line.length >= 60)
      .toList(growable: false);
  if (paragraphs.isNotEmpty) return paragraphs;
  final String text = body.trim();
  if (text.isEmpty) return const <String>[];
  if (text.length <= 400) return <String>[text];
  final List<String> chunks = <String>[];
  for (var start = 0; start < text.length; start += 300) {
    chunks.add(text.substring(start, math.min(text.length, start + 300)));
  }
  return chunks;
}
