import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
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

/// Одна горизонтальная строка фильтров главной (REDESIGN-26).
///
/// Чипы никогда не переносятся: при нехватке ширины строка прокручивается.
/// Работают touch, мышь (вертикальное колесо), клавиатура (←/→), Tab/Enter/Space
/// на самих чипах; выбранный чип сохраняется, прокрутка при выборе не сбрасывается.
class DeckFilterStrip extends StatefulWidget {
  /// Создаёт строку фильтров.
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
  State<DeckFilterStrip> createState() => _DeckFilterStripState();
}

class _DeckFilterStripState extends State<DeckFilterStrip> {
  final ScrollController _controller = ScrollController();
  final FocusNode _focusNode = FocusNode(debugLabel: 'deck-filter-strip');
  bool _postFrameScheduled = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  bool get _canScrollMore =>
      _controller.hasClients &&
      _controller.position.maxScrollExtent > 1 &&
      _controller.offset < _controller.position.maxScrollExtent - 1;

  void _scrollBy(double delta) {
    if (!_controller.hasClients) return;
    final double next = (_controller.offset + delta).clamp(
      0.0,
      _controller.position.maxScrollExtent,
    );
    _controller.jumpTo(next);
  }

  void _onPointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    final double delta = event.scrollDelta.dy + event.scrollDelta.dx;
    if (delta == 0) return;
    // Регистрируемся в resolver: иначе вертикальное колесо одновременно
    // прокручивает страницу, и полоса фильтров уезжает из вьюпорта.
    GestureBinding.instance.pointerSignalResolver.register(
      event,
      (_) => _scrollBy(delta),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final Widget row = SingleChildScrollView(
      key: const ValueKey<String>('decks-filter-strip'),
      controller: _controller,
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.only(right: AppSpacing.xl),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          for (int index = 0; index < widget.items.length; index++) ...<Widget>[
            if (index > 0) const SizedBox(width: AppSpacing.xs),
            AppFilterChip(
              key: ValueKey<String>(
                'decks-filter-${widget.items[index].filter.name}',
              ),
              label: widget.items[index].label,
              count: widget.items[index].count,
              selected: widget.items[index].filter == widget.selected,
              onPressed: () => widget.onSelected(widget.items[index].filter),
            ),
          ],
        ],
      ),
    );

    // AnimatedBuilder подписан на ScrollController: стрелка/затухание справа
    // появляются только когда действительно есть куда прокручивать.
    return Shortcuts(
      shortcuts: <ShortcutActivator, Intent>{
        const SingleActivator(LogicalKeyboardKey.arrowRight):
            const _DeckFilterScrollIntent(120),
        const SingleActivator(LogicalKeyboardKey.arrowLeft):
            const _DeckFilterScrollIntent(-120),
      },
      child: Actions(
        actions: <Type, Action<Intent>>{
          _DeckFilterScrollIntent: CallbackAction<_DeckFilterScrollIntent>(
            onInvoke: (_DeckFilterScrollIntent intent) {
              _scrollBy(intent.delta);
              return null;
            },
          ),
        },
        child: Focus(
          key: const ValueKey<String>('decks-filter-focus'),
          focusNode: _focusNode,
          child: Semantics(
            label: widget.semanticsLabel,
            container: true,
            child: Listener(
              onPointerSignal: _onPointerSignal,
              child: AnimatedBuilder(
                animation: _controller,
                builder: (BuildContext context, Widget? child) {
                  if (!_postFrameScheduled && !_controller.hasClients) {
                    _postFrameScheduled = true;
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (mounted) setState(() {});
                    });
                  }
                  final bool more = _canScrollMore;
                  return Stack(
                    alignment: Alignment.centerLeft,
                    children: <Widget>[
                      child!,
                      if (more)
                        Positioned(
                          right: 0,
                          top: 0,
                          bottom: 0,
                          width: 32,
                          child: IgnorePointer(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  colors: <Color>[
                                    AppColors.deckCanvas(scheme)
                                        .withValues(alpha: 0),
                                    AppColors.deckCanvas(scheme),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      if (more)
                        Positioned(
                          right: 2,
                          child: IgnorePointer(
                            child: Icon(
                              Icons.chevron_right,
                              size: AppSizes.iconSmall,
                              color: AppColors.deckTextSecondary(scheme),
                            ),
                          ),
                        ),
                    ],
                  );
                },
                child: row,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DeckFilterScrollIntent extends Intent {
  const _DeckFilterScrollIntent(this.delta);
  final double delta;
}
