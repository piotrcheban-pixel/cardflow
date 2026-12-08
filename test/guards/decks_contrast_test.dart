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
  });

  group('палитра главной: тёмная (производная)', () {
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
          'primary/canvas',
          AppColors.deckPrimary(dark),
          AppColors.deckCanvas(dark),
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

    test('прогресс ≥ 3 : 1 к треку', () {
      expect(
        contrastRatio(AppColors.deckMintFill(dark), AppColors.deckTrack(dark)),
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
