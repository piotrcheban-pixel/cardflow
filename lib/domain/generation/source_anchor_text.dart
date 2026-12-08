/// Якорь «Почему?»: дословный фрагмент материала, на котором стоит карточка.
///
/// Production-путь (P-пайплайн) **не генерирует** якорь заново и не берёт
/// соседний текст: единственный достоверный фрагмент — проверенная цитата
/// `sourceExcerpt`. Её нормализует и сверяет с текстом своего юнита
/// `CardContentValidator` (SPEC A8.4: пробелы схлопываются, цитата обязана
/// встречаться в исходном тексте; не встречается — обнуляется), а стадия
/// приёмки `SourceProvenanceStage` дополнительно проверяет, что цитата взята из
/// **своего** юнита, а не из чужого. Поэтому якорь — та же проверенная цитата,
/// а не пересказ, не имя файла и не шестой текст вопроса/ответа.
///
/// Якорь — представление предпросмотра: в JSON черновика не пишется. После
/// перезапуска он восстанавливается из сохранённой цитаты и текста юнита плана
/// (P7), поэтому старые черновики не теряют «Почему?».
library;

import 'package:tezo/domain/generation/generated_card.dart';
import 'package:tezo/domain/generation/plan/unit.dart';

/// Символы, которые схлопываются в одиночный пробел (как в A8.4).
final RegExp _spaceRun = RegExp(r'\s+');

String _collapseSpaces(String value) => value.replaceAll(_spaceRun, ' ').trim();

/// Проверенный фрагмент исходного материала для листа «Почему?».
///
/// Возвращает цитату, только если она (после схлопывания пробелов) дословно
/// входит в [sourceText]; иначе `null` — выдуманный или соседний текст не
/// подставляется, а действие «Почему?» остаётся недоступным.
String? verifiedSourceAnchorText({
  required String? sourceExcerpt,
  required String sourceText,
}) {
  final String? excerpt = sourceExcerpt;
  if (excerpt == null || excerpt.trim().isEmpty) return null;
  final String normalizedSource = _collapseSpaces(sourceText);
  if (normalizedSource.isEmpty) return null;
  final String normalizedExcerpt = _collapseSpaces(excerpt);
  if (normalizedExcerpt.isEmpty ||
      !normalizedSource.contains(normalizedExcerpt)) {
    return null;
  }
  return normalizedExcerpt;
}

/// Заголовок раздела юнита, к которому относится якорь.
///
/// `null` — у юнита нет собственного заголовка: `UnitBuilder` кладёт имя файла
/// в `headingPath` как запасной вариант, и показывать его как «раздел»
/// означало бы привязать карточку к неправильному разделу документа.
String? sourceAnchorSectionOf(Unit unit) {
  final List<String> path = unit.headingPath;
  if (path.isEmpty) return null;
  final String last = path.last.trim();
  if (last.isEmpty) return null;
  if (path.length == 1 && last == unit.fileName.trim()) return null;
  return last;
}

/// Копия [card] с проверенным якорем и разделом своего юнита.
///
/// Если достоверного фрагмента нет, карточка возвращается без изменений:
/// `sourceAnchorText` остаётся `null`, и «Почему?» для неё недоступна.
GeneratedCard withVerifiedSourceAnchor(GeneratedCard card, Unit unit) {
  final String? anchor = verifiedSourceAnchorText(
    sourceExcerpt: card.sourceExcerpt,
    sourceText: unit.text,
  );
  if (anchor == null) return card;
  return card.copyWith(
    sourceAnchorText: anchor,
    sourceAnchorSection: sourceAnchorSectionOf(unit),
  );
}
