import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:tezo/ui/generation/generation_section_label.dart';

import '../../helpers/pump_app.dart';

/// CF-08 (REDESIGN-16, Wave 2): заголовок секции генерации с прикреплёнными
/// файлами. После добавления файла появляется счётчик, и заголовок
/// «1. Загрузка исходных материалов» резался многоточием. Контракт: заголовок
/// целиком (перенос по словам), счётчик — рядом или на следующей строке.
void main() {
  Future<void> pumpLabel(
    WidgetTester tester, {
    required String label,
    required String trailing,
    required Size size,
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      appWithHome(
        overrides: const [],
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: size.width - 32,
                child: GenerationSectionLabel(label: label, trailing: trailing),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('390 px, прикреплён файл: заголовок целиком, счётчик ниже', (
    WidgetTester tester,
  ) async {
    await pumpLabel(
      tester,
      label: '1. Загрузка исходных материалов',
      trailing: 'Прикреплено файлов: 1',
      size: const Size(390, 844),
    );

    final Finder label = find.text('1. Загрузка исходных материалов');
    final Finder trailing = find.text('Прикреплено файлов: 1');
    expect(label, findsOneWidget);
    expect(trailing, findsOneWidget);

    final RenderParagraph paragraph = tester.renderObject<RenderParagraph>(
      label,
    );
    expect(paragraph.didExceedMaxLines, isFalse);
    expect(paragraph.text.toPlainText(), '1. Загрузка исходных материалов');

    final Rect labelRect = tester.getRect(label);
    final Rect trailingRect = tester.getRect(trailing);
    expect(
      trailingRect.top,
      greaterThanOrEqualTo(labelRect.bottom - 2),
      reason: 'счётчик не делит строку с заголовком, если не помещается',
    );
    expect(tester.takeException(), isNull);
  });

  for (final (String label, Size size, double scale)
      in <(String, Size, double)>[
        ('360×800, 150 %', const Size(360, 800), 1.5),
        ('390×844, 130 %', const Size(390, 844), 1.3),
        ('430×932, 150 %', const Size(430, 932), 1.5),
      ]) {
    testWidgets('$label: длинный заголовок не обрезается', (
      WidgetTester tester,
    ) async {
      await pumpLabel(
        tester,
        label: '1. Загрузка исходных материалов и приложений к работе',
        trailing: 'Прикреплено файлов: 12',
        size: size,
        textScale: scale,
      );
      final RenderParagraph paragraph = tester.renderObject<RenderParagraph>(
        find.text('1. Загрузка исходных материалов и приложений к работе'),
      );
      expect(paragraph.didExceedMaxLines, isFalse);
      expect(find.text('Прикреплено файлов: 12'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('1280 px: счётчик остаётся в строке с заголовком', (
    WidgetTester tester,
  ) async {
    await pumpLabel(
      tester,
      label: '1. Загрузка исходных материалов',
      trailing: 'Прикреплено файлов: 3',
      size: const Size(1280, 800),
    );
    final Rect labelRect = tester.getRect(
      find.text('1. Загрузка исходных материалов'),
    );
    final Rect trailingRect = tester.getRect(
      find.text('Прикреплено файлов: 3'),
    );
    expect(
      (trailingRect.center.dy - labelRect.center.dy).abs(),
      lessThan(8),
      reason: 'на широком экране счётчик стоит в одной строке',
    );
    expect(tester.takeException(), isNull);
  });
}
