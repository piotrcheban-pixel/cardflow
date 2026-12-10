import 'package:material_ui/material_ui.dart';

import 'package:tezo/ui/review/feed/feed_theme.dart';

/// Декоративный номер карточки ленты (B1, ORCH3).
///
/// Номер набран кеглем 62 и раньше жил в строке заголовка высотой 44 px:
/// `RenderParagraph` сжимался родителем и обрезал глиф сверху/снизу. Здесь
/// высота контейнера считается по фактическому глифу
/// ([FeedTheme.indexLineHeight]), поэтому номер всегда целиком внутри
/// собственной рамки — при любом системном кегле.
///
/// Виджет самостоятельный (не часть шапки карточки), чтобы правило можно было
/// проверить на кегле 130–150 %, где сам декор в карточке скрыт по Q3.
class FeedIndexBadge extends StatelessWidget {
  /// Создаёт номер по позиции карточки (1-based).
  const FeedIndexBadge({required this.position, super.key});

  /// Позиция карточки (1-based); значение вне 1..9999 приводится к клампу.
  final int position;

  /// Подпись номера: минимум два разряда, как в макете («01», «100», «1000»).
  String get label => position.toString().padLeft(2, '0');

  /// Ключ, который ищут тесты и семантика.
  static const ValueKey<String> textKey = ValueKey<String>('feed-card-index');

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: SizedBox(
        key: const ValueKey<String>('feed-index-badge'),
        height: FeedTheme.indexLineHeight(context),
        child: Align(
          alignment: Alignment.centerRight,
          child: Text(
            label,
            key: textKey,
            textAlign: TextAlign.right,
            maxLines: 1,
            softWrap: false,
            // Клип запрещён: номер — декоративный, но обрезанный глиф сразу
            // виден как дефект, поэтому он не должен ни на что «надеяться».
            overflow: TextOverflow.visible,
            style: FeedTheme.index(context),
          ),
        ),
      ),
    );
  }
}
