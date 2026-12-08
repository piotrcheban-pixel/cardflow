import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:tezo/ui/theme/app_theme.dart';
import 'package:tezo/ui/theme/app_tokens.dart';

/// ADR-086: никакого бежевого/кремового/бумажного фона.
///
/// Светлая тема — чистый белый, тёмная — почти чёрный нейтральный.
void main() {
  final ColorScheme light = AppColors.lightScheme();
  final ColorScheme dark = AppColors.darkScheme();

  test('светлая тема: белый scaffold и белый холст колод', () {
    expect(AppTheme.light().scaffoldBackgroundColor, const Color(0xFFFFFFFF));
    expect(AppColors.lightSurface, const Color(0xFFFFFFFF));
    expect(AppColors.deckCanvas(light), const Color(0xFFFFFFFF));
    expect(AppColors.deckSurface(light), const Color(0xFFFFFFFF));
  });

  test('холст не тёплый: каналы нейтральные', () {
    final Color canvas = AppColors.deckCanvas(light);
    expect((canvas.r - canvas.b).abs(), lessThan(0.01));
    final Color track = AppColors.deckTrack(light);
    expect((track.r - track.b).abs(), lessThan(0.03));
  });

  test('тёмная тема: почти чёрный нейтральный холст', () {
    final Color canvas = AppColors.deckCanvas(dark);
    expect(canvas.computeLuminance(), lessThan(0.02));
    expect((canvas.r - canvas.b).abs(), lessThan(0.04));
  });
}
