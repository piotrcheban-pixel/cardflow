// Локальная проверка «Строгая фильтрация» на реальном файле (ШАГ 5).
//
// Читает настоящий .docx, разбирает production-парсером `DocxParser`, строит
// план production-функцией `buildRunPlan` с указанными пожеланиями и печатает:
// число разделов до/после ограничения, заказ/достижимо и фрагмент материала,
// который реально уйдёт модели. Запуск:
//   dart run journal/.probe/scope_probe.dart <docx> <wishes>
library;

import 'dart:io';

import 'package:cardflow/api/generation/generation_plan_builder.dart';
import 'package:cardflow/api/generation/generation_plan_entry.dart';
import 'package:cardflow/api/parsers/docx_parser.dart';
import 'package:cardflow/domain/generation/generation_error.dart';
import 'package:cardflow/domain/generation/generation_plan.dart';
import 'package:cardflow/domain/generation/generation_run.dart';
import 'package:cardflow/domain/generation/model_capabilities.dart';
import 'package:cardflow/domain/generation/provider_account.dart';
import 'package:cardflow/domain/generation/provider_preset.dart';
import 'package:cardflow/domain/generation/wishes_scope.dart';
import 'package:cardflow/domain/text/parsed_document.dart';

Future<void> main(List<String> args) async {
  final String path = args.isNotEmpty
      ? args[0]
      : 'journal/.probe/lab_journal.docx';
  final String wishes = args.length > 1
      ? args[1]
      : 'Сделай 10 карточек только по Работе №5';

  final File file = File(path);
  if (!file.existsSync()) {
    stderr.writeln('Файл не найден: $path');
    exitCode = 2;
    return;
  }
  final ParsedDocument document = await const DocxParser().parse(
    await file.readAsBytes(),
    fileName: file.uri.pathSegments.last,
  );
  stdout.writeln('Файл: ${document.fileName}');
  stdout.writeln('Разделов в документе: ${document.sections.length}');
  for (var i = 0; i < document.sections.length; i++) {
    final ParsedSection section = document.sections[i];
    final String title = (section.title ?? '').trim();
    final String head = document.text
        .substring(section.start, section.end)
        .trim()
        .split('\n')
        .first;
    stdout.writeln('  [$i] ${title.isEmpty ? head : title}');
  }

  final ProviderPreset preset = providerPresetById('deepseek')!;
  final ProviderAccount account = ProviderAccount.fromPreset(
    preset,
    id: preset.id,
  );
  final ScopedDocuments scoped = scopeDocumentsForRun(
    GenerationRunRequest(
      documents: <ParsedDocument>[document],
      account: account,
      deckName: 'Проверка',
      wishes: wishes,
      requestedCards: 10,
    ),
  );
  stdout.writeln('Пожелания: «$wishes»');
  stdout.writeln('Ограничение: ${scoped.scope}');
  stdout.writeln(
    'Разделов оставлено: ${scoped.sectionsKept} из ${scoped.sectionsTotal} '
    '(применено: ${scoped.applied})',
  );
  final GenerationPlan plan;
  try {
    plan = buildRunPlan(
      builder: const GenerationPlanBuilder(),
      request: GenerationRunRequest(
        documents: <ParsedDocument>[document],
        account: account,
        deckName: 'Проверка',
        wishes: wishes,
        requestedCards: 10,
      ),
      capabilities: const ModelCapabilities(
        contextWindowTokens: 128000,
        contextSource: CapabilitySource.officialCatalog,
        pricing: null,
        pricingSource: CapabilitySource.unknown,
      ),
    )!;
  } on GenerationException catch (error) {
    stdout.writeln('План не построен: ${error.code.name}');
    stdout.writeln('Сообщение UI: «раздел, указанный в пожеланиях, не найден»');
    return;
  }
  stdout.writeln(
    'План: частей ${plan.chunks.length}, заказано ${plan.requestedCards}, '
    'достижимо ${plan.achievableCards}',
  );
  final String material = plan.chunks
      .map((PlannedChunk chunk) => chunk.materialsText)
      .join('\n');
  stdout.writeln('--- Материал, который уйдёт модели ---');
  stdout.writeln(
    material.length > 1600 ? '${material.substring(0, 1600)}…' : material,
  );
}
