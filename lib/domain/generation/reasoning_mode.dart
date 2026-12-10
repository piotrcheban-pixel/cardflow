/// Режим рассуждения модели при генерации (S2-R3-1, шов после A6).
///
/// DeepSeek в OpenAI-совместимом протоколе включает Thinking Mode **по
/// умолчанию** (уровень `high`), и рассуждение оплачивается по цене ответа:
/// в живом прогоне 70,5 % счёта (S2-R3-plan §0.4). Рычаг R3-1 провалил гейт
/// A6 (карточки не лучше), поэтому прод-дефолт — снова `providerDefault`
/// (рассуждение включено); `disabled` остаётся явным выбором аккаунта.
///
/// Домен не зависит от Flutter; поле запроса `thinking` пишет только
/// OpenAI-совместимый адаптер — остальные протоколы параметр игнорируют.
library;

/// Режим рассуждения аккаунта/модели.
enum ReasoningMode {
  /// Поле в запрос не передаётся — поведение провайдера по умолчанию
  /// (у DeepSeek это Thinking Mode `high`).
  providerDefault('provider_default'),

  /// `{"thinking": {"type": "disabled"}}` в теле запроса.
  disabled('disabled'),

  /// Гибридный режим S3-A2: Thinking включён, но с низким усилием.
  ///
  /// Wire-имя — `low`: в JSON аккаунта `reasoning: "low"`. В теле запроса
  /// OpenAI-совместимого протокола — `thinking.enabled` + `reasoning_effort`.
  lowEffort('low');

  const ReasoningMode(this.wireName);

  /// Имя в JSON аккаунта (`generation.providers`) и в каталоге.
  final String wireName;

  /// true, если рассуждение выключено явно.
  bool get isDisabled => this == ReasoningMode.disabled;

  /// true, если включён гибридный режим с низким усилием (S3-A2).
  bool get isLowEffort => this == ReasoningMode.lowEffort;

  /// Режим по имени из JSON; неизвестное/отсутствующее значение — `null`
  /// («режим не задан», а не «по умолчанию»: подстановку делает каталог).
  static ReasoningMode? fromWire(Object? value) {
    if (value is! String) return null;
    for (final ReasoningMode mode in ReasoningMode.values) {
      if (mode.wireName == value) return mode;
    }
    return null;
  }

  @override
  String toString() => 'ReasoningMode($wireName)';
}
