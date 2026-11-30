// Проба цепочки изображений на реальных запросах темы «асинхронный двигатель».
//
// Проверяет production-цепочку `ImageSearchService` (Wikimedia Commons →
// Wikipedia → Openverse) без ключей: сколько запросов находит картинку, за
// сколько секунд, какой провайдер сработал и почему отказ. Ничего не пишет в БД.
//
// Запуск: dart run journal/labpdf/image_probe.dart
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
    query: 'squirrel cage rotor induction motor',
    fallback: 'squirrel cage rotor',
    kind: GeneratedCardImageKind.photo,
  ),
  (
    query: 'three phase induction motor stator winding',
    fallback: 'induction motor stator',
    kind: GeneratedCardImageKind.photo,
  ),
  (
    query: 'induction motor torque speed curve',
    fallback: 'torque speed curve',
    kind: GeneratedCardImageKind.diagram,
  ),
  (
    query: 'induction motor equivalent circuit diagram',
    fallback: 'equivalent circuit motor',
    kind: GeneratedCardImageKind.diagram,
  ),
  (
    query: 'slip ring rotor',
    fallback: 'slip ring',
    kind: GeneratedCardImageKind.photo,
  ),
  (
    query: 'induction motor wiring diagram contactor',
    fallback: 'motor contactor',
    kind: GeneratedCardImageKind.diagram,
  ),
  (
    query: 'thermal overload relay protection',
    fallback: 'thermal relay',
    kind: GeneratedCardImageKind.photo,
  ),
  (
    query: 'motor starter control circuit diagram',
    fallback: 'starter circuit',
    kind: GeneratedCardImageKind.diagram,
  ),
  (
    query: 'mechanical characteristic induction motor graph',
    fallback: 'motor characteristic',
    kind: GeneratedCardImageKind.diagram,
  ),
  (
    query: 'phase sequence indicator',
    fallback: 'phase sequence',
    kind: GeneratedCardImageKind.photo,
  ),
  (
    query: 'induction motor nameplate',
    fallback: 'motor nameplate',
    kind: GeneratedCardImageKind.photo,
  ),
  (
    query: 'wattmeter power measurement',
    fallback: 'wattmeter',
    kind: GeneratedCardImageKind.photo,
  ),
  (
    query: 'three phase power two wattmeter method',
    fallback: 'two wattmeter',
    kind: GeneratedCardImageKind.diagram,
  ),
  (
    query: 'cage rotor bars',
    fallback: 'rotor bars',
    kind: GeneratedCardImageKind.photo,
  ),
  (
    query: 'electric motor test bench',
    fallback: 'motor test bench',
    kind: GeneratedCardImageKind.photo,
  ),
  (
    query: 'electromagnetic torque induction motor',
    fallback: 'electromagnetic torque',
    kind: GeneratedCardImageKind.diagram,
  ),
  (
    query: 'energy diagram conversion electrical mechanical',
    fallback: 'energy conversion',
    kind: GeneratedCardImageKind.illustration,
  ),
  (
    query: 'synchronization synchronous speed rotating field',
    fallback: 'rotating magnetic field',
    kind: GeneratedCardImageKind.diagram,
  ),
  (
    query: 'protective earthing motor',
    fallback: 'protective earthing',
    kind: GeneratedCardImageKind.photo,
  ),
  (
    query: 'transformer equivalent circuit diagram',
    fallback: 'transformer circuit',
    kind: GeneratedCardImageKind.diagram,
  ),
];

Future<void> main() async {
  final Dio dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 60),
    ),
  );
  final List<String> log = <String>[];
  final ImageSearchService service = ImageSearchService(
    dio: dio,
    diagnostics: GenerationDiagnostics(enabled: true, sink: log.add),
    providers: buildImageProviders(dio: dio),
  );
  var found = 0;
  var totalMs = 0;
  final Map<String, int> byProvider = <String, int>{};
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
      byProvider.update(
        image.provider ?? '?',
        (int v) => v + 1,
        ifAbsent: () => 1,
      );
      stdout.writeln(
        'OK   ${entry.query} → ${image.provider} '
        '${image.mediaType.name} ${image.bytes.length}B '
        '${ms}ms | ${image.attribution ?? image.sourceUrl}',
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
    '\nИТОГ: $found из ${queries.length} '
    '(${found * 100 ~/ queries.length}%), всего ${totalMs ~/ 1000} с, '
    'среднее ${totalMs ~/ queries.length} мс, провайдеры: $byProvider',
  );
}
