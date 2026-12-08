// Общий мини-harness адаптивности (RM-03).
//
// Только widget-тесты: задаёт логический viewport, системный масштаб текста,
// SafeArea/клавиатурные вставки и проверяет не «нашли ли виджет в дереве», а
// фактическую геометрию — переполнение кадра, положение в окне и то, что
// действие реально получает событие (не перекрыто и не за краем экрана).
//
// Уже существующие `setSessionView`/`pumpSession` (`session_notice_harness.dart`)
// остаются как есть: они завязаны на relay сообщений сессии. Здесь — нейтральный
// набор для completion и конструктора.
library;

import 'package:flutter/rendering.dart'
    show HitTestEntry, HitTestResult, RenderBox;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Логический размер окна и системный масштаб текста.
///
/// Размеры — в логических пикселях (как в требованиях адаптивности), поэтому
/// физический размер считается через `devicePixelRatio`. Масштаб текста
/// задаётся **системным** `textScaleFactorTestValue`, а не отдельными
/// `fontSize`: тест проверяет настоящий `MediaQuery.textScalerOf`.
///
/// [bottomInset]/[topInset] — системные вставки (жест-индикатор, статус-бар),
/// [keyboardInset] — открытая клавиатура (`viewInsets.bottom`).
void setAdaptiveView(
  WidgetTester tester, {
  required Size size,
  double textScale = 1,
  double topInset = 0,
  double bottomInset = 0,
  double keyboardInset = 0,
}) {
  final double dpr = size.width >= 1000 ? 1 : 2;
  tester.view.devicePixelRatio = dpr;
  tester.view.physicalSize = size * dpr;
  tester.view.padding = FakeViewPadding(
    top: topInset * dpr,
    bottom: bottomInset * dpr,
  );
  tester.view.viewPadding = FakeViewPadding(
    top: topInset * dpr,
    bottom: bottomInset * dpr,
  );
  tester.view.viewInsets = FakeViewPadding(bottom: keyboardInset * dpr);
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  addTearDown(tester.view.reset);
}

/// Меняет размер окна/клавиатуру без пересоздания дерева.
void resizeAdaptiveView(
  WidgetTester tester, {
  required Size size,
  double textScale = 1,
  double topInset = 0,
  double bottomInset = 0,
  double keyboardInset = 0,
}) {
  final double dpr = size.width >= 1000 ? 1 : 2;
  tester.view.devicePixelRatio = dpr;
  tester.view.physicalSize = size * dpr;
  tester.view.padding = FakeViewPadding(
    top: topInset * dpr,
    bottom: bottomInset * dpr,
  );
  tester.view.viewPadding = FakeViewPadding(
    top: topInset * dpr,
    bottom: bottomInset * dpr,
  );
  tester.view.viewInsets = FakeViewPadding(bottom: keyboardInset * dpr);
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
}

/// Проверяет, что кадр не оставил Flutter-ошибки (в первую очередь
/// `RenderFlex overflow` / горизонтальное переполнение).
///
/// `takeException()` забирает ошибку: без него flutter_test упадёт с
/// «Multiple exceptions», и причина будет не видна.
void expectNoFlutterError(WidgetTester tester, {required String reason}) {
  final Object? error = tester.takeException();
  expect(
    error,
    isNull,
    reason:
        '$reason: кадр оставил Flutter-ошибку (переполнение/некорректный '
        'layout): $error',
  );
}

/// Проверяет, что прямоугольник [finder] целиком внутри окна [size].
void expectFullyOnScreen(
  WidgetTester tester,
  Finder finder,
  Size size, {
  required String reason,
}) {
  expect(finder, findsOneWidget, reason: '$reason: элемент не найден');
  final Rect rect = tester.getRect(finder);
  expect(
    rect.left,
    greaterThanOrEqualTo(-0.5),
    reason: '$reason: left=${rect.left} $rect',
  );
  expect(
    rect.top,
    greaterThanOrEqualTo(-0.5),
    reason: '$reason: top=${rect.top} $rect',
  );
  expect(
    rect.right,
    lessThanOrEqualTo(size.width + 0.5),
    reason: '$reason: right=${rect.right} при ширине ${size.width} $rect',
  );
  expect(
    rect.bottom,
    lessThanOrEqualTo(size.height + 0.5),
    reason: '$reason: bottom=${rect.bottom} при высоте ${size.height} $rect',
  );
  expect(rect.width, greaterThan(0), reason: '$reason: нулевая ширина $rect');
  expect(rect.height, greaterThan(0), reason: '$reason: нулевая высота $rect');
}

/// Проверяет, что центр [finder] попадает в него самого при hit-test.
///
/// Так ловится «кнопка есть в дереве, но её перекрывает панель/край экрана»:
/// геометрия может быть корректной, а событие — доходить до другого виджета.
void expectHitTestable(
  WidgetTester tester,
  Finder finder, {
  required String reason,
}) {
  final Element element = finder.evaluate().single;
  final RenderObject? target = element.renderObject;
  expect(target, isNotNull, reason: '$reason: нет RenderObject');
  final Offset center = (target! as RenderBox).localToGlobal(
    (target as RenderBox).size.center(Offset.zero),
  );
  final HitTestResult result = tester.hitTestOnBinding(center);
  final bool reached = result.path.any(
    (HitTestEntry entry) => entry.target == target,
  );
  expect(
    reached,
    isTrue,
    reason:
        '$reason: событие в $center не доходит до виджета — он перекрыт другим '
        'виджетом или выходит за пределы окна',
  );
}

/// Прямоугольник элемента в глобальных координатах.
Rect rectOf(WidgetTester tester, Finder finder) => tester.getRect(finder);

/// Проверяет, что [inner] целиком внутри [outer] (текст внутри кнопки/ячейки).
void expectContained(Rect inner, Rect outer, {required String reason}) {
  expect(
    inner.left,
    greaterThanOrEqualTo(outer.left - 0.5),
    reason: '$reason: inner=$inner outer=$outer',
  );
  expect(
    inner.right,
    lessThanOrEqualTo(outer.right + 0.5),
    reason: '$reason: inner=$inner outer=$outer',
  );
  expect(
    inner.top,
    greaterThanOrEqualTo(outer.top - 0.5),
    reason: '$reason: inner=$inner outer=$outer',
  );
  expect(
    inner.bottom,
    lessThanOrEqualTo(outer.bottom + 0.5),
    reason: '$reason: inner=$inner outer=$outer',
  );
}
