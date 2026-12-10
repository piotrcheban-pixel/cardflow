import 'package:material_ui/material_ui.dart';

import 'package:tezo/domain/decks/deck_query.dart';
import 'package:tezo/ui/components/app_filter_chip.dart';
import 'package:tezo/ui/theme/app_tokens.dart';

/// Один фильтр главной: значение, подпись и счётчик колод.
class DeckFilterItem {
  /// Создаёт элемент.
  const DeckFilterItem({
    required this.filter,
    required this.label,
    required this.count,
  });

  /// Значение доменного фильтра.
  final DeckFilter filter;

  /// Подпись.
  final String label;

  /// Сколько колод попадает под фильтр.
  final int count;
}

/// Полоса фильтров главной: чипы переносятся, каждый виден целиком.
///
/// История решения (ADR-091). REDESIGN-26 сделал полосу **горизонтально
/// прокручиваемой**: «чипы никогда не переносятся». На телефоне это означало,
/// что правый чип с круглым счётчиком («Срок наступил 2») уходит за край
/// экрана: на 320 px его текст занимал 347…444, то есть полностью вне вьюпорта,
/// а подсказка-шеврон накрывала обрезанный чип. Владелец сообщил об этом как о
/// дефекте: «число справа обрезается краем элемента или экрана».
///
/// Поэтому прокрутка убрана в пользу `Wrap`: чипы занимают столько строк,
/// сколько нужно, перенос происходит между чипами (не внутри), и ни подпись,
/// ни счётчик не могут оказаться за границей экрана. Это же поведение было в
/// ADR-045/REDESIGN-05 («chips by content, Wrap, естественный перенос»),
/// REDESIGN-26 его отменил, ADR-091 возвращает.
///
/// Один чип шире экрана не бывает: подпись внутри [AppFilterChip] гибкая
/// (`Flexible` + `ellipsis`), бейдж счётчика не сжимается (REDESIGN-27).
class DeckFilterStrip extends StatelessWidget {
  /// Создаёт полосу фильтров.
  const DeckFilterStrip({
    required this.items,
    required this.selected,
    required this.onSelected,
    this.semanticsLabel,
    super.key,
  });

  /// Чипы в порядке «Все / Новые / В процессе / Срок наступил».
  final List<DeckFilterItem> items;

  /// Выбранный фильтр.
  final DeckFilter selected;

  /// Выбор фильтра.
  final ValueChanged<DeckFilter> onSelected;

  /// Семантическая подпись полосы.
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: semanticsLabel,
      container: true,
      child: Wrap(
        key: const ValueKey<String>('decks-filter-strip'),
        alignment: WrapAlignment.start,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: AppSpacing.xs,
        runSpacing: AppSpacing.xxs,
        children: <Widget>[
          for (final DeckFilterItem item in items)
            AppFilterChip(
              key: ValueKey<String>('decks-filter-${item.filter.name}'),
              label: item.label,
              count: item.count,
              selected: item.filter == selected,
              onPressed: () => onSelected(item.filter),
            ),
        ],
      ),
    );
  }
}
