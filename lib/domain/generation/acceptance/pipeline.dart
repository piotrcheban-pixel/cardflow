/// Конвейер приёмки карточек P4.
///
/// Стадии подключаются списком и вызываются по порядку. Карточка принята
/// только после прохождения **всех** стадий. Домен не зависит от Flutter и
/// не знает провайдеров: проверки приходят реализациями [CardAcceptanceStage].
library;

import 'package:cardflow/domain/generation/card_reason_code.dart';

/// Карточка на входе конвейера: сырой payload ответа модели.
final class AcceptanceCard {
  /// Создаёт карточку с payload.
  ///
  /// [sourceUnitId] — unit, для которого приложение отправило запрос. Это
  /// **не** поле ответа модели: `source_unit_id` из payload не читается
  /// (проверку происхождения делает приложение, а не модель).
  const AcceptanceCard(this.payload, {this.sourceUnitId});

  /// Сырые поля карточки (канон A8.4).
  final Map<String, Object?> payload;

  /// Unit задачи генерации, назначенный приложением; `null` — не назначен.
  final String? sourceUnitId;

  /// Копия с unit-контекстом приложения (перекрывает любое значение адаптера).
  AcceptanceCard withSourceUnit(String unitId) =>
      AcceptanceCard(payload, sourceUnitId: unitId);

  /// `front`, если строка; иначе пустая строка.
  String get front {
    final Object? value = payload['front'];
    return value is String ? value : '';
  }

  /// `back`, если строка; иначе пустая строка.
  String get back {
    final Object? value = payload['back'];
    return value is String ? value : '';
  }

  /// `card_type`, если строка.
  String? get cardType {
    final Object? value = payload['card_type'];
    return value is String ? value : null;
  }
}

/// Вердикт стадии по одной карточке.
final class CardVerdict {
  const CardVerdict._({this.reason, this.hint});

  /// Карточка прошла стадию.
  const CardVerdict.accepted() : this._();

  /// Карточка отклонена с машинной причиной.
  const CardVerdict.rejected(CardReasonCode reason) : this._(reason: reason);

  /// Карточку нужно исправить; причина не отбрасывает материал.
  const CardVerdict.needsFix(String hint) : this._(hint: hint);

  /// Машинная причина отказа (`rejected`).
  final CardReasonCode? reason;

  /// Подсказка для `needsFix`.
  final String? hint;

  /// true — карточка прошла стадию.
  bool get isAccepted => reason == null && hint == null;

  /// true — стадия отклонила карточку.
  bool get isRejected => reason != null;

  /// true — карточке нужна правка, она не принята.
  bool get isNeedsFix => hint != null;
}

/// Одна стадия приёмки.
abstract interface class CardAcceptanceStage {
  /// Оценивает карточку.
  Future<CardVerdict> evaluate(AcceptanceCard card);
}

/// Контекст пакетной стадии: материал юнита и текущее покрытие.
///
/// Пакетная стадия (P6, семантический критик) видит только карточки,
/// прошедшие per-card стадии, и проверяет их против текста своего юнита.
final class CardBatchContext {
  /// Создаёт контекст.
  const CardBatchContext({
    required this.unitId,
    required this.unitText,
    required this.coverageBlock,
    this.enabled = true,
    this.force = false,
  });

  /// Юнит, к которому относятся карточки порции.
  final String unitId;

  /// Текст юнита — материал для проверки релевантности/обоснованности.
  final String unitText;

  /// Готовый блок `<coverage>` (непокрытые элементы).
  final String coverageBlock;

  /// true — критик включён для этого прогона (P6: `plannedCards >= 15`).
  final bool enabled;

  /// true — принудительный проход (раунд починки), независимо от размера.
  final bool force;
}

/// Одна пакетная стадия приёмки.
///
/// Возвращает вердикт на **каждую** входную карточку в том же порядке;
/// несоблюдение длины — ошибка стадии (карточка не может потеряться молча).
abstract interface class CardBatchAcceptanceStage {
  /// Оценивает порцию карточек.
  Future<List<CardVerdict>> evaluateBatch(
    List<AcceptanceCard> cards,
    CardBatchContext context,
  );
}

