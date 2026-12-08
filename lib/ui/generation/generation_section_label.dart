import 'package:material_ui/material_ui.dart';

import 'package:tezo/ui/theme/app_tokens.dart';

/// Нумерованный заголовок секции формы генерации.
///
/// Единый стиль заголовка секции (аудит v4, V45): `titleLarge` (21) без
/// капса — как «Внешний вид» в настройках.
///
/// CF-08 (REDESIGN-16): заголовок и счётчик — элементы `Wrap`. Раньше `Row`
/// с `Expanded`-заголовком и нефлексибельным счётчиком оставлял заголовку
/// половину строки, и «1. Загрузка исходных материалов» резалось многоточием.
/// Теперь заголовок переносится по словам, а счётчик уходит на следующую
/// строку, если места не хватает.
class GenerationSectionLabel extends StatelessWidget {
  /// Создаёт заголовок.
  const GenerationSectionLabel({required this.label, this.trailing, super.key});

  /// Текст заголовка (нумерация — часть строки ARB).
  final String label;

  /// Счётчик справа (например, «Прикреплено файлов: 1»).
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    return Wrap(
      spacing: AppSpacing.xs,
      runSpacing: AppSpacing.xxs,
      crossAxisAlignment: WrapCrossAlignment.end,
      children: <Widget>[
        Text(label, style: theme.textTheme.titleLarge),
        if (trailing != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 2),
            child: Text(
              trailing!,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
      ],
    );
  }
}
