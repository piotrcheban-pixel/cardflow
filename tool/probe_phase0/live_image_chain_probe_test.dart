// PHASE 0 probe: где именно теряется картинка в цепочке поиска.
// Только аудит; в CI не входит (сеть).
//
//   fvm flutter test tool/probe_phase0/live_image_chain_probe_test.dart --no-pub
library;

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/api/images/image_dimensions.dart';
import 'package:tezo/api/images/image_provider.dart';
import 'package:tezo/api/images/image_search_service.dart';
import 'package:tezo/api/images/openverse_image_provider.dart';
import 'package:tezo/api/images/wikimedia_image_provider.dart';
import 'package:tezo/api/images/wikipedia_image_provider.dart';
import 'package:tezo/domain/generation/card_image_kind.dart';
import 'package:tezo/domain/generation/image_relevance.dart';

void main() {
  test('диагностика звеньев цепочки', () async {
    final Dio dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(seconds: 60),
      ),
    );
    addTearDown(() => dio.close(force: true));
    final List<ImageProvider> providers = <ImageProvider>[
      WikimediaImageProvider(dio: dio),
      WikipediaImageProvider(dio: dio),
      OpenverseImageProvider(dio: dio),
    ];
    const List<String> queries = <String>[
      'moment force about axis diagram',
      'torque axis diagram',
      'photosynthesis chloroplast',
      'момент силы относительно оси',
    ];
    for (final String query in queries) {
      // ignore: avoid_print
      print('\n=== "$query" tokens=${significantTokens(query)}');
      for (final ImageProvider provider in providers) {
        try {
          final List<ImageCandidate> found = await provider.search(
            ImageProviderQuery(
              query: query,
              kind: GeneratedCardImageKind.diagram,
            ),
          );
          // ignore: avoid_print
          print('  ${provider.name}: ${found.length} кандидатов');
          for (final ImageCandidate candidate in found.take(5)) {
            final double score = imageRelevanceScore(
              query: query,
              title: candidate.title,
              description: candidate.description,
            );
            final bool relevant = score >= kMinImageRelevance;
            String dl = '-';
            if (relevant) {
              try {
                final Response<List<int>> response = await dio
                    .getUri<List<int>>(
                      Uri.parse(candidate.url),
                      options: Options(
                        responseType: ResponseType.bytes,
                        receiveTimeout: const Duration(seconds: 10),
                        headers: <String, String>{'User-Agent': 'TEZO/1.0'},
                      ),
                    );
                final List<int>? bytes = response.data;
                final ImageDimensions? dims = bytes == null
                    ? null
                    : ImageDimensions.read(bytes);
                dl =
                    '${bytes?.length ?? 0}Б '
                    'dims=${dims?.width}x${dims?.height} '
                    'usable=${dims?.isUsable} '
                    'mime=${bytes == null ? '-' : mediaTypeOfImageBytes(bytes)}';
              } on Object catch (e) {
                dl = 'ОШИБКА ${e.runtimeType}';
              }
            }
            // ignore: avoid_print
            print(
              '    ${relevant ? 'PASS' : 'drop'} '
              'score=${score.toStringAsFixed(2)} '
              'title=${candidate.title} | dl=$dl',
            );
          }
        } on Object catch (e) {
          // ignore: avoid_print
          print('  ${provider.name}: ОШИБКА ${e.runtimeType} $e');
        }
      }
    }
  }, timeout: const Timeout(Duration(minutes: 8)));
}
