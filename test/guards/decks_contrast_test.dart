import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:tezo/ui/theme/app_contrast.dart';
import 'package:tezo/ui/theme/app_theme.dart';
import 'package:tezo/ui/theme/app_tokens.dart';
import 'package:tezo/ui/theme/app_typography.dart';

/// REDESIGN-04 (ADR-077): палитра и типографика главной страницы.
///
/// Локальные токены `AppColors.deck*` — утверждённые значения макета Deck First
/// (`Redesign/screens/decks/FINAL_DESIGN.md` §3). Guard фиксирует:
/// * точные значения палитры (светлая пара из макета, тёмная — производная);
/// * контраст текстовых пар ≥ 4,5 : 1, графики ≥ 3 : 1;
/// * типографические токены (размер/кегль/семейство), включая минимум 12 px
///   для содержательных подписей (решение Q5) и Manrope только для заголовков.
void main() {
  final ColorScheme light = AppColors.lightScheme();
  final ColorScheme dark = AppColors.darkScheme();

  group('палитра главной: светлая', () {
    test('значения нейтральной палитры', () {
      expect(AppColors.deckCanvas(light), const Color(0xFFFFFFFF));
      expect(AppColors.deckSurface(light), const Color(0xFFFFFFFF));
      expect(AppColors.deckPrimary(light), const Color(0xFF315DEB));
      expect(AppColors.deckOnPrimary(light), const Color(0xFFFFFFFF));
      expect(AppColors.deckPrimaryTint(light), const Color(0xFFF1F4FE));
      expect(AppColors.deckMintSurface(light), const Color(0xFFE7F7F0));
      expect(AppColors.deckMintText(light), const Color(0xFF0C7057));
      expect(AppColors.deckMintFill(light), const Color(0xFF0F8A6B));
      expect(AppColors.deckTrack(light), const Color(0xFFE7E9EE));
      expect(AppColors.deckTextPrimary(light), const Color(0xFF252A35));
      expect(AppColors.deckTextSecondary(light), const Color(0xFF646B78));
    });

    test('контраст текста ≥ 4,5 : 1', () {
      final List<(String, Color, Color)> pairs = <(String, Color, Color)>[
        (
          'textPrimary/canvas',
          AppColors.deckTextPrimary(light),
          AppColors.deckCanvas(light),
        ),
        (
          'textSecondary/canvas',
          AppColors.deckTextSecondary(light),
          AppColors.deckCanvas(light),
        ),
        (
          'textSecondary/surface',
          AppColors.deckTextSecondary(light),
          AppColors.deckSurface(light),
        ),
        (
          'textSecondary/tint',
          AppColors.deckTextSecondary(light),
          AppColors.deckPrimaryTint(light),
        ),
        (
          'primary/surface',
          AppColors.deckPrimary(light),
          AppColors.deckSurface(light),
        ),
        (
          'onPrimary/primary',
          AppColors.deckOnPrimary(light),
          AppColors.deckPrimary(light),
        ),
        (
          'primary/tint',
          AppColors.deckPrimary(light),
          AppColors.deckPrimaryTint(light),
        ),
        (
          'mintText/mintSurface',
          AppColors.deckMintText(light),
          AppColors.deckMintSurface(light),
        ),
        (
          'textPrimary/tint',
          AppColors.deckTextPrimary(light),
          AppColors.deckPrimaryTint(light),
        ),
      ];
      for (final (String name, Color fg, Color bg) in pairs) {
        expect(
          contrastRatio(fg, bg),
          greaterThanOrEqualTo(4.5),
          reason: 'light: $name = ${contrastRatio(fg, bg).toStringAsFixed(2)}',
        );
      }
    });

    test('прогресс ≥ 3 : 1 к треку', () {
      expect(
        contrastRatio(
          AppColors.deckMintFill(light),
          AppColors.deckTrack(light),
        ),
        greaterThanOrEqualTo(3),
      );
    });

    // ADR-095: светлая пара главной не меняется — те же три остановки,
    // тот же тинт акцента 1,2 % поверх белого.
    test('градиент холста: светлая пара прежняя (alpha 1,2 %)', () {
      final List<Color> stops = AppColors.deckCanvasGradient(light);
      expect(stops, hasLength(3));
      expect(stops[0], const Color(0xFFFFFFFF));
      expect(stops[1], const Color(0xFFFFFFFF));
      // `#315DEB` @1,2 % поверх белого: 252,5 / 253,1 / 254,8 из 255.
      expect(stops[2].r * 255, closeTo(252.5, 1.0));
      expect(stops[2].g * 255, closeTo(253.1, 1.0));
      expect(stops[2].b * 255, closeTo(254.8, 1.0));
      for (final Color stop in stops) {
        expect(stop.a, 1, reason: 'остановки градиента непрозрачны');
      }
    });
  });

  group('палитра главной: тёмная (самостоятельная, ADR-095)', () {
    // Зеркало светлого блока: каждое значение тёмной пары зафиксировано
    // точным hex. Это защищает премиальную палитру от «дрейфа» и делает
    // diff тёмной темы проверяемым по числам, а не только по скриншотам.
    test('значения тёмной палитры', () {
      expect(AppColors.deckCanvas(dark), const Color(0xFF0A0D13));
      expect(AppColors.deckSurface(dark), const Color(0xFF161C26));
      expect(AppColors.deckPrimary(dark), const Color(0xFF8AB0FF));
      expect(AppColors.deckOnPrimary(dark), const Color(0xFF081430));
      expect(AppColors.deckPrimaryTint(dark), const Color(0xFF17233A));
      expect(AppColors.deckPrimaryTintPressed(dark), const Color(0xFF1E2C46));
      expect(AppColors.deckPrimaryDisabled(dark), const Color(0xFF232A36));
      expect(AppColors.deckMintSurface(dark), const Color(0xFF0F4A3C));
      expect(AppColors.deckMintText(dark), const Color(0xFF8FE6C8));
      expect(AppColors.deckMintFill(dark), const Color(0xFF4FC7A1));
      // B2 (ORCH3): тёмные тонкие разделители/трек подняты
      // `#262E3A → #3F4B5C` — на карточке `#161C26` было 1,2:1, стало 1,9:1.
      // Светлая пара ниже не меняется.
      expect(AppColors.deckTrack(dark), const Color(0xFF3F4B5C));
      expect(AppColors.deckCardDivider(dark), const Color(0xFF3F4B5C));
      expect(AppColors.deckRowDivider(dark), const Color(0xFF3F4B5C));
      expect(AppColors.deckTextPrimary(dark), const Color(0xFFECF0F7));
      expect(AppColors.deckTextSecondary(dark), const Color(0xFFB3BDCD));
      expect(AppColors.deckCardPressed(dark), const Color(0xFF1B222D));
    });

    test('градиент холста: canvas → canvas → #141A26, непрозрачный', () {
      final List<Color> stops = AppColors.deckCanvasGradient(dark);
      expect(stops, hasLength(3));
      expect(stops[0], const Color(0xFF0A0D13));
      expect(stops[1], const Color(0xFF0A0D13));
      expect(stops[2], const Color(0xFF141A26));
      for (final Color stop in stops) {
        expect(stop.a, 1, reason: 'тёмный градиент не полупрозрачный');
      }
      // Низ экрана не осветляется: третья ступень — ровно +1 ступень холста.
      expect(contrastRatio(stops[2], stops[0]), lessThan(1.2));
    });

    test('контраст текста ≥ 4,5 : 1', () {
      final List<(String, Color, Color)> pairs = <(String, Color, Color)>[
        (
          'textPrimary/canvas',
          AppColors.deckTextPrimary(dark),
          AppColors.deckCanvas(dark),
        ),
        (
          'textSecondary/surface',
          AppColors.deckTextSecondary(dark),
          AppColors.deckSurface(dark),
        ),
        (
          'textSecondary/canvas',
          AppColors.deckTextSecondary(dark),
          AppColors.deckCanvas(dark),
        ),
        (
          'textSecondary/tint',
          AppColors.deckTextSecondary(dark),
          AppColors.deckPrimaryTint(dark),
        ),
        (
          'textSecondary/tintPressed',
          AppColors.deckTextSecondary(dark),
          AppColors.deckPrimaryTintPressed(dark),
        ),
        (
          'primary/canvas',
          AppColors.deckPrimary(dark),
          AppColors.deckCanvas(dark),
        ),
        (
          'primary/surface',
          AppColors.deckPrimary(dark),
          AppColors.deckSurface(dark),
        ),
        (
          'primary/tint',
          AppColors.deckPrimary(dark),
          AppColors.deckPrimaryTint(dark),
        ),
        (
          'onPrimary/primary',
          AppColors.deckOnPrimary(dark),
          AppColors.deckPrimary(dark),
        ),
        (
          'textPrimary/tint',
          AppColors.deckTextPrimary(dark),
          AppColors.deckPrimaryTint(dark),
        ),
        (
          'textPrimary/cardPressed',
          AppColors.deckTextPrimary(dark),
          AppColors.deckCardPressed(dark),
        ),
        (
          'mintText/mintSurface',
          AppColors.deckMintText(dark),
          AppColors.deckMintSurface(dark),
        ),
      ];
      for (final (String name, Color fg, Color bg) in pairs) {
        expect(
          contrastRatio(fg, bg),
          greaterThanOrEqualTo(4.5),
          reason: 'dark: $name = ${contrastRatio(fg, bg).toStringAsFixed(2)}',
        );
      }
    });

    test('прогресс ≥ 3 : 1 к треку и к поверхности', () {
      expect(
        contrastRatio(AppColors.deckMintFill(dark), AppColors.deckTrack(dark)),
        greaterThanOrEqualTo(3),
      );
      expect(
        contrastRatio(
          AppColors.deckMintFill(dark),
          AppColors.deckSurface(dark),
        ),
        greaterThanOrEqualTo(3),
      );
    });
  });

  testWidgets('типографика: Manrope для заголовков/цифр, Inter для текста', (
    WidgetTester tester,
  ) async {
    late TextStyle title;
    late TextStyle deckName;
    late TextStyle metric;
    late TextStyle caps;
    late TextStyle section;
    late TextStyle body;
    late TextStyle button;
    late TextStyle badge;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Builder(
          builder: (BuildContext context) {
            title = AppTypography.deckScreenTitle(context);
            deckName = AppTypography.deckTitle(context);
            metric = AppTypography.deckMetric(context);
            caps = AppTypography.deckLabelCaps(context);
            section = AppTypography.deckLabelSection(context);
            body = AppTypography.deckBodyMd(context);
            button = AppTypography.deckButtonLg(context);
            badge = AppTypography.deckBadgeLabel(context);
            return const SizedBox.shrink();
          },
        ),
      ),
    );

    expect(title.fontFamily, 'Manrope');
    expect(title.fontSize, 24);
    expect(title.height! * title.fontSize!, closeTo(30, 0.01));
    expect(title.fontWeight, FontWeight.w700);

    expect(deckName.fontFamily, 'Manrope');
    expect(deckName.fontSize, 19);
    expect(deckName.height! * deckName.fontSize!, closeTo(24, 0.01));

    expect(metric.fontFamily, 'Manrope');
    expect(metric.fontSize, 18);
    expect(metric.height! * metric.fontSize!, closeTo(22, 0.01));

    expect(caps.fontFamily, 'Inter');
    expect(
      caps.fontSize,
      12,
      reason: 'Q5: содержательные подписи не мельче 12',
    );
    expect(section.fontFamily, 'Inter');
    expect(section.fontSize, 12);
    expect(badge.fontSize, 12);
    expect(body.fontFamily, 'Inter');
    expect(body.fontSize, 13);
    expect(button.fontFamily, 'Inter');
    expect(button.fontSize, 15);
    expect(button.fontWeight, FontWeight.w600);
  });

  testWidgets('типографика: шрифт дислексии перекрывает Manrope', (
    WidgetTester tester,
  ) async {
    late TextStyle title;
    late TextStyle body;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(dyslexiaFont: true),
        home: Builder(
          builder: (BuildContext context) {
            title = AppTypography.deckScreenTitle(context);
            body = AppTypography.deckBodyMd(context);
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    expect(title.fontFamily, AppTheme.dyslexiaFontFamily);
    expect(body.fontFamily, AppTheme.dyslexiaFontFamily);
  });
}
