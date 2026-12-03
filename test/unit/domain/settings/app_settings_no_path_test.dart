import 'package:flutter_test/flutter_test.dart';

import 'package:cardflow/domain/settings/app_settings.dart';

/// Cleanup: настройка «Путь генерации» удалена. Старый JSON обязан читаться
/// без ошибок и без скрытого переключения пути — приложение всегда работает
/// единственным P-путём.
void main() {
  test('toJson больше не содержит режим пути генерации', () {
    expect(
      AppSettings.defaults.toJson().containsKey('generation_path_mode'),
      isFalse,
      reason: 'переключатель путей — след старой архитектуры',
    );
    expect(
      AppSettings.defaults.toJson().containsKey('generation_pipeline_v3'),
      isFalse,
    );
  });

  test('старый JSON с режимом legacy читается как настройки по умолчанию', () {
    final Map<String, Object?> legacy = <String, Object?>{
      ...AppSettings.defaults.toJson(),
      'generation_path_mode': 'legacy',
      'generation_pipeline_v3': false,
    };
    expect(
      AppSettings.fromJson(legacy),
      AppSettings.defaults,
      reason:
          'старое значение не должно влиять на путь: P-путь единственный, '
          'неизвестные ключи игнорируются',
    );
  });
}
