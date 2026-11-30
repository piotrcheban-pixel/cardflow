import 'package:flutter_test/flutter_test.dart';

import 'package:cardflow/api/generation/generation_plan_builder.dart';
import 'package:cardflow/domain/generation/generation_plan.dart';
import 'package:cardflow/domain/generation/model_capabilities.dart';
import 'package:cardflow/domain/generation/plan/quota_planner.dart';
import 'package:cardflow/domain/text/document_format.dart';
import 'package:cardflow/domain/text/parsed_document.dart';

/// P2: `GenerationPlanBuilder` переведён на `PlanResult` и не скрывает stretch.
void main() {
  ParsedDocument documentWithWorks() {
    final StringBuffer buffer = StringBuffer();
    final String filler = 'а' * 120;
    final List<ParsedSection> sections = <ParsedSection>[];
    for (var work = 1; work <= 5; work++) {
      final int start = buffer.length;
      buffer
        ..writeln('Работа №$work. Тема $work')
        ..writeln('Цель работы:')
        ..writeln('Содержание работы $work. $filler')
        ..writeln('Порядок выполнения работы:')
        ..writeln('б' * 120)
        ..writeln('Вопросы к работе:')
        ..writeln('в' * 120);
      sections.add(
        ParsedSection(
          start: start,
          end: buffer.length,
          title: 'Работа №$work. Тема $work',
        ),
      );
    }
    return ParsedDocument(
      format: DocumentFormat.txt,
      fileName: 'works.txt',
      text: buffer.toString(),
      sections: sections,
    );
  }

  ModelCapabilities caps() => const ModelCapabilities(
    contextWindowTokens: 128000,
    contextSource: CapabilitySource.officialCatalog,
    pricingSource: CapabilitySource.unknown,
  );

  test('builder прикладывает QuotaPlan с Σtarget == N', () {
    final GenerationPlan plan = const GenerationPlanBuilder().build(
      documents: <ParsedDocument>[documentWithWorks()],
      capabilities: caps(),
      requestedCards: 50,
    );
    expect(plan.units, isNotNull);
    expect(plan.quotas, isA<QuotaPlan>());
    final QuotaPlan quotas = plan.quotas! as QuotaPlan;
    expect(quotas.totalTarget, 50);
    expect(plan.quotaCapacity, quotas.estimatedCapacity);
    expect(plan.quotaStretchCount, quotas.stretchCount);
  });

  test('stretch — диагностический лог, не пользовательское предупреждение', () {
    final List<String> messages = <String>[];
    final GenerationPlan plan =
        GenerationPlanBuilder(quotaDiagnostics: messages.add).build(
          documents: <ParsedDocument>[documentWithWorks()],
          capabilities: caps(),
          requestedCards: 50,
        );
    final QuotaPlan quotas = plan.quotas! as QuotaPlan;
    expect(quotas.stretchCount, greaterThan(0));
    expect(messages, isNotEmpty);
    expect(messages.single, contains('stretch='));
    expect(messages.single, isNot(contains('предупрежд')));
  });
}
