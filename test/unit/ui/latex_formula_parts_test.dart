import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/ui/cards/content/latex_formula_parts.dart';

/// Кириллица внутри `\text{…}`: KaTeX-шрифты её не содержат, поэтому формула
/// обязана разбираться на математические и текстовые части (иначе на экране
/// «□□□□□» вместо слова).
void main() {
  test('без текстовых команд — одна математическая часть как есть', () {
    const String formula = r'\frac{a}{b} + \sqrt{x^2}';
    expect(splitLatexFormulaText(formula), <LatexFormulaPart>[
      const LatexFormulaPart.math(formula),
    ]);
    expect(splitLatexFormulaText('E=mc^2').single.isMath, isTrue);
    expect(splitLatexFormulaText('').isEmpty, isTrue);
  });

  test('кириллица в \\text{…} вынимается из формулы', () {
    expect(
      splitLatexFormulaText(r'\text{площадь} = \pi r^2'),
      <LatexFormulaPart>[
        const LatexFormulaPart.text('площадь'),
        const LatexFormulaPart.math(r'= \pi r^2'),
      ],
    );
  });

  test('текст в середине формулы не теряет математику вокруг', () {
    expect(
      splitLatexFormulaText(r'P = \text{сила} \cdot v'),
      <LatexFormulaPart>[
        const LatexFormulaPart.math('P ='),
        const LatexFormulaPart.text('сила'),
        const LatexFormulaPart.math(r'\cdot v'),
      ],
    );
  });

  test('несколько текстовых фрагментов', () {
    expect(
      splitLatexFormulaText(r'\text{сила} = m\text{·}a'),
      <LatexFormulaPart>[
        const LatexFormulaPart.text('сила'),
        const LatexFormulaPart.math('= m'),
        const LatexFormulaPart.text('·'),
        const LatexFormulaPart.math('a'),
      ],
    );
  });

  test('латинский текст внутри \\text{…} остаётся в формуле', () {
    const String formula = r'\text{area} = \pi r^2';
    expect(splitLatexFormulaText(formula), <LatexFormulaPart>[
      const LatexFormulaPart.math(formula),
    ]);
  });

  // БЛОКЕР, найденный независимым аудитом: производственные формулы держат
  // кириллицу в \text{…} ВНУТРИ группы (`U_{\text{ф}}`,
  // `G_{\text{ф}} = \frac{A_{\text{ок}}}{R_{\text{и}}}`). Наивная нарезка по
  // \text{…} давала невалидные куски (`U_{`, `ф`, `}`), и вся формула уходила
  // в текстовый fallback («Ошибка разметки формулы») во всех режимах.
  test('текст внутри группы не режет формулу на невалидные куски', () {
    const String formula = r'U_{\text{ф}} = \sqrt{3} U_{\text{л}}';
    expect(splitLatexFormulaText(formula), <LatexFormulaPart>[
      const LatexFormulaPart.math(formula),
    ]);
  });

  test('текст внутри \\frac не режет формулу', () {
    const String formula =
        r'G_{\text{ф}} = \frac{A_{\text{ок}} \cdot \Delta P^{0.67}}{R_{\text{и}}}';
    expect(splitLatexFormulaText(formula), <LatexFormulaPart>[
      const LatexFormulaPart.math(formula),
    ]);
  });

  test('формула только из текста — одна текстовая часть', () {
    expect(splitLatexFormulaText(r'\text{Да}'), <LatexFormulaPart>[
      const LatexFormulaPart.text('Да'),
    ]);
    expect(splitLatexFormulaText(r'\text{площадь}'), <LatexFormulaPart>[
      const LatexFormulaPart.text('площадь'),
    ]);
  });

  test('вложенная текстовая команда разворачивается в слово', () {
    expect(
      splitLatexFormulaText(r'\text{\textbf{сила}} = m a').first,
      const LatexFormulaPart.text('сила'),
    );
  });

  test('верхний уровень и группа вместе: режется только верхний текст', () {
    expect(
      splitLatexFormulaText(r'P = \text{сила} \cdot U_{\text{ф}}'),
      <LatexFormulaPart>[
        const LatexFormulaPart.math('P ='),
        const LatexFormulaPart.text('сила'),
        const LatexFormulaPart.math(r'\cdot U_{\text{ф}}'),
      ],
    );
  });

  test('\\textbf, \\textit, \\mbox поддерживаются', () {
    expect(
      splitLatexFormulaText(r'\textbf{работа} = F s').first,
      const LatexFormulaPart.text('работа'),
    );
    expect(
      splitLatexFormulaText(r'\textit{скорость} = v').first,
      const LatexFormulaPart.text('скорость'),
    );
    expect(
      splitLatexFormulaText(r'\mbox{масса} = m').first,
      const LatexFormulaPart.text('масса'),
    );
  });

  test('вложенные скобки внутри текста разбираются', () {
    expect(
      splitLatexFormulaText(r'\text{сила \{тока\}} = F').first,
      const LatexFormulaPart.text('сила {тока}'),
    );
  });

  test('незакрытая текстовая команда не ломает формулу', () {
    const String broken = r'\text{площадь = \pi r^2';
    expect(splitLatexFormulaText(broken), <LatexFormulaPart>[
      const LatexFormulaPart.math(broken),
    ]);
  });

  test('экранированные символы в тексте возвращаются без слэшей', () {
    expect(
      splitLatexFormulaText(r'\text{цена \$5} = x').first,
      const LatexFormulaPart.text(r'цена $5'),
    );
  });
}
