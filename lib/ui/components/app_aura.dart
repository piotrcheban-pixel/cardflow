import 'package:material_ui/material_ui.dart';

import 'package:tezo/ui/theme/app_tokens.dart';

/// Мягкое акцентное свечение фона в шапке экрана (B3, ORCH3).
///
/// Два радиальных градиента низкой непрозрачности: основной акцент слева и
/// мятный второй акцент справа. Оформление темы-зависимое (в тёмной теме
/// свечение заметнее, но всё равно остаётся фоном), а непрозрачности
/// подобраны так, чтобы текст и границы поверх ауры сохраняли контраст AA.
///
/// Анимаций нет: виджет статичен, `MediaQuery.disableAnimations` на него не
/// влияет, постоянных таймеров он не создаёт. Ставится в `Positioned.fill`
/// (или `StackFit.expand`) — собственного размера у него нет, раскладку он не
/// меняет и указатель не перехватывает.
class AppHeaderAura extends StatelessWidget {
  /// Создаёт ауру.
  const AppHeaderAura({this.strength = 1, super.key});

  /// Множитель непрозрачности (0…1): компактные шапки просят тише.
  final double strength;

  /// Максимальная непрозрачность основного пятна в теме.
  static double primaryAlpha(ColorScheme scheme, {double strength = 1}) =>
      (scheme.brightness == Brightness.dark ? 0.20 : 0.12) *
      strength.clamp(0.0, 1.0);

  /// Максимальная непрозрачность мятного пятна в теме.
  static double secondaryAlpha(ColorScheme scheme, {double strength = 1}) =>
      (scheme.brightness == Brightness.dark ? 0.12 : 0.08) *
      strength.clamp(0.0, 1.0);

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final Color primary = AppColors.deckPrimary(scheme);
    final Color mint = AppColors.deckMintFill(scheme);
    return IgnorePointer(
      child: ExcludeSemantics(
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            DecoratedBox(
              key: const ValueKey<String>('app-header-aura-primary'),
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: const Alignment(-0.75, -1.15),
                  radius: 1.35,
                  colors: <Color>[
                    primary.withValues(
                      alpha: primaryAlpha(scheme, strength: strength),
                    ),
                    primary.withValues(alpha: 0),
                  ],
                ),
              ),
            ),
            DecoratedBox(
              key: const ValueKey<String>('app-header-aura-secondary'),
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: const Alignment(0.95, -1.3),
                  radius: 1.0,
                  colors: <Color>[
                    mint.withValues(
                      alpha: secondaryAlpha(scheme, strength: strength),
                    ),
                    mint.withValues(alpha: 0),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
