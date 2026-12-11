/// Сценарии eval-набора A2.3 и честный реестр `unsupported`-флагов A2.0.
library;

import 'dart:io';

import 'package:tezo/domain/text/document_format.dart';
import 'package:tezo/domain/text/document_text_normalization.dart';
import 'package:tezo/domain/text/parsed_document.dart';

/// Сценарий стенда: материал, заказ, пожелания.
class BenchScenario {
  const BenchScenario({
    required this.path,
    required this.cards,
    this.wishes,
    this.note = '',
  });

  final String path;
  final int cards;
  final String? wishes;
  final String note;
}

/// Сценарии A2.3 §1. S3 (PDF) не подключён: разбор PDF — Flutter-парсер.
const Map<String, BenchScenario> kScenarios = <String, BenchScenario>{
  'S1': BenchScenario(
    path: 'orchestration/genopt/materials/photosynthesis.txt',
    cards: 50,
    note: 'статья «Фотосинтез», 62 482 Б',
  ),
  'S0': BenchScenario(
    path: 'test/fixtures/documents/lab_works_extract.txt',
    cards: 50,
    wishes: 'Только Работа №5',
    note: 'методичка 5 работ; пожелание требует LLM-роутера, офлайн — regex',
  ),
  'S2': BenchScenario(
    path: 'orchestration/genopt/materials/owner_lab_journal.txt',
    cards: 50,
    note: 'журнал ЭиЭ, 95 239 Б',
  ),
  'S5': BenchScenario(
    path: 'orchestration/runtime/qa_methodichka.txt',
    cards: 2,
    note: 'Q/A, 422 Б',
  ),
};

/// Флаги, которые **не** выключаются в этом срезе (не инъектируемы).
///
/// R-INJ (W1.3) открыл `trivia`, `near_dup`, `max_rounds`, `top_up`,
/// `redistribute` и `concurrency`: они ушли из реестра в реальные флаги
/// (`bench.dart`). Здесь остались честные остатки: механизмов, которые стенд
/// по-прежнему не может переключить, и причина с `file:line`. CLI печатает
/// причину вместо «выключил»; механизм остаётся в прод-дефолте.
const Map<String, String> kUnsupportedFlags = <String, String>{
  'cross_doc_images':
      'лимит кросс-док картинок инъектируем (imageLimits), порог смысловой '
      'связи — нет: '
      'lib/domain/generation/plan/unit_document_images.dart:17',
  'image_catalog':
      'каталог инъектируем данными; лимит vision-частей (8) режет сам сервис: '
      'lib/api/generation/generation_images.dart:71',
  'doc_images':
      'ON/OFF инъектируем данными (ParsedDocument.images), но в offline-наборе '
      'A2.3 нет фикстуры DocumentImage: '
      'lib/domain/generation/plan/unit_document_images.dart:27',
  'repair':
      'раунд починки P6 генератор юнитов не реализует (production drop-only): '
      'lib/api/generation/unit_cards_generator.dart:120',
  'expanded_retry':
      'лимит expanded-повторов на эпизод не открыт: '
      'lib/domain/generation/acceptance/round_loop.dart:354',
  'top_up_rate':
      'коэффициент добора 0.3…1.0 статический (инъектируем только кап): '
      'lib/domain/generation/acceptance/round_loop.dart:447',
  'batching':
      'партия запроса (25 карточек) не передаётся: '
      'lib/api/generation/cards_part_generator.dart:37',
  'repair_limit':
      'лимит раунда починки (1 на волну) не открыт: '
      'lib/domain/generation/acceptance/round_loop.dart:363',
  'critic_model':
      'критик идёт на аккаунте генерации, отдельной модели нет: '
      'lib/api/generation/generation_p_path.dart:560',
  'prompt:gen-ru-v14':
      'версии v14 в дереве нет: lib/api/prompts/system_prompt.dart:26',
  'mode:live':
      'live-вызовы запрещены брифом A2.1 (ключ DEEPSEEK_API_KEY); реальный '
      'транспорт — lib/api/http/generation_http_client.dart:30',
};

/// Сценарий по id; неизвестный id — **явный отказ**, а не откат на S1 (m3).
BenchScenario benchmarkScenario(String id) {
  final BenchScenario? scenario = kScenarios[id];
  if (scenario != null) return scenario;
  throw UnsupportedError(
    'CB_SCENARIO=$id не поддержан; известны: ${kScenarios.keys.join(', ')}. '
    'S3 (PDF) требует Flutter-парсер документа (A2.1 §9.7)',
  );
}

/// Читает `.txt` как [ParsedDocument] с одним разделом (парсеры не участвуют).
ParsedDocument loadTextDocument(String path) {
  final String text = normalizeDocumentText(File(path).readAsStringSync());
  return ParsedDocument(
    format: DocumentFormat.txt,
    fileName: path.split(RegExp(r'[/\\]')).last,
    text: text,
    sections: <ParsedSection>[ParsedSection(start: 0, end: text.length)],
  );
}
