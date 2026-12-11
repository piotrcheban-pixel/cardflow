import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/domain/generation/image_relevance.dart';

/// Аудит 2.0 (P1-04): автопоиск прикреплял нерелевантные изображения.
///
/// Правило: картинка проходит, если **ровно треть** значимых слов запроса
/// встречается в заголовке/описании кандидата (совпадение по корню); для
/// коротких запросов это одно-два слова. Порог `0.34` (итерация «Качество
/// карточек и изображения») был строже одной трети и отбрасывал границу
/// «1 из 3 = 0,3333»; ADR-097 заменил его точным `1/3`.
void main() {
  group('significantTokens', () {
    test('отбрасывает короткие слова и служебные', () {
      expect(significantTokens('The reliability of this test'), <String>{
        'reliability',
      });
    });

    test('удаляет «пустые» существительные картинок', () {
      expect(significantTokens('photo image chart diagram'), isEmpty);
    });

    test('кириллица нормализуется', () {
      expect(significantTokens('Надёжность теста: валидность'), <String>{
        'надёжность',
        'теста',
        'валидность',
      });
    });
  });

  group('isImageRelevant', () {
    test('фото здания не проходит для запроса о надёжности теста', () {
      expect(
        isImageRelevant(
          query: 'test reliability',
          title: 'Moscow State University main building',
          description: 'Building of the university, 1953',
        ),
        isFalse,
        reason: 'именно этот случай прикрепил фото здания (P1-04)',
      );
    });

    test('чарт личности не проходит для запроса о типах заданий', () {
      expect(
        isImageRelevant(
          query: 'test types of tasks',
          title: "What's Your Personality Type?",
          description: 'Myers-Briggs chart',
        ),
        isFalse,
      );
    });

    test('релевантная иллюстрация проходит', () {
      expect(
        isImageRelevant(
          query: 'leaf structure photosynthesis',
          title: 'Leaf structure diagram',
          description: 'Cross section of a leaf',
        ),
        isTrue,
      );
    });

    test('совпадение по корню (reliability/reliable, photosynthesis…)', () {
      expect(
        isImageRelevant(query: 'reliability', title: 'Reliable measurement'),
        isTrue,
      );
      expect(
        isImageRelevant(
          query: 'photosynthesis',
          title: 'Photosynthetic pigments',
        ),
        isTrue,
      );
      expect(
        isImageRelevant(query: 'leaves', title: 'Leaf'),
        isFalse,
        reason: 'leaves/leaf — разные корни: слишком смелая нормализация',
      );
    });

    test('без метаданных кандидат не отбрасывается', () {
      expect(
        isImageRelevant(
          query: 'electric motor',
          title: null,
          description: null,
        ),
        isTrue,
        reason: 'провайдер без описаний не должен терять все картинки',
      );
    });

    test('пустой запрос не ограничивает', () {
      expect(isImageRelevant(query: '', title: 'Anything'), isTrue);
    });

    test('порог можно повысить для строгих сценариев', () {
      expect(
        isImageRelevant(
          query: 'three phase transformer winding',
          title: 'Transformer winding',
          threshold: 0.9,
        ),
        isFalse,
        reason: 'совпало 2 слова из 4 — ниже строгого порога',
      );
    });

    test('длинный запрос модели: треть слов достаточна', () {
      // Реальный случай: модель пишет 5 английских слов, а подходящая статья
      // называется коротко. С порогом 0,5 такие картинки терялись.
      expect(
        isImageRelevant(
          query: 'power factor wattmeter voltmeter ammeter',
          title: 'Power factor',
        ),
        isTrue,
        reason: '2 из 5 = 0,4 — больше трети, картинка про нужное понятие',
      );
    });

    test('одно совпадение из пяти — мало', () {
      expect(
        isImageRelevant(
          query: 'power factor wattmeter voltmeter ammeter',
          title: 'Digital wattmeter',
        ),
        isFalse,
        reason: '1 из 5 — случайное совпадение, а не тема карточки',
      );
    });

    // Итерация «Длинные вопросы, изображения и LaTeX»: порог `0.34` был
    // строже одной трети, поэтому документированное правило «1 совпадение для
    // 1–3 слов» не выполнялось: 1/3 = 0,3333 < 0,34. Из-за этого отбрасывались
    // ровно те кандидаты, для которых правило писалось.
    test('треть значимых слов — достаточно: 1 из 3', () {
      expect(
        isImageRelevant(query: 'moment force axis', title: 'Bending moment'),
        isTrue,
        reason: '1 из 3 = ровно треть — минимально достаточное совпадение',
      );
    });

    test('2 из 6 — тоже ровно треть и проходит', () {
      expect(
        isImageRelevant(
          query: 'moment force axis torque body rigid',
          title: 'Moment force',
        ),
        isTrue,
      );
    });

    test('3 из 9 — треть, граница не отбрасывается', () {
      expect(
        isImageRelevant(
          query: 'moment force axis torque body rigid shear stress strain',
          title: 'Moment force axis',
        ),
        isTrue,
      );
    });

    test('меньше трети по-прежнему отбрасывается', () {
      expect(
        isImageRelevant(
          query: 'moment force axis torque',
          title: 'Bending moment',
        ),
        isFalse,
        reason: '1 из 4 — меньше трети',
      );
    });
  });

  test('оценка релевантности лежит в 0..1', () {
    final double score = imageRelevanceScore(
      query: 'voltage current resistance',
      title: 'Voltage and current',
      description: 'Ohm law resistance measurement',
    );
    expect(score, inInclusiveRange(0, 1));
    expect(score, greaterThanOrEqualTo(kMinImageRelevance));
  });
}
