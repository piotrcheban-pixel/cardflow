// CF-07 spike: качество собственных правил переноса против TeX-эталона.
//
//   fvm flutter test tool/cf07_spike/quality_test.dart --no-pub
//
// Эталон — hyph-ru.tex (LPPL 1.2+, A. I. Lebedev, 1999–2003), скачанный в TEMP
// (см. README). Файл в репозиторий не коммитится.
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';

import 'liang_reference.dart';
import 'soft_hyphenator_prototype.dart';
import 'spike_support.dart';

/// Научная/техническая лексика — типичные слова карточек TEZO.
const List<String> corpus = <String>[
  'высокотемпературная',
  'сверхпроводимость',
  'электротехническая',
  'низкотемпературная',
  'трёхфазная',
  'полупроводниковый',
  'кристаллографический',
  'конденсатор',
  'трансформатор',
  'генератор',
  'электродвигатель',
  'термодинамика',
  'электромагнитный',
  'теплоэлектроцентраль',
  'гидроэлектростанция',
  'турбогенератор',
  'электроизоляция',
  'магнитопровод',
  'ферромагнетик',
  'диэлектрический',
  'проводимость',
  'сопротивление',
  'индуктивность',
  'ёмкость',
  'напряжение',
  'амплитуда',
  'синусоидальный',
  'асинхронный',
  'синхронный',
  'вращающийся',
  'обмотка',
  'коллектор',
  'подшипник',
  'охлаждение',
  'вентиляция',
  'изоляция',
  'катушка',
  'дроссель',
  'резистор',
  'термистор',
  'стабилитрон',
  'транзистор',
  'тиристор',
  'усилитель',
  'осциллограф',
  'мультиметр',
  'вольтметр',
  'амперметр',
  'ваттметр',
  'частотомер',
  'резонанс',
  'колебательный',
  'затухающий',
  'автоколебания',
  'модуляция',
  'демодуляция',
  'детектирование',
  'усиление',
  'фильтрация',
  'преобразование',
  'выпрямление',
  'стабилизация',
  'регулирование',
  'автоматический',
  'микропроцессор',
  'микроконтроллер',
  'интегральный',
  'полупроводник',
  'диэлектрик',
  'проводник',
  'сверхпроводник',
  'наноструктура',
  'нанотехнология',
  'микроэлектроника',
  'оптоэлектроника',
  'фотоэлектрический',
  'светодиод',
  'интерференция',
  'дифракция',
  'поляризация',
  'дисперсия',
  'спектроскопия',
  'люминесценция',
  'фотопроводимость',
  'термоэлектрический',
  'пьезоэлектрический',
  'магнитострикция',
  'гистерезис',
  'релаксация',
  'диффузия',
  'коррозия',
  'деградация',
  'надёжность',
  'долговечность',
  'работоспособность',
  'производительность',
  'эффективность',
  'экономичность',
  'технологичность',
  'ремонтопригодность',
  'совместимость',
  'помехоустойчивость',
  'заземление',
  'экранирование',
  'грозозащита',
  'короткозамкнутый',
  'синхронизация',
  'возбуждение',
  'самовозбуждение',
  'размагничивание',
  'намагничивание',
  'перемагничивание',
  'вихретоковый',
  'теплопроводность',
  'электропроводность',
  'звукоизоляция',
  'виброизоляция',
  'шумоизоляция',
  'электробезопасность',
  'энергосбережение',
  'энергоснабжение',
  'электроснабжение',
  'распределительный',
  'коммутационный',
  'измерительный',
  'преобразовательный',
  'высоковольтный',
  'низковольтный',
  'сверхвысокочастотный',
  'радиоэлектронный',
  'радиотехнический',
  'телекоммуникационный',
  'оптоволоконный',
  'кристаллический',
  'аморфный',
  'поликристаллический',
  'монокристаллический',
  'эпитаксиальный',
  'легированный',
  'рекомбинация',
  'ионизация',
  'эмиссия',
  'абсорбция',
  'адсорбция',
  'катализ',
  'электролиз',
  'полимеризация',
  'кристаллизация',
  'сублимация',
  'дистилляция',
  'экстракция',
  'центрифугирование',
  'утилизация',
];

