// PHASE 0 probe: живая проверка цепочки поиска картинок production-сборки.
// Только аудит; в CI не входит (сеть).
//
//   fvm flutter test tool/probe_phase0/live_image_probe_test.dart --no-pub
library;

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/api/images/image_providers.dart';
import 'package:tezo/api/images/image_search_service.dart';
import 'package:tezo/domain/generation/card_image_kind.dart';
import 'package:tezo/domain/generation/generated_card_image.dart';

void main() {
  test('живая цепочка поиска картинок', () async {
    final Dio dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(seconds: 180),
      ),
    );
    addTearDown(() => dio.close(force: true));
    final ImageSearchService service = ImageSearchService(
      dio: dio,
      providers: buildImageProviders(dio: dio),
    );
    const List<String> queries = <String>[
      'moment force about axis diagram',
      'torque axis diagram',
      'photosynthesis chloroplast',
      'момент силы относительно оси',
    ];
    for (final String query in queries) {
      final Stopwatch watch = Stopwatch()..start();
      GeneratedCardImage? image;
      Object? error;
      try {
        image = await service.findImage(
          query,
          kind: GeneratedCardImageKind.diagram,
        );
      } on Object catch (e) {
        error = e;
      }
      watch.stop();
      // ignore: avoid_print
      print(
        'QUERY "$query" -> ${watch.elapsedMilliseconds}ms '
        '${image == null ? 'НЕТ (error=$error)' : 'OK ${image.bytes.length} Б '
                  '${image.mediaType.mimeType} ${image.sourceUrl}'}',
      );
    }
  }, timeout: const Timeout(Duration(minutes: 5)));
}
