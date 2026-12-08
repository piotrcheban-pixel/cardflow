// CF-07 spike: проба обрезки дефиса viewport-ом карточки.
//
//   fvm flutter test tool/cf07_spike/render_clip_probe_test.dart --no-pub \
//       --update-goldens --tags golden
//
// Рендерит один и тот же текст с painter-ом в двух панелях — с `ClipRect`
// (как `SingleChildScrollView` карточки) и без него, при DPR 3 для
// пиксельного зума. Координаты дефисов пишутся в `data/clip_probe.json`.
@Tags(<String>['golden'])
library;

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'hyphenating_text_prototype.dart';
import 'spike_support.dart';

const String _text =
    'Напряжение 220 В, частота 50 Гц, сопротивление 10 кОм, '
    'температура −196 °C, длина волны 532 нм.';

void main() {
  setUpAll(loadSpikeFonts);

  testWidgets('clip probe 390 @ 150 % OpenDyslexic', (
    WidgetTester tester,
  ) async {
    const double window = 390;
    const double height = 1500;
    const double dpr = 3;
    setView(
      tester,
      logicalSize: const Size(window, height),
      textScale: 1.5,
      dpr: dpr,
    );
    HyphenLayout? clipped;
    HyphenLayout? unclipped;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          backgroundColor: const Color(0xFFF6F7F9),
          body: MediaQuery(
            data: const MediaQueryData(size: Size(window, height))
                .copyWith(textScaler: const TextScaler.linear(1.5)),
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: Center(
                child: SizedBox(
                  width: window,
                  height: height,
                  child: SingleChildScrollView(
                    child: Column(
                      children: <Widget>[
                        _panel(
                          title: 'С ClipRect — как viewport карточки',
                          child: ClipRect(
                            child: HyphenatingText(
                              key: const Key('clip'),
                              text: _text,
                              style: spikeDyslexicStyle(),
                              onLayout: (HyphenLayout layout, Size size) =>
                                  clipped = layout,
                            ),
                          ),
                        ),
                        _panel(
                          title: 'Без ClipRect — видно полный дефис',
                          child: HyphenatingText(
                            key: const Key('noclip'),
                            text: _text,
                            style: spikeDyslexicStyle(),
                            onLayout: (HyphenLayout layout, Size size) =>
                                unclipped = layout,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final Offset clipOrigin = tester.getTopLeft(find.byKey(const Key('clip')));
    final Offset noClipOrigin = tester.getTopLeft(
      find.byKey(const Key('noclip')),
    );
    final Map<String, Object?> data = <String, Object?>{
      'dpr': dpr,
      'window': window,
      'dashAdvance': clipped?.dashAdvance ?? 0,
      'clipOrigin': <double>[clipOrigin.dx, clipOrigin.dy],
      'noClipOrigin': <double>[noClipOrigin.dx, noClipOrigin.dy],
      'clipMarks': <Map<String, Object?>>[
        for (final HyphenMark mark in clipped?.marks ?? const <HyphenMark>[])
          <String, Object?>{
            'x': mark.x,
            'top': mark.top,
            'slack': mark.slack,
            'overhang': (clipped!.dashAdvance - mark.slack).clamp(0, 1e9),
          },
      ],
      'noClipMarks': <Map<String, Object?>>[
        for (final HyphenMark mark in unclipped?.marks ?? const <HyphenMark>[])
          <String, Object?>{'x': mark.x, 'top': mark.top, 'slack': mark.slack},
      ],
    };
    writeData('clip_probe.json', jsonEncode(data));
    spikeLog(
      'clip: marks=${clipped?.marks.length} tight=${clipped?.tightMarks} '
      'maxOverhang=${clipped?.overhangMax.toStringAsFixed(2)}',
    );
    for (final HyphenMark mark in clipped?.marks ?? const <HyphenMark>[]) {
      spikeLog(
        '  x=${mark.x.toStringAsFixed(1)} top=${mark.top.toStringAsFixed(1)} '
        'slack=${mark.slack.toStringAsFixed(1)}',
      );
    }
    expect(clipped, isNotNull);
    await shoot(tester, 'probe', 'clip_390_150_opendyslexic');
  });
  testWidgets('reserved gutter 360 @ 150 %', (WidgetTester tester) async {
    const double window = 360;
    const double height = 1000;
    setView(
      tester,
      logicalSize: const Size(window, height),
      textScale: 1.5,
      dpr: 2,
    );
    HyphenLayout? painterLayout;
    HyphenLayout? reservedLayout;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          backgroundColor: const Color(0xFFF6F7F9),
          body: MediaQuery(
            data: const MediaQueryData(size: Size(window, height))
                .copyWith(textScaler: const TextScaler.linear(1.5)),
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: Center(
                child: SizedBox(
                  width: window,
                  height: height,
                  child: SingleChildScrollView(
                    child: Column(
                      children: <Widget>[
                        _panel(
                          width: window - 40,
                          title: 'PAINTER — колонка 280 px, дефис за краем',
                          child: HyphenatingText(
                            key: const Key('painter'),
                            text: _text,
                            style: spikeDyslexicStyle(),
                            onLayout: (HyphenLayout layout, Size size) =>
                                painterLayout = layout,
                          ),
                        ),
                        _panel(
                          width: window - 40,
                          title: 'РЕЗЕРВ — колонка уже на дефис, без обрезки',
                          child: HyphenatingTextReserved(
                            key: const Key('reserved'),
                            text: _text,
                            style: spikeDyslexicStyle(),
                            onLayout: (HyphenLayout layout, Size size) =>
                                reservedLayout = layout,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final Size painterSize = tester.getSize(find.byKey(const Key('painter')));
    final Size reservedSize = tester.getSize(find.byKey(const Key('reserved')));
    spikeLog(
      'painter: size=$painterSize lines=${painterLayout?.lineCount} '
      'marks=${painterLayout?.marks.length} tight=${painterLayout?.tightMarks}',
    );
    spikeLog(
      'reserved: size=$reservedSize lines=${reservedLayout?.lineCount} '
      'marks=${reservedLayout?.marks.length}',
    );
    expect(painterLayout!.marks, isNotEmpty);
    expect(reservedLayout!.marks, isNotEmpty);
    await shoot(tester, 'probe', 'reserved_360_150');
  });
}

Widget _panel({
  required String title,
  required Widget child,
  double width = 350,
}) {
  return Container(
    width: width,
    padding: const EdgeInsets.all(20),
    color: const Color(0xFFFFFFFF),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(
          title,
          style: const TextStyle(
            fontFamily: 'Inter',
            fontSize: 11,
            height: 16 / 11,
            color: Color(0xFF7A7F8A),
          ),
        ),
        const SizedBox(height: 6),
        child,
        const SizedBox(height: 24),
      ],
    ),
  );
}
