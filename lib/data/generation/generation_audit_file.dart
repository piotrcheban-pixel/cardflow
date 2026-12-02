/// Файловый приёмник видимого журнала диагностики генерации (ADR-073).
///
/// Журнал всё равно доступен на экране «Диагностика генерации»; файл нужен для
/// десктопа и для случаев, когда приложение перезапустили. Ошибки записи
/// проглатываются: диагностика не должна ломать генерацию.
library;

import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Имя файла журнала в каталоге поддержки приложения.
const String generationAuditLogFileName = 'generation-diagnostics.log';

/// Путь к файлу журнала (создаётся лениво при первой записи).
Future<String> generationAuditLogFilePath() async {
  final Directory base = await getApplicationSupportDirectory();
  return '${base.path}${Platform.pathSeparator}$generationAuditLogFileName';
}

/// Последовательный файловый sink: записи не перемешиваются между собой.
class GenerationAuditFileSink {
  Future<void> _queue = Future<void>.value();

  /// Ставит строку в очередь записи.
  void write(String line) {
    _queue = _queue.then((_) async {
      try {
        final String path = await generationAuditLogFilePath();
        final File file = File(path);
        await file.parent.create(recursive: true);
        await file.writeAsString('$line\n', mode: FileMode.append, flush: true);
      } on Object {
        // Нет прав/места — журнал остаётся в памяти/на экране.
      }
    });
  }

  /// Дожидается записи очереди (для тестов/корректного закрытия).
  Future<void> flush() => _queue;
}