void main() {
  setUpAll(loadSpikeFonts);

  test('качество правил против TeX-паттернов', () {
    final LiangReference? reference = LiangReference.load();
    if (reference == null) {
      spikeLog(
        'ЭТАЛОН НЕ НАЙДЕН: $kTempRoot/hyph-ru.tex. '
        'Скачайте файл (см. README) для сверки качества.',
      );
      return;
    }
    spikeLog(
      'Паттернов: ${reference.patternCount}, исключений: '
      '${reference.exceptionCount}, макс. длина: ${reference.maxPatternLetters}',
    );

    final List<String> rows = <String>[
      tsvRow(<Object?>[
        'word',
        'reference',
        'ours',
        'dangerous',
        'missed',
        'precision',
        'recall',
      ]),
    ];
    int truePositive = 0;
    int falsePositive = 0;
    int falseNegative = 0;
    int exactWords = 0;
    int wordsWithDangerous = 0;
    final List<String> dangerousExamples = <String>[];
    final List<String> referenceExamples = <String>[];

    for (final String word in corpus) {
      final List<int> ref = reference.hyphenate(word);
      final List<int> ours = russianBreakPoints(word);
      final Set<int> refSet = ref.toSet();
      final Set<int> ourSet = ours.toSet();
      final Set<int> common = ourSet.intersection(refSet);
      final Set<int> dangerous = ourSet.difference(refSet);
      final Set<int> missed = refSet.difference(ourSet);
      truePositive += common.length;
      falsePositive += dangerous.length;
      falseNegative += missed.length;
      if (refSet.isNotEmpty && _setEquals(refSet, ourSet)) exactWords++;
      if (dangerous.isNotEmpty) {
        wordsWithDangerous++;
        if (dangerousExamples.length < 12) {
          dangerousExamples.add(visualized(insertSoftHyphens(word)));
        }
      }
      if (referenceExamples.length < 12 && ref.isNotEmpty) {
        referenceExamples.add('$word → ${_visualize(word, ref)}');
      }
      rows.add(
        tsvRow(<Object?>[
          word,
          _visualize(word, ref),
          visualized(insertSoftHyphens(word)),
          dangerous.length,
          missed.length,
          ours.isEmpty ? '' : (common.length / ours.length).toStringAsFixed(2),
          ref.isEmpty ? '' : (common.length / ref.length).toStringAsFixed(2),
        ]),
      );
    }

    final int totalOurs = truePositive + falsePositive;
    final int totalRef = truePositive + falseNegative;
    final double precision = totalOurs == 0 ? 0 : truePositive / totalOurs;
    final double recall = totalRef == 0 ? 0 : truePositive / totalRef;
    final double exact = exactWords / corpus.length;
    final double strictPrecision = 1 - falsePositive / math.max(1, totalOurs);

    final File file = writeData('quality_vs_tex.tsv', rows.join('\n'));
    spikeLog('TSV: ${file.path} (${corpus.length} слов)');
    spikeLog(
      'Точек переноса: ours=$totalOurs, ref=$totalRef, совпало=$truePositive',
    );
    spikeLog(
      'precision=${(100 * precision).toStringAsFixed(1)} % '
      '(строгая: ${(100 * strictPrecision).toStringAsFixed(1)} %), '
      'recall=${(100 * recall).toStringAsFixed(1)} %',
    );
    spikeLog(
      'Слова без опасных переносов: ${corpus.length - wordsWithDangerous} '
      'из ${corpus.length}; опасных точек: $falsePositive; '
      'пропущено эталонных: $falseNegative',
    );
    spikeLog(
      'Слова, полностью совпавшие с эталоном: ${(100 * exact).toStringAsFixed(1)} %',
    );
    spikeLog('Эталонные примеры: ${referenceExamples.take(6).join('; ')}');
    spikeLog('Опасные примеры: ${dangerousExamples.take(10).join('; ')}');

    expect(totalOurs, greaterThan(0));
    expect(totalRef, greaterThan(0));
  });
}

bool _setEquals(Set<int> a, Set<int> b) =>
    a.length == b.length && a.containsAll(b);

String _visualize(String word, List<int> points) {
  final StringBuffer buffer = StringBuffer();
  int pointIndex = 0;
  for (int index = 0; index < word.length; index++) {
    buffer.write(word[index]);
    if (pointIndex < points.length && points[pointIndex] == index + 1) {
      buffer.write('-');
      pointIndex++;
    }
  }
  return buffer.toString();
}
