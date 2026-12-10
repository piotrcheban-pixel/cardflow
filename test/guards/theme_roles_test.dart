import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:tezo/ui/theme/app_contrast.dart';
import 'package:tezo/ui/theme/app_theme.dart';
import 'package:tezo/ui/theme/app_tokens.dart';

/// ADR-095: тёмная тема — самостоятельная система, светлая не меняется.
///
/// Guard фиксирует три вещи, которые нельзя проверить «на глаз» в каждом
/// ревью:
/// 1. **Лестница поверхностей** тёмной темы строго возрастает по яркости:
///    `surfaceDim` → `surface` (холст) → `surfaceContainerLowest` → `-Low` →
///    `-Container` → `surfaceBright` → `-High` → `-Highest`. Поверхности
///    различимы как ступени, а не сливаются в один серый.
/// 2. **Точные значения** тёмной палитры и производных (тени, скрим,
///    подсказки полей) — палитра премиальная, её нельзя «поправить на глаз».
/// 3. **Неизменность светлой схемы** — все роли светлой темы запинены
///    точными hex: любая правка светлой палитры валит guard.
///
/// Замечание о `surfaceBright`: палитра ADR-095 задаёт его `#28303D` — это
/// тон третьей ступени (surface-3). Он выше `surfaceContainer`, но ниже
/// `surfaceContainerHigh`/`Highest`: буквальная лестница
/// `dim < canvas < low < container < high < highest < bright` с этими
/// значениями невыполнима, и это осознанно — `surfaceBright` в M3 роль
/// «поднятая панель/блик», а не «самый светлый контейнер». Guard проверяет
/// фактическую лестницу и отдельно — что bright светлее холста.
void main() {
  final ColorScheme dark = AppColors.darkScheme();
  final ColorScheme light = AppColors.lightScheme();

  group('тёмные роли: точные значения (ADR-095)', () {
    test('поверхности и контуры', () {
      expect(dark.surface, const Color(0xFF0A0D13));
      expect(dark.surfaceDim, const Color(0xFF06090D));
      expect(dark.surfaceBright, const Color(0xFF28303D));
      expect(dark.surfaceContainerLowest, const Color(0xFF161C26));
      expect(dark.surfaceContainerLow, const Color(0xFF1E2530));
      expect(dark.surfaceContainer, const Color(0xFF232A36));
      expect(dark.surfaceContainerHigh, const Color(0xFF2C3542));
      expect(dark.surfaceContainerHighest, const Color(0xFF343E4D));
      expect(dark.onSurface, const Color(0xFFECF0F7));
      expect(dark.onSurfaceVariant, const Color(0xFFB3BDCD));
      expect(dark.outline, const Color(0xFF6E7A91));
      // B2 (ORCH3): `outlineVariant` тёмной темы поднят `#262E3A → #3F4B5C`:
      // при 1,2:1 тонкие рамки и разделители на карточке не читались.
      // Светлая пара и `outline` не меняются.
      expect(dark.outlineVariant, const Color(0xFF3F4B5C));
      expect(dark.inverseSurface, const Color(0xFFECF0F7));
      expect(dark.onInverseSurface, const Color(0xFF0C1119));
      expect(dark.surfaceTint, const Color(0xFF8AB0FF));
    });

    test('акценты и семантика', () {
      expect(dark.primary, const Color(0xFF8AB0FF));
      expect(dark.onPrimary, const Color(0xFF081430));
      expect(dark.primaryContainer, const Color(0xFF182B5C));
      expect(dark.onPrimaryContainer, const Color(0xFFDCE6FF));
      expect(dark.secondary, const Color(0xFF4FC7A1));
      expect(dark.onSecondary, const Color(0xFF04231B));
      expect(dark.secondaryContainer, const Color(0xFF0F4A3C));
      expect(dark.onSecondaryContainer, const Color(0xFF8FE6C8));
      expect(dark.tertiary, const Color(0xFFE7B45A));
      expect(dark.tertiaryContainer, const Color(0xFF5A3F00));
      expect(dark.onTertiaryContainer, const Color(0xFFFFE0A6));
      expect(dark.error, const Color(0xFFFF8A80));
      expect(dark.onError, const Color(0xFF2B0605));
      expect(dark.errorContainer, const Color(0xFF7A2620));
      expect(dark.onErrorContainer, const Color(0xFFFFD4CE));
    });
  });

  group('тёмная лестница поверхностей: строго по яркости', () {
    final List<({String name, Color color})> ladder =
        <({String name, Color color})>[
          (name: 'surfaceDim', color: dark.surfaceDim),
          (name: 'surface (canvas)', color: dark.surface),
          (name: 'surfaceContainerLowest', color: dark.surfaceContainerLowest),
          (name: 'surfaceContainerLow', color: dark.surfaceContainerLow),
          (name: 'surfaceContainer', color: dark.surfaceContainer),
          (name: 'surfaceBright', color: dark.surfaceBright),
          (name: 'surfaceContainerHigh', color: dark.surfaceContainerHigh),
          (
            name: 'surfaceContainerHighest',
            color: dark.surfaceContainerHighest,
          ),
        ];

    test('каждая следующая ступень светлее предыдущей', () {
      for (var index = 1; index < ladder.length; index++) {
        final double previous = relativeLuminance(ladder[index - 1].color);
        final double current = relativeLuminance(ladder[index].color);
        expect(
          current,
          greaterThan(previous),
          reason:
              '${ladder[index].name} должен быть светлее '
              '${ladder[index - 1].name}',
        );
      }
    });

    test('холст темнее любой поверхности, bright светлее холста', () {
      expect(
        relativeLuminance(dark.surface),
        lessThan(relativeLuminance(dark.surfaceContainerLowest)),
      );
      expect(
        relativeLuminance(dark.surfaceBright),
        greaterThan(relativeLuminance(dark.surface)),
      );
    });

    test('поверхности различимы: соседние ступени дают ≥ 1,03:1', () {
      // Разница 1,03 — нижняя граница «видно на OLED/IPS». Если ступени
      // сжать, карточки на тёмном фоне сливаются в одно полотно.
      // `surfaceDim` — не ступень карточки, а «утопленный» фон (разница с
      // холстом 1,026): он намеренно почти сливается с canvas, поэтому
      // проверка ступеней начинается с первой поверхности.
      for (var index = 2; index < ladder.length; index++) {
        final double ratio = contrastRatio(
          ladder[index - 1].color,
          ladder[index].color,
        );
        expect(
          ratio,
          greaterThanOrEqualTo(1.03),
          reason:
              '${ladder[index - 1].name} → ${ladder[index].name} '
              '= ${ratio.toStringAsFixed(3)}:1',
        );
      }
    });
  });

  group('тёмные производные темы (ADR-095)', () {
    test('AppShadows: тени карточки непустые и затемняют', () {
      final List<BoxShadow> shadows = AppShadows.card(Brightness.dark);
      expect(shadows, hasLength(2));
      expect(shadows[0].blurRadius, 3);
      expect(shadows[0].offset, const Offset(0, 1));
      expect(shadows[1].blurRadius, 32);
      expect(shadows[1].offset, const Offset(0, 12));
      for (final BoxShadow shadow in shadows) {
        expect(shadow.color.r, 0);
        expect(shadow.color.g, 0);
        expect(shadow.color.b, 0);
        expect(shadow.color.a, closeTo(0.45, 0.01));
      }
    });

    test('modalBarrier: чёрный scrim 62 %, а не светлый inverseSurface', () {
      final ThemeData theme = AppTheme.dark();
      final Color? barrier = theme.bottomSheetTheme.modalBarrierColor;
      expect(barrier, isNotNull);
      expect(barrier!.a, closeTo(0.62, 0.001));
      expect(barrier.r, closeTo(theme.colorScheme.scrim.r, 0.001));
      expect(barrier.g, closeTo(theme.colorScheme.scrim.g, 0.001));
      expect(barrier.b, closeTo(theme.colorScheme.scrim.b, 0.001));
    });

    test('подсказки полей: onSurfaceVariant, не outline', () {
      final ThemeData theme = AppTheme.dark();
      final InputDecorationThemeData input = theme.inputDecorationTheme;
      expect(input.hintStyle?.color, theme.colorScheme.onSurfaceVariant);
      expect(input.helperStyle?.color, theme.colorScheme.onSurfaceVariant);
      expect(input.prefixIconColor, theme.colorScheme.onSurfaceVariant);
      expect(input.suffixIconColor, theme.colorScheme.onSurfaceVariant);
    });
  });

  group('светлая тема: значения не изменились', () {
    test('роли ColorScheme запинены hex', () {
      expect(light.surface, const Color(0xFFFFFFFF));
      expect(light.surfaceDim, const Color(0xFFD9DDE3));
      expect(light.surfaceBright, const Color(0xFFFFFFFF));
      expect(light.surfaceContainerLowest, const Color(0xFFFFFFFF));
      expect(light.surfaceContainerLow, const Color(0xFFF0F2F5));
      expect(light.surfaceContainer, const Color(0xFFE9EBEF));
      expect(light.surfaceContainerHigh, const Color(0xFFE1E4E9));
      expect(light.surfaceContainerHighest, const Color(0xFFD8DCE2));
      expect(light.onSurface, const Color(0xFF14181F));
      expect(light.onSurfaceVariant, const Color(0xFF4A5260));
      expect(light.outline, const Color(0xFF6E7683));
      expect(light.outlineVariant, const Color(0xFFCDD2DA));
      expect(light.inverseSurface, const Color(0xFF242A33));
      expect(light.onInverseSurface, const Color(0xFFF0F2F6));
      expect(light.primary, const Color(0xFF1E4FD8));
      expect(light.onPrimary, const Color(0xFFFFFFFF));
      expect(light.primaryContainer, const Color(0xFFD8E2FF));
      expect(light.onPrimaryContainer, const Color(0xFF0B2A78));
      expect(light.primaryFixed, const Color(0xFFDCE6FF));
      expect(light.primaryFixedDim, const Color(0xFFB3C6FF));
      expect(light.onPrimaryFixed, const Color(0xFF001849));
      expect(light.secondary, const Color(0xFF0F6B5C));
      expect(light.onSecondary, const Color(0xFFFFFFFF));
      expect(light.secondaryContainer, const Color(0xFFC9EFE6));
      expect(light.onSecondaryContainer, const Color(0xFF063E36));
      expect(light.secondaryFixed, const Color(0xFF9FF2DF));
      expect(light.onSecondaryFixed, const Color(0xFF00201A));
      expect(light.tertiary, const Color(0xFF8A5300));
      expect(light.onTertiary, const Color(0xFFFFFFFF));
      expect(light.tertiaryContainer, const Color(0xFFFFDF9E));
      expect(light.onTertiaryContainer, const Color(0xFF2B1700));
      expect(light.tertiaryFixed, const Color(0xFFFFE9C2));
      expect(light.onTertiaryFixed, const Color(0xFF2B1700));
      expect(light.error, const Color(0xFFB3261E));
      expect(light.onError, const Color(0xFFFFFFFF));
      expect(light.errorContainer, const Color(0xFFF9DEDC));
      expect(light.onErrorContainer, const Color(0xFF410E0B));
      expect(light.inversePrimary, const Color(0xFF9DB7FF));
      expect(light.surfaceTint, const Color(0xFF1E4FD8));
    });

    test('светлые deck*-токены не изменились', () {
      expect(AppColors.deckCanvas(light), const Color(0xFFFFFFFF));
      expect(AppColors.deckSurface(light), const Color(0xFFFFFFFF));
      expect(AppColors.deckPrimary(light), const Color(0xFF315DEB));
      expect(AppColors.deckOnPrimary(light), const Color(0xFFFFFFFF));
      expect(AppColors.deckPrimaryTint(light), const Color(0xFFF1F4FE));
      expect(AppColors.deckPrimaryTintPressed(light), const Color(0xFFE4E9FD));
      expect(AppColors.deckPrimaryDisabled(light), const Color(0xFFC7D3F8));
      expect(AppColors.deckMintSurface(light), const Color(0xFFE7F7F0));
      expect(AppColors.deckMintText(light), const Color(0xFF0C7057));
      expect(AppColors.deckMintFill(light), const Color(0xFF0F8A6B));
      expect(AppColors.deckTrack(light), const Color(0xFFE7E9EE));
      expect(AppColors.deckCardDivider(light), const Color(0xFFEDEFF3));
      expect(AppColors.deckRowDivider(light), const Color(0xFFE4E5EB));
      expect(AppColors.deckTextPrimary(light), const Color(0xFF252A35));
      expect(AppColors.deckTextSecondary(light), const Color(0xFF646B78));
      expect(AppColors.deckCardPressed(light), const Color(0xFFF4F6F9));
    });

    test('светлые производные: тени, барьер, подсказки полей', () {
      final List<BoxShadow> shadows = AppShadows.card(Brightness.light);
      expect(shadows, hasLength(2));
      expect(shadows[0].blurRadius, 4);
      expect(shadows[0].offset, const Offset(0, 1));
      expect(shadows[0].color.a, closeTo(0.05, 0.001));
      expect(shadows[0].color.r, closeTo(AppColors.shadow.r, 0.001));
      expect(shadows[1].blurRadius, 18);
      expect(shadows[1].offset, const Offset(0, 6));
      expect(shadows[1].color.a, closeTo(0.06, 0.001));

      final ThemeData theme = AppTheme.light();
      final Color? barrier = theme.bottomSheetTheme.modalBarrierColor;
      expect(barrier, isNotNull);
      expect(barrier!.a, closeTo(0.45, 0.001));
      expect(barrier.r, closeTo(theme.colorScheme.inverseSurface.r, 0.001));

      final InputDecorationThemeData input = theme.inputDecorationTheme;
      expect(input.hintStyle?.color, light.outline);
      expect(input.helperStyle?.color, light.outline);
      expect(input.prefixIconColor, light.outline);
    });

    test('светлый градиент главной не поменял формулу', () {
      final List<Color> stops = AppColors.deckCanvasGradient(light);
      expect(stops, hasLength(3));
      expect(stops[0], light.surface);
      expect(stops[1], light.surface);
      expect(stops[2].r * 255, closeTo(252.5, 1.0));
      expect(stops[2].g * 255, closeTo(253.1, 1.0));
      expect(stops[2].b * 255, closeTo(254.8, 1.0));
    });
  });
}
