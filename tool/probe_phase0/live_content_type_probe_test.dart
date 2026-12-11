// PHASE 0 probe: что именно отдают провайдеры и каким Content-Type.
// Только аудит; в CI не входит (сеть).
//
//   fvm flutter test tool/probe_phase0/live_content_type_probe_test.dart --no-pub
library;

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/api/images/image_provider.dart';
import 'package:tezo/api/images/wikimedia_image_provider.dart';
import 'package:tezo/api/images/wikipedia_image_provider.dart';
import 'package:tezo/domain/generation/card_image_kind.dart';

void main() {
  test('формат и Content-Type кандидатов', () async {
    final Dio dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(seconds: 60),
      ),
    );
    addTearDown(() => dio.close(force: true));
    final WikimediaImageProvider commons = WikimediaImageProvider(dio: dio);
    final WikipediaImageProvider wiki = WikipediaImageProvider(dio: dio);
    const List<String> queries = <String>[
      'moment force about axis diagram',
      'torque axis diagram',
      'photosynthesis chloroplast',
    ];
    for (final String query in queries) {
      // ignore: avoid_print
      print('\n=== "$query"');
      for (final ImageProvider provider in <ImageProvider>[commons, wiki]) {
        final List<ImageCandidate> found = await provider.search(
          ImageProviderQuery(
            query: query,
            kind: GeneratedCardImageKind.diagram,
          ),
        );
        for (final ImageCandidate candidate in found) {
          try {
            final Response<List<int>> response = await dio.getUri<List<int>>(
              Uri.parse(candidate.url),
              options: Options(
                responseType: ResponseType.bytes,
                receiveTimeout: const Duration(seconds: 10),
                headers: <String, String>{'User-Agent': 'TEZO/1.0'},
              ),
            );
            final List<int> bytes = response.data ?? <int>[];
            final String head = bytes
                .take(8)
                .map((int b) => b.toRadixString(16).padLeft(2, '0'))
                .join(' ');
            // ignore: avoid_print
            print(
              '  ${provider.name} "${candidate.title}" '
              'ct=${response.headers.value('content-type')} '
              'len=${bytes.length} head=$head url=${candidate.url}',
            );
          } on Object catch (e) {
            // ignore: avoid_print
            print('  ${provider.name} "${candidate.title}" ОШИБКА $e');
          }
        }
      }
    }
  }, timeout: const Timeout(Duration(minutes: 8)));
}
