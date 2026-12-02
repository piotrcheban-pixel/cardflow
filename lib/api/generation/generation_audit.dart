/// Всегда-включённый журнал диагностики генерации (ADR-073).
///
/// В отличие от debug-only [GenerationDiagnostics] (ADR-024), этот журнал
/// работает и в release: владелец должен видеть, почему LLM-роутер не сузил
/// материал. Тела запросов/ключи не пишутся; сырой **ответ** роутера пишется по
/// запросу владельца (диагностика), с редактированием секретоподобных значений
/// и ограничением длины. Журнал живёт в памяти и дополнительно отдаётся в
/// файловый sink (экран «Диагностика генерации»).
library;

import 'dart:async';

import 'package:cardflow/api/http/log_redaction.dart';

/// Уровень записи журнала.
enum GenerationAuditLevel { info, warning, error }

/// Одна запись журнала.
class GenerationAuditEntry {
  /// Создаёт запись.
  const GenerationAuditEntry({
    required this.time,
    required this.stage,
    required this.message,
    this.details,
    this.level = GenerationAuditLevel.info,
  });

  /// Время события.
  final DateTime time;

  /// Этап/подсистема (`run`, `path`, `router`, `plan`, `provider`, `critic`).
  final String stage;

  /// Короткое сообщение.
  final String message;

  /// Подробности: сырой JSON/текст ошибки; могут отсутствовать.
  final String? details;

  /// Уровень.
  final GenerationAuditLevel level;

  /// Время для списка (`HH:mm:ss`).
  String get timeLabel {
    String two(int value) => value.toString().padLeft(2, '0');
    return '${two(time.hour)}:${two(time.minute)}:${two(time.second)}';
  }

  /// Строка для файла/буфера обмена.
  String get formatted {
    final String head =
        '${time.toIso8601String()} [$stage/${level.name}] $message';
    final String? body = details;
    return body == null || body.isEmpty ? head : '$head\n$body';
  }
}

/// Максимальная длина подробностей в журнале.
const int kGenerationAuditMaxDetail = 8000;

/// Максимальная длина сообщения.
const int kGenerationAuditMaxMessage = 1000;

/// Кольцевой журнал диагностики генерации.
class GenerationAuditLog {
  /// Создаёт журнал.
  ///
  /// [onLine] — файловый sink; [clock] инжектируется в тестах.
  GenerationAuditLog({
    this.maxEntries = 300,
    this.onLine,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  /// Сколько записей хранить; старые вытесняются.
  final int maxEntries;

  /// Приёмник строк (файл/консоль); ошибки приёмника не должны ломать генерацию.
  final void Function(String line)? onLine;

  final DateTime Function() _clock;
  final List<GenerationAuditEntry> _entries = <GenerationAuditEntry>[];
  final StreamController<void> _changes = StreamController<void>.broadcast();

  /// Поток изменений для UI.
  Stream<void> get changes => _changes.stream;

  /// Записи в порядке добавления.
  List<GenerationAuditEntry> get entries =>
      List<GenerationAuditEntry>.unmodifiable(_entries);

  /// Добавляет запись и уведомляет слушателей/файловый sink.
  void add({
    required String stage,
    required String message,
    String? details,
    GenerationAuditLevel level = GenerationAuditLevel.info,
  }) {
    final GenerationAuditEntry entry = GenerationAuditEntry(
      time: _clock(),
      stage: _sanitize(stage, maxLength: 40),
      message: _sanitize(message, maxLength: kGenerationAuditMaxMessage),
      details: details == null
          ? null
          : _sanitize(details, maxLength: kGenerationAuditMaxDetail),
      level: level,
    );
    _entries.add(entry);
    while (_entries.length > maxEntries) {
      _entries.removeAt(0);
    }
    _changes.add(null);
    try {
      onLine?.call(entry.formatted);
    } on Object {
      // Журналирование не должно отменять генерацию.
    }
  }

  /// Очищает журнал.
  void clear() {
    if (_entries.isEmpty) return;
    _entries.clear();
    _changes.add(null);
  }

  /// Текст всех записей для буфера обмена/файла.
  String allText() =>
      _entries.map((GenerationAuditEntry e) => e.formatted).join('\n\n');

  /// Освобождает поток (провайдер при закрытии).
  void dispose() {
    unawaited(_changes.close());
  }

  static String _sanitize(String value, {required int maxLength}) {
    var text = value
        .replaceAll(RegExp(r'[\u0000-\u001F\u007F]+'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    text = redactSecretsInText(text);
    if (text.length <= maxLength) return text;
    return '${text.substring(0, maxLength)}…';
  }
}
