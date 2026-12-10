/// Debug-диагностика ответов провайдеров генерации (ADR-024, итерация 7.10).
///
/// Тела запросов не логируются никогда; тело **ответа** пишется только в
/// debug/профиле, только по запросу диагностики (ошибка провайдера или разбор
/// ответа модели) и только через sink. В release-сборке методы — no-op.
/// Значения ключей и секретоподобные фрагменты редактируются, длина ограничена.
library;

import 'dart:convert';
import 'dart:developer' as developer;

import 'package:tezo/api/http/log_redaction.dart';
import 'package:tezo/domain/generation/acceptance/round_result.dart';
import 'package:tezo/domain/generation/generation_error.dart';
import 'package:tezo/domain/generation/token_accounting.dart';

/// Включена ли диагностика по умолчанию (выключена в release).
const bool kGenerationDiagnosticsEnabled = !bool.fromEnvironment(
  'dart.vm.product',
);

/// Максимальная длина диагностического сообщения.
const int kGenerationDiagnosticsMaxLength = 2000;

/// Редактирует и обрезает диагностический текст.
///
/// Управляющие символы схлопываются в пробелы, секретоподобные значения
/// редактируются единым санитайзером `redactSecretsInText` (заголовки
/// `Authorization`/`x-api-key`, `Bearer`-значения, токены известных форматов,
/// секретные query-параметры `?key=`), длина ограничивается. Тело запроса
/// здесь оказаться не должно: оно не логируется вообще.
String redactedDiagnosticText(
  String text, {
  int maxLength = kGenerationDiagnosticsMaxLength,
}) {
  var value = text
      .replaceAll(RegExp(r'[\u0000-\u001F\u007F]+'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  value = redactSecretsInText(value);
  if (value.length <= maxLength) return value;
  return '${value.substring(0, maxLength)}…';
}

/// Приёмник диагностических строк.
typedef GenerationDiagnosticsSink = void Function(String message);

/// Диагностика ответов провайдеров (debug-only, ADR-024).
class GenerationDiagnostics {
  /// Создаёт диагностику.
  const GenerationDiagnostics({
    this.enabled = kGenerationDiagnosticsEnabled,
    this.sink,
  });

  /// Включена ли запись (в release всегда `false`).
  final bool enabled;

  /// Приёмник сообщений; `null` — `dart:developer.log`.
  final GenerationDiagnosticsSink? sink;

  /// Тело ошибки провайдера (статус + редактированный фрагмент ответа).
  void apiError({int? statusCode, Object? body}) {
    if (!enabled) return;
    final String status = statusCode == null
        ? 'HTTP без статуса'
        : 'HTTP $statusCode';
    final String? text = _bodyText(body);
    _write(
      text == null
          ? 'Генерация: ошибка провайдера ($status)'
          : 'Генерация: ошибка провайдера ($status), ответ: $text',
    );
  }

  /// Сырой ответ модели (JSON карточек) — для проверки полей вроде `image_query`.
  void modelResponse(String rawJson) {
    if (!enabled) return;
    final String trimmed = rawJson.trim();
    if (trimmed.isEmpty) return;
    _write('Генерация: ответ модели: ${redactedDiagnosticText(trimmed)}');
  }

  /// Итог поиска иллюстрации по `image_query` (итерация 7.10).
  void imageSearch({required String query, required String outcome}) {
    if (!enabled) return;
    final String safeQuery = redactedDiagnosticText(query, maxLength: 120);
    _write(
      'Генерация: картинка по запросу "$safeQuery": '
      '${redactedDiagnosticText(outcome, maxLength: 300)}',
    );
  }

  /// Оборванный ответ модели: сколько полных карточек удалось спасти (TASK 04).
  ///
  /// Только числа: ни текста материалов, ни тела ответа.
  void partialResponse({required int keptCards, required int rawLength}) {
    if (!enabled) return;
    _write(
      'Генерация: ответ оборван по лимиту вывода: спасено $keptCards '
      'карточек из тела $rawLength симв.',
    );
  }

  /// Итог запуска генерации (TASK 04): запрошено/создано и причины недобора.
  ///
  /// Только числа: сколько партий упало, сколько оборвано по лимиту вывода,
  /// сколько карточек спасено, сколько раз не удалось разрешить картинку.
  /// Тексты материалов и ответы модели сюда не попадают.
  void runSummary({
    required int requested,
    required int created,
    required int chunks,
    required int failedChunks,
    required int truncatedChunks,
    required int salvagedCards,
    required int imageResolveFailures,
    required int exhaustedSections,
    int triviaDropped = 0,
  }) {
    if (!enabled) return;
    _write(
      'Генерация: итог: запрошено=$requested, создано=$created, '
      'партий=$chunks, упало=$failedChunks, оборвано=$truncatedChunks, '
      'спасено=$salvagedCards, сбоев картинок=$imageResolveFailures, '
      'исчерпанных разделов=$exhaustedSections, '
      'служебных отброшено=$triviaDropped',
    );
  }

  /// Служебная карточка отброшена (итерация «Качество карточек и изображения»).
  ///
  /// Пишется причина и начало вопроса (до 120 символов): по ней видно, какое
  /// именно правило `card_trivia.dart` сработало. Тело ответа модели не
  /// пишется.
  void cardTriviaDropped({required String reason, required String front}) {
    if (!enabled) return;
    _write(
      'Генерация: служебная карточка отброшена ($reason): '
      '"${redactedDiagnosticText(front, maxLength: 120)}"',
    );
  }

  /// Метрики прогона (TASK «Срез 9», п. 4): yield, acceptance/duplicate rate,
  /// покрытие единиц, запросы на 10 карточек, p50/p95 батча.
  ///
  /// Только числа и машинные коды: ни текстов материалов, ни цитат, ни ключей.
  void runMetrics(Map<String, Object?> metrics) {
    if (!enabled) return;
    final StringBuffer buffer = StringBuffer('Генерация: метрики:');
    for (final MapEntry<String, Object?> entry in metrics.entries) {
      final Object? value = entry.value;
      if (value == null) continue;
      if (value is Map) continue;
      buffer.write(' ${entry.key}=$value;');
    }
    _write(buffer.toString());
  }

  /// Сводка калибровки токенов (TASK 03): оценка vs фактический `usage`.
  ///
  /// Пишутся только числа/отношения и версия оценщика; тексты материалов и
  /// ключи сюда не попадают. `usage` одного запроса не экстраполируется.
  void tokenCalibration(TokenCalibrationReport report) {
    if (!enabled) return;
    final StringBuffer buffer = StringBuffer(
      'Генерация: калибровка токенов: $report',
    );
    for (final TokenCalibrationSample sample in report.samples) {
      final double? ratio = sample.inputRatio;
      if (ratio == null) continue;
      // Подробности только при заметном расхождении: не засорять консоль.
      if (ratio >= 0.8 && ratio <= 1.2) continue;
      buffer.write(
        '\n  фрагмент ${sample.chunkIndex}, попытка ${sample.attempt}: '
        'план ${sample.plannedInput.tokens ?? '?'}, '
        'запрос ${sample.requestInput.tokens ?? '?'}, '
        'факт ${sample.actualInput.tokens ?? '?'} '
        '(x${ratio.toStringAsFixed(2)})',
      );
    }
    _write(buffer.toString());
  }

  /// Сводка плана (ADR-040 §8): стратегия, части, партии, заказ, калибровка.
  ///
  /// Только числа и имена режимов — без текстов материалов и ключей.
  void planSummary({
    required String strategy,
    required int parts,
    required int batches,
    required int requestedCards,
    required int achievableCards,
    required bool calibrated,
  }) {
    if (!enabled) return;
    _write(
      'Генерация: план: стратегия=$strategy, частей=$parts, '
      'партий=$batches, заказ=$requestedCards, достижимо=$achievableCards, '
      'калибровка=${calibrated ? 'применена' : 'нет'}',
    );
  }

  /// Результат нативного подсчёта входа (7.18.1 §2.2).  ///
  /// Только источник/код/число: тело запроса и ключи сюда не попадают.
  void tokenCount({required String source, int? tokens, String? errorCode}) {
    if (!enabled) return;
    final StringBuffer buffer = StringBuffer(
      'Генерация: count_tokens: источник=',
    )..write(redactedDiagnosticText(source, maxLength: 80));
    if (tokens != null) buffer.write(', токенов=$tokens');
    if (errorCode != null) {
      buffer.write(
        ', ошибка=${redactedDiagnosticText(errorCode, maxLength: 80)}',
      );
    }
    _write(buffer.toString());
  }

  /// Ограничение материала пожеланиями (`<wishes>`, итерация «Строгая
  /// фильтрация»).
  ///
  /// Только числа разделов и фраза ограничения: текста материала здесь нет.
  /// Строка отвечает на вопрос «почему модель увидела только часть журнала»
  /// и на «почему фильтр не сработал» — это разные состояния.
  void wishesScope({required String outcome}) {
    if (!enabled) return;
    _write(
      'Генерация: wishes: ${redactedDiagnosticText(outcome, maxLength: 240)}',
    );
  }

  /// Перепланирование после переполнения контекста/413 (7.18.1 §2.3).
  ///
  /// Только код ошибки, число частей и уменьшенный бюджет — без материалов.
  void recovery({
    required String errorCode,
    required int parts,
    required int budgetTokens,
  }) {
    if (!enabled) return;
    _write(
      'Генерация: перепланирование: code=$errorCode, частей=$parts, '
      'бюджет=$budgetTokens',
    );
  }

  /// Участие изображения в запросе (TASK 03, раздел 6): передано/только каталог.
  void imageParticipation({required String outcome}) {
    if (!enabled) return;
    _write(
      'Генерация: изображения: '
      '${redactedDiagnosticText(outcome, maxLength: 400)}',
    );
  }

  /// Причина падения фрагмента (fix-gen, Д6): только машинные коды, без
  /// текста материалов, без ключей.
  void fragmentFailure({
    required int chunkIndex,
    required int chunkCount,
    required String errorCode,
    required String reason,
    bool retryable = true,
  }) {
    if (!enabled) return;
    _write(
      'Генерация: фрагмент $chunkIndex из $chunkCount упал: '
      'code=$errorCode, reason=$reason, retryable=$retryable',
    );
  }

  /// Непредвиденный сбой вне модели (хранилище, UI-проводка).
  ///
  /// Пишется только операция и тип исключения: текст исключения может
  /// содержать путь или фрагмент ответа провайдера, поэтому в лог не идёт.
  void unexpectedFailure({
    required String operation,
    required String errorType,
  }) {
    if (!enabled) return;
    _write(
      'Генерация: непредвиденная ошибка ($operation): '
      '${redactedDiagnosticText(errorType, maxLength: 120)}',
    );
  }

  /// Сбой локального хранилища: действие и **настоящий** текст системной
  /// ошибки (ADR-059).
  ///
  /// До итерации «Фикс сохранения данных генерации» причина сбоя оставалась
  /// только в `GenerationException.details` и до лога не доходила: пользователь
  /// видел общую строку «хранилище недоступно», а диагност — ничего. Здесь
  /// пишется текст исключения (`attempt to write a readonly database`,
  /// `Access is denied`, ...), потому что именно он отличает права от места и
  /// блокировки БД. Только debug (ADR-024): в release метод — no-op, секреты
  /// редактируются.
  void storageFailure({required String action, required Object error}) {
    if (!enabled) return;
    final String details = error is GenerationException
        ? error.details ?? error.toString()
        : error.toString();
    _write(
      'Генерация: сбой локального хранилища ('
      '${redactedDiagnosticText(action, maxLength: 120)}): '
      '${redactedDiagnosticText(details)}',
    );
  }

  /// Стоимость раунда семантического критика P6: токены входа/выхода.
  ///
  /// S3-A3: `пропущено` — карточки, которые не пошли критику, потому что
  /// происхождение подтверждено дословно и признаков риска нет. Только числа и
  /// итоги: текстов карточек, материалов и ключей здесь нет. В release/
  /// выключенной диагностике — no-op.
  void criticRound(GenerationRoundResult result) {
    if (!enabled) return;
    _write(
      'Генерация: критик: запросов=${result.criticRequests}, '
      'вход=${result.criticPromptTokens}, '
      'выход=${result.criticCompletionTokens}, '
      'пропущено=${result.criticSkipped}, '
      'восстановлено=${result.criticRestored}, '
      'подтверждено=${result.criticDropped}, '
      'починок=${result.repairRequests}, '
      'отклонено починкой=${result.repairDropped}, '
      'breaker=${result.criticUnreliable ? 'да' : 'нет'}',
    );
  }

  /// Записывает сообщение в приёмник (лейзи-`dart:developer.log`).
  void _write(String message) {
    final GenerationDiagnosticsSink? target = sink;
    if (target != null) {
      target(message);
      return;
    }
    developer.log(message, name: 'tezo.generation');
  }

  /// Текст тела ответа: строка как есть, объект — JSON; `null` — пусто.
  static String? _bodyText(Object? body) {
    if (body == null) return null;
    String text;
    if (body is String) {
      text = body;
    } else {
      try {
        text = jsonEncode(body);
      } on Object {
        text = body.toString();
      }
    }
    final String redacted = redactedDiagnosticText(text);
    return redacted.isEmpty ? null : redacted;
  }
}
