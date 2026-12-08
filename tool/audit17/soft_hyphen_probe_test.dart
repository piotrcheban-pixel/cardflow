// REDESIGN-17 WAVE 3: проба переноса (CF-07) на закреплённом Flutter 3.47.9.
//
//   fvm flutter test tool/audit17/soft_hyphen_probe_test.dart --no-pub \
//       --update-goldens --tags golden
//
// Пишет PNG в Redesign/audit/fixes/wave3/screenshots/typography/.
@Tags(<String>['golden'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../audit14/support.dart';

const String _root = '../../Redesign/audit/fixes/wave3/screenshots/typography';

Widget _probe(String title, String text) {
  return Container(
    width: 170,
    padding: const EdgeInsets.all(8),
    color: const Color(0xFFFFE8E8),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(title, style: const TextStyle(fontSize: 10, color: Colors.black)),
        Text(
          text,
          key: ValueKey<String>('probe-$title'),
          style: const TextStyle(
            fontFamily: 'Manrope',
            fontSize: 20,
            height: 1.3,
            fontWeight: FontWeight.w700,
            color: Colors.black,
          ),
        ),
      ],
    ),
  );
}

void main() {
  setUpAll(loadAuditFonts);

  testWidgets('soft hyphen probe', (WidgetTester tester) async {
    for (final String scale in <String>['100', '150']) {
      final double factor = scale == '100' ? 1 : 1.5;
      tester.platformDispatcher.textScaleFactorTestValue = factor;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            backgroundColor: Colors.white,
            body: SafeArea(
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  _probe('plain', 'высокотемпературная'),
                  // Возможные переносы: вы-со-ко-тем-пе-ра-тур-ная.
                  _probe(
                    'soft',
                    'вы\u00ADсо\u00ADко\u00ADтем\u00ADпе\u00ADра\u00ADтур\u00ADная',
                  ),
                  _probe('zwsp', 'высоко\u200Bтемпературная'),
                  _probe('hard', 'высоко-температурная'),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('$_root/soft_hyphen_$scale.png'),
      );
    }
  });
}
