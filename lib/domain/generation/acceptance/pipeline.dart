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

/// Упорядоченный конвейер стадий.
final class CardAcceptancePipeline {
  /// Создаёт конвейер; список не может быть пустым.
  CardAcceptancePipeline(List<CardAcceptanceStage> stages)
    : stages = List<CardAcceptanceStage>.unmodifiable(stages) {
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

  /// Проверяет карточку по всем стадиям.
  Future<CardVerdict> evaluate(AcceptanceCard card) async {
    for (final CardAcceptanceStage stage in stages) {
      final CardVerdict verdict = await stage.evaluate(card);
      if (!verdict.isAccepted) return verdict;
    }
    return const CardVerdict.accepted();
  }
}
