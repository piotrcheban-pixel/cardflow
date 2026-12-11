import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/ui/cards/content/latex_text.dart';

/// `hasBrokenLatex` — тот же разбор, что у рендера: предпросмотр обязан
/// помечать «сломанную» ровно тогда, когда рендерер уйдёт в текстовый fallback,
/// и не помечать валидные производственные формулы.
void main() {
  test('валидные формулы не считаются сломанными', () {
    expect(hasBrokenLatex(r'$E=mc^2$'), isFalse);
    expect(hasBrokenLatex(r'$$\frac{a}{b}$$'), isFalse);
    expect(
      hasBrokenLatex(r'$U_{\text{ф}} = \sqrt{3} U_{\text{л}}$'),
      isFalse,
      reason: 'кириллица в индексе — валидная формула (блокер аудита)',
    );
    expect(
      hasBrokenLatex(
        r'$G_{\text{ф}} = \frac{A_{\text{ок}} \cdot \Delta P^{0.67}}{R_{\text{и}}}$',
      ),
      isFalse,
      reason: 'канонический пример production-промпта gen-ru-v13',
    );
    expect(hasBrokenLatex(r'$\text{Да}$'), isFalse);
    expect(hasBrokenLatex('обычный текст без формул'), isFalse);
  });

  test('незакрытые и неразбираемые формулы помечаются', () {
    expect(hasBrokenLatex(r'$\frac{a}{$'), isTrue);
    expect(hasBrokenLatex(r'$$x+1'), isTrue);
    expect(hasBrokenLatex(r'$x^$'), isTrue);
  });
}
