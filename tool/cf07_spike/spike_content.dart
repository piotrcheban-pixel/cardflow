// CF-07 spike: каталог содержимого для матрицы (реальные тексты карточек).
import 'package:tezo/domain/cards/card.dart' as domain;

import '../../test/helpers/decks_fakes.dart';

/// Вид содержимого: обычный текст, rich text, LaTeX, cloze.
enum SpikeContentKind { plain, rich, latex, cloze }

/// Один случай матрицы.
class SpikeCase {
  const SpikeCase({
    required this.id,
    required this.title,
    required this.kind,
    required this.text,
    this.back,
    this.card,
  });

  final String id;
  final String title;
  final SpikeContentKind kind;

  /// Текст вопроса (для plain/rich — единственный текст).
  final String text;

  /// Текст ответа (для карточек).
  final String? back;

  /// Готовая карточка (LaTeX/cloze) для реального `CardContentView`.
  final domain.Card? card;
}

/// Обычные текстовые случаи (11 из 13 типов матрицы).
const List<SpikeCase> kPlainCases = <SpikeCase>[
  SpikeCase(
    id: 'plain',
    title: '1. Обычный русский текст',
    kind: SpikeContentKind.plain,
    text:
        'Электротехническая сталь применяется в трансформаторах и генераторах, '
        'где требуются высокие магнитные свойства и низкие потери на перемагничивание.',
  ),
  SpikeCase(
    id: 'long-word',
    title: '2. Длинное русское слово',
    kind: SpikeContentKind.plain,
    text: 'Сверхпроводимость',
  ),
  SpikeCase(
    id: 'long-words',
    title: '3. Несколько длинных слов подряд',
    kind: SpikeContentKind.plain,
    text:
        'Сверхпроводимость электротехническая низкотемпературная '
        'высокотемпературная',
  ),
  SpikeCase(
    id: 'mixed-latin',
    title: '4. Русский текст с английскими терминами',
    kind: SpikeContentKind.plain,
    text:
        'Эффект Джозефсона (Josephson effect) наблюдается в SIS-переходах '
        'сверхпроводников при гелиевых температурах.',
  ),
  SpikeCase(
    id: 'numbers-units',
    title: '5. Смешанный текст с числами и единицами',
    kind: SpikeContentKind.plain,
    text:
        'Напряжение 220 В, частота 50 Гц, сопротивление 10 кОм, '
        'температура −196 °C, длина волны 532 нм.',
  ),
  SpikeCase(
    id: 'existing-hyphens',
    title: '6. Слова с существующими дефисами',
    kind: SpikeContentKind.plain,
    text:
        'Физико-химические свойства трёхфазной системы и '
        'полупроводниково-металлических контактов.',
  ),
  SpikeCase(
    id: 'urls',
    title: '7. Ссылки',
    kind: SpikeContentKind.plain,
    text:
        'Источник: https://example.ru/very/long/path/segment и почта '
        'lab@example.ru для связи.',
  ),
  SpikeCase(
    id: 'mixed',
    title: '8. Смешанный абзац',
    kind: SpikeContentKind.plain,
    text:
        'Трёхфазная цепь — это совокупность трёх однофазных электрических '
        'цепей, в которых действуют три синусоидальные ЭДС одинаковой частоты '
        'и амплитуды, сдвинутые по фазе на 120 градусов. Такая система ЭДС '
        'создаёт вращающееся магнитное поле, которое приводит во вращение '
        'ротор асинхронного двигателя.',
  ),
  SpikeCase(
    id: 'long-question',
    title: '11. Длинный вопрос карточки',
    kind: SpikeContentKind.plain,
    text:
        'Почему высокотемпературная сверхпроводимость наблюдается только в '
        'некоторых сложных оксидах меди, и какова роль кристаллической решётки '
        'в формировании куперовских пар?',
  ),
  SpikeCase(
    id: 'long-answer',
    title: '12. Длинный ответ карточки',
    kind: SpikeContentKind.plain,
    text:
        'В высокотемпературных сверхпроводниках куперовские пары образуются '
        'не за счёт электрон-фононного взаимодействия, а благодаря '
        'магнитным флуктуациям и особенностям зонной структуры; '
        'кристаллическая решётка задаёт анизотропию проводимости и '
        'температуру перехода.',
  ),
  SpikeCase(
    id: 'emphasis',
    title: '13. Текст с выделением и форматированием',
    kind: SpikeContentKind.rich,
    text: '',
  ),
];

/// RichText с несколькими стилями: собирается в тесте.
const List<(String, bool, bool)> kEmphasisSpans = <(String, bool, bool)>[
  ('Сверхпроводимость ', false, false),
  ('высокотемпературная', true, false),
  (' и ', false, false),
  ('низкотемпературная', false, true),
  (' фазы — предмет ', false, false),
  ('электротехнической', false, false),
  (' физики.', false, false),
];

/// LaTeX-карточка (реальные компоненты `CardContentView`/`LatexText`).
final SpikeCase kLatexCase = SpikeCase(
  id: 'latex',
  title: '8. LaTeX и математические выражения',
  kind: SpikeContentKind.latex,
  text: r'Энергия покоя: $E = mc^2$, импульс: $p = mv$ при малых скоростях.',
  back: r'$$\Delta x \Delta p \geq \frac{\hbar}{2}$$',
  card: makeCard(
    id: 'latex-1',
    deckId: 'deck-1',
    front: r'Энергия покоя: $E = mc^2$, импульс: $p = mv$ при малых скоростях.',
    back: r'$$\Delta x \Delta p \geq \frac{\hbar}{2}$$',
    cardType: domain.CardType.basic,
  ),
);

/// Cloze-карточка (реальные компоненты `CardContentView`/`ClozeText`).
final SpikeCase kClozeCase = SpikeCase(
  id: 'cloze',
  title: '9. Cloze-карточки',
  kind: SpikeContentKind.cloze,
  text:
      'Скорость света в вакууме равна {{c1::299 792 458 м/с}}, '
      'а постоянная Планка — {{c2::6,626 · 10⁻³⁴ Дж·с}}.',
  back: 'Точные значения определены через единицы СИ.',
  card: makeCard(
    id: 'cloze-1',
    deckId: 'deck-1',
    front:
        'Скорость света в вакууме равна {{c1::299 792 458 м/с}}, '
        'а постоянная Планка — {{c2::6,626 · 10⁻³⁴ Дж·с}}.',
    back: 'Точные значения определены через единицы СИ.',
    cardType: domain.CardType.cloze,
  ),
);

/// 13 типов содержимого: 11 обычных + LaTeX + cloze.
List<SpikeCase> allCases() => <SpikeCase>[
  ...kPlainCases,
  kLatexCase,
  kClozeCase,
];