/// Итог конвейера по одной карточке: детерминированная и финальная стадии.
///
/// Нужен циклу раундов: `deterministic` считает модельную урожайность
/// (`modelRate`), `verdict` — принята ли карточка после всех стадий.
final class CardEvaluation {
  /// Создаёт итог.
  const CardEvaluation({required this.deterministic, required this.verdict});

  /// Вердикт per-card стадий (схема, структура, `answerInFront`, …).
  final CardVerdict deterministic;

  /// Вердикт после всех стадий, включая пакетные.
  final CardVerdict verdict;
}

/// Упорядоченный конвейер стадий.
final class CardAcceptancePipeline {
  /// Создаёт конвейер; список per-card стадий не может быть пустым.
  ///
  /// [batchStages] — пакетные стадии (P6): вызываются **после** per-card
  /// стадий и получают только карточки, прошедшие их.
  CardAcceptancePipeline(
    List<CardAcceptanceStage> stages, {
    List<CardBatchAcceptanceStage> batchStages =
        const <CardBatchAcceptanceStage>[],
  }) : stages = List<CardAcceptanceStage>.unmodifiable(stages),
       batchStages = List<CardBatchAcceptanceStage>.unmodifiable(batchStages) {
    if (stages.isEmpty) {
      throw ArgumentError.value(
        stages,
        'stages',
        'Конвейер приёмки не может быть пустым',
      );
    }
  }

  /// Стадии в порядке вызова.
  final List<CardAcceptanceStage> stages;

  /// Пакетные стадии в порядке вызова.
  final List<CardBatchAcceptanceStage> batchStages;

  /// Проверяет карточку по всем per-card стадиям.
  Future<CardVerdict> evaluate(AcceptanceCard card) async {
    for (final CardAcceptanceStage stage in stages) {
      final CardVerdict verdict = await stage.evaluate(card);
      if (!verdict.isAccepted) return verdict;
    }
    return const CardVerdict.accepted();
  }

  /// Проверяет порцию карточек: per-card стадии, затем пакетные стадии.
  ///
  /// Пакетная стадия получает только выживших после per-card стадий и
  /// карточки, принятые предыдущими пакетными стадиями. Возвращает вердикт
  /// на каждую входную карточку.
  Future<List<CardEvaluation>> evaluateAll(
    List<AcceptanceCard> cards,
    CardBatchContext context,
  ) async {
    final List<CardVerdict> deterministic = <CardVerdict>[];
    for (final AcceptanceCard card in cards) {
      deterministic.add(await evaluate(card));
    }

    final Map<int, CardVerdict> finalVerdicts = <int, CardVerdict>{};
    List<int> active = <int>[
      for (var index = 0; index < cards.length; index++)
        if (deterministic[index].isAccepted) index,
    ];
    for (final int index in active) {
      finalVerdicts[index] = deterministic[index];
    }

    for (final CardBatchAcceptanceStage stage in batchStages) {
      if (active.isEmpty) break;
      final List<AcceptanceCard> input = <AcceptanceCard>[
        for (final int index in active) cards[index],
      ];
      final List<CardVerdict> results = await stage.evaluateBatch(
        input,
        context,
      );
      if (results.length != input.length) {
        throw StateError(
          'Батч-стадия вернула ${results.length} вердиктов '
          'на ${input.length} карточек',
        );
      }
      final List<int> next = <int>[];
      for (var position = 0; position < active.length; position++) {
        final int index = active[position];
        finalVerdicts[index] = results[position];
        if (results[position].isAccepted) next.add(index);
      }
      active = next;
    }

    return <CardEvaluation>[
      for (var index = 0; index < cards.length; index++)
        CardEvaluation(
          deterministic: deterministic[index],
          verdict: finalVerdicts[index] ?? deterministic[index],
        ),
    ];
  }
}
