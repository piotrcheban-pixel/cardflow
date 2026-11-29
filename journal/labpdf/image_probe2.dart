// Сокращённая проба цепочки изображений: 3 «промаха» и 5 контролей.
//
// Печатает для каждого запроса: провайдер, размер, время и причины отказа из
// диагностики. Нужна, чтобы отличить «плохой запрос модели» от «цепочка не
// находит» до правок.
//
// Запуск: dart run journal/labpdf/image_probe2.dart
library;

import 'dart:io';

import 'package:dio/dio.dart';

import 'package:cardflow/api/generation/generation_diagnostics.dart';
import 'package:cardflow/api/images/image_providers.dart';
import 'package:cardflow/api/images/image_search_service.dart';
import 'package:cardflow/domain/generation/card_image_kind.dart';
import 'package:cardflow/domain/generation/generated_card_image.dart';

const List<({String query, String? fallback, GeneratedCardImageKind kind})>
queries = <({String query, String? fallback, GeneratedCardImageKind kind})>[
  (
    query: 'power factor wattmeter voltmeter ammeter',
    fallback: 'power factor measurement',
    kind: GeneratedCardImageKind.photo,
  ),
  (
    query: 'tachogenerator speed sensor',
    fallback: 'tachogenerator',
    kind: GeneratedCardImageKind.photo,
  ),
  (
    query: 'strain gauge torque sensor',
    fallback: 'torque sensor',
    kind: GeneratedCardImageKind.photo,
  ),
  (
    query: 'squirrel cage rotor',
    fallback: 'squirrel cage rotor',
    kind: GeneratedCardImageKind.photo,
  ),
  (
    query: 'induction motor torque speed curve',
    fallback: 'torque speed curve',
    kind: GeneratedCardImageKind.diagram,
  ),
  (
    query: 'thermal overload relay',
    fallback: 'thermal relay',
    kind: GeneratedCardImageKind.photo,
  ),
  (
    query: 'slip ring rotor',
    fallback: 'slip ring',
    kind: GeneratedCardImageKind.photo,
  ),
  (
    query: 'wattmeter',
    fallback: 'wattmeter',
    kind: GeneratedCardImageKind.photo,
  ),
];

Future<void> main() async {
  final Dio dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 45),
    ),
  );
  final List<String> log = <String>[];
  final ImageSearchService service = ImageSearchService(
    dio: dio,
    providers: buildImageProviders(dio: dio),
    diagnostics: GenerationDiagnostics(enabled: true, sink: log.add),
    providerTimeout: const Duration(seconds: 8),
    cardBudget: const Duration(seconds: 25),
  );
  var found = 0;
  var totalMs = 0;
  for (final entry in queries) {
    log.clear();
    final DateTime started = DateTime.now();
    GeneratedCardImage? image;
    try {
      image = await service.findImage(
        entry.query,
        fallbackQuery: entry.fallback,
        kind: entry.kind,
      );
    } on Object catch (error) {
      stdout.writeln('ОШИБКА ${entry.query}: $error');
    }
    final int ms = DateTime.now().difference(started).inMilliseconds;
    totalMs += ms;
    if (image != null) {
      found++;
      stdout.writeln(
        'OK   ${entry.query} → ${image.provider} ${image.bytes.length}B '
        '${ms}ms',
      );
    } else {
      stdout.writeln('MISS ${entry.query} — ${ms}ms');
      for (final String line in log) {
        stdout.writeln('     · $line');
      }
    }
  }
  dio.close(force: true);
  stdout.writeln(
    '\nИТОГ: $found из ${queries.length} за ${totalMs ~/ 1000} с',
  );
}

