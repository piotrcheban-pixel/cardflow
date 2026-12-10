/// Мок-порты UICE для тестов: считают каждый вызов (включая repair).
library;

import 'package:tezo/core/generation/generation_orchestrator.dart';
import 'package:tezo/core/intent/filter_mask.dart';

/// Мок генерации: база и точечные repair-вызовы.
final class FakeGenerationPort implements GenerationPort {
  FakeGenerationPort({this.baseBuilder, this.repairBuilder});

  /// Что вернуть на обычный вызов (получает invocation).
  final List<UiceCard> Function(GenerationInvocation invocation)? baseBuilder;

  /// Что вернуть на repair-вызов; `null` — карточка не создана.
  final UiceCard? Function(ConceptRef target, GenerationInvocation invocation)?
  repairBuilder;

  final List<GenerationInvocation> invocations = <GenerationInvocation>[];

  int get generateCalls => invocations.length;

  int get repairCalls => invocations.where((i) => i.isRepair).length;

  @override
  Future<GenerationBatch> generate(GenerationInvocation invocation) async {
    invocations.add(invocation);
    if (invocation.isRepair) {
      final ConceptRef target = invocation.repairTarget!;
      final UiceCard card =
          repairBuilder?.call(target, invocation) ??
          UiceCard(
            front: 'repair: ${target.text}',
            back: target.anchor.isEmpty ? target.text : target.anchor,
            type: target.type,
            sourceExcerpt: target.anchor.isEmpty ? target.text : target.anchor,
            conceptIds: <String>{target.id},
          );
      return GenerationBatch(cards: <UiceCard>[card], llmCalls: 1);
    }
    final List<UiceCard> cards =
        baseBuilder?.call(invocation) ?? const <UiceCard>[];
    return GenerationBatch(cards: cards, llmCalls: 1);
  }
}

/// Мок критика: считает вызовы, отбрасывает пустые ответы.
final class FakeCriticPort implements CriticPort {
  final List<List<UiceCard>> reviewed = <List<UiceCard>>[];
  final List<bool> finalPasses = <bool>[];

  int get calls => reviewed.length;

  @override
  Future<CriticBatch> review(
    List<UiceCard> cards, {
    required bool finalPass,
  }) async {
    reviewed.add(List<UiceCard>.of(cards));
    finalPasses.add(finalPass);
    return CriticBatch(
      cards: <UiceCard>[
        for (final UiceCard card in cards)
          if (card.back.trim().isNotEmpty) card,
      ],
      llmCalls: 1,
    );
  }
}

/// Хелпер: фильтр, запрещающий числовые концепты (частый сценарий).
const FilterMask noNumbersMask = FilterMask(
  excludedFromGoldPlan: <ConceptType>{ConceptType.numeric},
);
