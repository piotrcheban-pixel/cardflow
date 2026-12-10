import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:tezo/ui/theme/app_contrast.dart';
import 'package:tezo/ui/theme/app_theme.dart';
import 'package:tezo/ui/theme/app_tokens.dart';

/// Контраст палитры (SPEC A4.1, аудит A6): инвариант AA держит guard-тест.
///
/// Все пары «текст/фон» и «нетекст/фон», которые встречаются в интерфейсе,
/// проверяются одной формулой WCAG 2.1 из `app_contrast.dart`. Новая роль,
/// добавленная в палитру, обязана попасть сюда — иначе регрессию контраста
/// (как в A1/D15: 1,36:1) поймает только аудитор.
void main() {
  final List<({String name, ColorScheme scheme})> schemes =
      <({String name, ColorScheme scheme})>[
        (name: 'light', scheme: AppColors.lightScheme()),
        (name: 'dark', scheme: AppColors.darkScheme()),
      ];

  for (final ({String name, ColorScheme scheme}) entry in schemes) {
    group('контраст ${entry.name}', () {
      final ColorScheme scheme = entry.scheme;
      final Map<String, (Color, Color)> pairs = <String, (Color, Color)>{
        'onSurface/surface': (scheme.onSurface, scheme.surface),
        'onSurface/surfaceContainerLowest': (
          scheme.onSurface,
          scheme.surfaceContainerLowest,
        ),
        'onSurfaceVariant/surface': (scheme.onSurfaceVariant, scheme.surface),
        'onSurfaceVariant/surfaceContainerLowest': (
          scheme.onSurfaceVariant,
          scheme.surfaceContainerLowest,
        ),
        // ADR-095: тёмная тема — самостоятельная система со ступенями
        // поверхностей (#161C26 → #1E2530 → #232A36 → #2C3542 → #343E4D).
        // Текст обязан читаться на каждой ступени, а не только на холсте.
        'onSurface/surfaceContainerLow': (
          scheme.onSurface,
          scheme.surfaceContainerLow,
        ),
        'onSurface/surfaceContainer': (
          scheme.onSurface,
          scheme.surfaceContainer,
        ),
        'onSurface/surfaceContainerHigh': (
          scheme.onSurface,
          scheme.surfaceContainerHigh,
        ),
        'onSurface/surfaceContainerHighest': (
          scheme.onSurface,
          scheme.surfaceContainerHighest,
        ),
        'onSurfaceVariant/surfaceContainerLow': (
          scheme.onSurfaceVariant,
          scheme.surfaceContainerLow,
        ),
        'onSurfaceVariant/surfaceContainer': (
          scheme.onSurfaceVariant,
          scheme.surfaceContainer,
        ),
        'onSurfaceVariant/surfaceContainerHigh': (
          scheme.onSurfaceVariant,
          scheme.surfaceContainerHigh,
        ),
        'onSurfaceVariant/surfaceContainerHighest': (
          scheme.onSurfaceVariant,
          scheme.surfaceContainerHighest,
        ),
        'onPrimary/primary': (scheme.onPrimary, scheme.primary),
        'onSecondary/secondary': (scheme.onSecondary, scheme.secondary),
        'onTertiary/tertiary': (scheme.onTertiary, scheme.tertiary),
        'onError/error': (scheme.onError, scheme.error),
        'onErrorContainer/errorContainer': (
          scheme.onErrorContainer,
          scheme.errorContainer,
        ),
        'onTertiaryContainer/tertiaryContainer': (
          scheme.onTertiaryContainer,
          scheme.tertiaryContainer,
        ),
        'onPrimaryContainer/primaryContainer': (
          scheme.onPrimaryContainer,
          scheme.primaryContainer,
        ),
        'onSecondaryContainer/secondaryContainer': (
          scheme.onSecondaryContainer,
          scheme.secondaryContainer,
        ),
      };

      for (final MapEntry<String, (Color, Color)> pair in pairs.entries) {
        test(pair.key, () {
          final double ratio = contrastRatio(pair.value.$1, pair.value.$2);
          expect(
            ratio,
            greaterThanOrEqualTo(4.5),
            reason:
                '${entry.name}: ${pair.key} = ${ratio.toStringAsFixed(2)}:1',
          );
        });
      }

      // ADR-095: акцент обязан читаться на всех ступенях поверхностей —
      // и как текст, и как заливка. Четыре акцента (primary/secondary/
      // tertiary/error) × пять уровней (lowest…highest).
      test('акценты на пяти уровнях поверхностей: ≥ 4,5:1', () {
        final Map<String, Color> accents = <String, Color>{
          'primary': scheme.primary,
          'secondary': scheme.secondary,
          'tertiary': scheme.tertiary,
          'error': scheme.error,
        };
        final Map<String, Color> levels = <String, Color>{
          'surface': scheme.surface,
          'surfaceContainerLowest': scheme.surfaceContainerLowest,
          'surfaceContainerLow': scheme.surfaceContainerLow,
          'surfaceContainer': scheme.surfaceContainer,
          'surfaceContainerHigh': scheme.surfaceContainerHigh,
          'surfaceContainerHighest': scheme.surfaceContainerHighest,
        };
        for (final MapEntry<String, Color> accent in accents.entries) {
          for (final MapEntry<String, Color> level in levels.entries) {
            final double ratio = contrastRatio(accent.value, level.value);
            expect(
              ratio,
              greaterThanOrEqualTo(4.5),
              reason:
                  '${entry.name}: ${accent.key}/${level.key} = '
                  '${ratio.toStringAsFixed(2)}:1',
            );
          }
        }
      });

      // ADR-095: семантические заливки (оценки, статус «к повторению»,
      // обратная связь режимов проверки) — значения с обеих тем.
      test('семантические заливки: текст ≥ 4,5:1', () {
        final List<(String, Color, Color)> semantic = <(String, Color, Color)>[
          (
            'к повторению',
            AppColors.dueForeground(scheme),
            AppColors.dueBackground(scheme),
          ),
          (
            'всё повторено',
            AppColors.readyForeground(scheme),
            AppColors.readyBackground(scheme),
          ),
          (
            'верный ответ',
            AppColors.feedbackCorrectForeground(scheme),
            AppColors.feedbackCorrectBackground(scheme),
          ),
          (
            'почти верно',
            AppColors.feedbackAlmostForeground(scheme),
            AppColors.feedbackAlmostBackground(scheme),
          ),
          (
            'неверный ответ',
            AppColors.feedbackWrongForeground(scheme),
            AppColors.feedbackWrongBackground(scheme),
          ),
        ];
        for (final (String name, Color foreground, Color background)
            in semantic) {
          final double ratio = contrastRatio(foreground, background);
          expect(
            ratio,
            greaterThanOrEqualTo(4.5),
            reason: '${entry.name}: $name = ${ratio.toStringAsFixed(2)}:1',
          );
        }
      });

      // ADR-095: третий уровень текста (подписи легенды завершения) —
      // читается на холсте и на поверхности листа. Это его реальные фоны:
      // подписи не кладутся на поднятые контейнеры.
      test('третичный текст: ≥ 4,5:1 на холсте и поверхности', () {
        for (final (String name, Color background) in <(String, Color)>[
          ('surface', scheme.surface),
          ('surfaceContainerLowest', scheme.surfaceContainerLowest),
        ]) {
          expect(
            contrastRatio(AppColors.textTertiary(scheme), background),
            greaterThanOrEqualTo(4.5),
            reason: '${entry.name}: textTertiary/$name',
          );
        }
      });

      test('кнопки оценок: текст на фоне', () {
        final List<(String, Color, Color)> ratingPairs =
            <(String, Color, Color)>[
              (
                'again',
                AppColors.ratingAgainForeground(scheme),
                AppColors.ratingAgainBackground(scheme),
              ),
              (
                'hard',
                AppColors.ratingHardForeground(scheme),
                AppColors.ratingHardBackground(scheme),
              ),
              (
                'good',
                AppColors.ratingGoodForeground(scheme),
                AppColors.ratingGoodBackground(scheme),
              ),
              (
                'easy',
                AppColors.ratingEasyForeground(scheme),
                AppColors.ratingEasyBackground(scheme),
              ),
            ];
        for (final (String name, Color foreground, Color background)
            in ratingPairs) {
          expect(
            contrastRatio(foreground, background),
            greaterThanOrEqualTo(4.5),
            reason: '${entry.name}: оценка «$name»',
          );
        }
      });

      test('нетекстовые границы: ≥ 3:1', () {
        // ADR-095: границы полей/кнопок проверяются и на холсте, и на первой
        // ступени поверхности (карточка/диалог) — тёмная тема держит ≥ 3:1
        // на обеих.
        for (final (String name, Color background) in <(String, Color)>[
          ('surface', scheme.surface),
          ('surfaceContainerLowest', scheme.surfaceContainerLowest),
        ]) {
          expect(
            contrastRatio(scheme.outline, background),
            greaterThanOrEqualTo(3),
            reason:
                '${entry.name}: outline/$name = '
                '${contrastRatio(scheme.outline, background).toStringAsFixed(2)}:1',
          );
        }
        expect(
          contrastRatio(AppColors.controlBorder(scheme), scheme.surface),
          greaterThanOrEqualTo(3),
        );
      });

      // B2 (ORCH3): граница карточки — семантическая роль. В тёмной теме
      // тень не видна, поэтому сама граница обязана отделять карточку от
      // холста и от собственной поверхности (≥ 3:1, WCAG 2.1 AA 1.4.11).
      // Светлая тема — утверждённый макет: карточку отделяет тень, граница
      // остаётся прежним `outlineVariant` — здесь проверяется именно
      // неизменность роли, а не контраст.
      test('граница карточки: роль темы', () {
        final Color boundary = AppColors.cardBoundary(scheme);
        if (entry.name == 'dark') {
          for (final (String name, Color background) in <(String, Color)>[
            ('холст', AppColors.deckCanvas(scheme)),
            ('карточка', AppColors.deckSurface(scheme)),
          ]) {
            final double ratio = contrastRatio(boundary, background);
            expect(
              ratio,
              greaterThanOrEqualTo(3),
              reason:
                  'dark: cardBoundary/$name = '
                  '${ratio.toStringAsFixed(2)}:1',
            );
          }
        } else {
          expect(
            boundary,
            scheme.outlineVariant,
            reason: 'light: граница карточки не меняется (утверждённый макет)',
          );
          expect(
            contrastRatio(boundary, scheme.surface),
            greaterThanOrEqualTo(1.5),
            reason: 'light: граница видна хотя бы как тонкая линия',
          );
        }
      });

      // Баннер ошибки генерации (A1/D15): ссылка и текст на errorContainer.
      test('баннер ошибки: ссылка ≥ 4,5:1', () {
        expect(
          contrastRatio(scheme.onErrorContainer, scheme.errorContainer),
          greaterThanOrEqualTo(4.5),
        );
      });

      // Аудит v2 (A2): индикатор фокуса кнопок — рамка 2 px, ≥ 3:1.
      test('фокус кнопок: рамка ≥ 3:1 к поверхности', () {
        final ThemeData theme = entry.name == 'light'
            ? AppTheme.light()
            : AppTheme.dark();
        final List<ButtonStyle?> styles = <ButtonStyle?>[
          theme.filledButtonTheme.style,
          theme.textButtonTheme.style,
          theme.iconButtonTheme.style,
        ];
        for (final ButtonStyle? style in styles) {
          final BorderSide? side = style?.side?.resolve(<WidgetState>{
            WidgetState.focused,
          });
          expect(side, isNotNull, reason: '${entry.name}: нет рамки фокуса');
          expect(
            contrastRatio(side!.color, theme.colorScheme.surface),
            greaterThanOrEqualTo(3),
            reason: '${entry.name}: контраст рамки фокуса',
          );
        }
        final BorderSide? outlined = theme.outlinedButtonTheme.style?.side
            ?.resolve(<WidgetState>{WidgetState.focused});
        expect(outlined, isNotNull);
        expect(
          contrastRatio(outlined!.color, theme.colorScheme.surface),
          greaterThanOrEqualTo(3),
        );
      });
    });
  }

  // B2 (ORCH3): тонкие разделители и трек тёмной темы были невидимы на
  // карточке (1,2:1). WCAG 1.4.11 не требует 3:1 от декоративной линии —
  // 3:1 держат функциональные границы (outline/cardBoundary выше). Но линия
  // 1,2:1 — это «линии нет»: порог 1,8 фиксирует регрессию видимости.
  test('B2: тонкие разделители тёмной темы видны на поверхности', () {
    final ColorScheme dark = AppColors.darkScheme();
    final List<(String, Color, Color)> pairs = <(String, Color, Color)>[
      (
        'outlineVariant/surfaceContainerLowest',
        dark.outlineVariant,
        dark.surfaceContainerLowest,
      ),
      (
        'deckCardDivider/deckSurface',
        AppColors.deckCardDivider(dark),
        AppColors.deckSurface(dark),
      ),
      (
        'deckRowDivider/deckSurface',
        AppColors.deckRowDivider(dark),
        AppColors.deckSurface(dark),
      ),
      (
        'deckTrack/deckSurface',
        AppColors.deckTrack(dark),
        AppColors.deckSurface(dark),
      ),
    ];
    for (final (String name, Color line, Color background) in pairs) {
      final double ratio = contrastRatio(line, background);
      expect(
        ratio,
        greaterThanOrEqualTo(1.8),
        reason: 'dark: $name = ${ratio.toStringAsFixed(2)}:1',
      );
    }
    // Заливка прогресса по-прежнему читается на поднятом треке.
    expect(
      contrastRatio(AppColors.deckMintFill(dark), AppColors.deckTrack(dark)),
      greaterThanOrEqualTo(3),
      reason: 'dark: прогресс/трек',
    );
  });

  // B2 (ORCH3): хардкод цвета в виджетах — источник расхождений светлой и
  // тёмной темы. Палитра живёт в `lib/ui/theme/app_tokens.dart`; `Colors.*`
  // вне токенов допустим только прозрачный (`Colors.transparent`).
  test('B2: в lib/ui нет хардкода цветов вне палитры токенов', () {
    final Directory ui = Directory('lib/ui');
    expect(ui.existsSync(), isTrue, reason: 'запуск из корня пакета');
    final RegExp hardcoded = RegExp(
      r'Color\(0x[0-9A-Fa-f]{6,8}\)|Colors\.(?:white|black|grey|red|blue|green|yellow|orange|purple|pink)\b',
    );
    final List<String> offenders = <String>[];
    for (final FileSystemEntity entity in ui.listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final String path = entity.path.replaceAll('\\', '/');
      if (path.endsWith('theme/app_tokens.dart')) continue;
      final List<String> lines = entity.readAsLinesSync();
      for (int i = 0; i < lines.length; i++) {
        if (hardcoded.hasMatch(lines[i])) {
          offenders.add('$path:${i + 1}');
        }
      }
    }
    expect(
      offenders,
      isEmpty,
      reason:
          'B2: цвет — только через AppColors/ColorScheme, а не литералом: '
          '${offenders.join(', ')}',
    );
  });
}
