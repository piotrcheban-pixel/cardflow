// Управление атрибутом «только чтение» у файла в тестах.
//
// ADR-059 требует проверить поведение на **настоящей** недоступной записи, а не
// на подменённом исключении: Windows-атрибут `ReadOnly` и POSIX-права `444`
// заставляют SQLite открыть файл read-only (проверено: запись падает
// `attempt to write a readonly database`).
import 'dart:io';

/// Делает [file] доступным только для чтения (или возвращает запись).
///
/// Бросает [StateError], если ОС не применила атрибут: молча «зелёный» тест на
/// самом деле не проверял бы недоступность записи.
Future<void> setFileReadOnly(File file, {required bool readOnly}) async {
  final ProcessResult result = Platform.isWindows
      ? await Process.run('attrib', <String>[readOnly ? '+R' : '-R', file.path])
      : await Process.run('chmod', <String>[
          readOnly ? '444' : '644',
          file.path,
        ]);
  if (result.exitCode != 0) {
    throw StateError(
      'Не удалось изменить права файла ${file.path}: '
      '${result.exitCode} ${result.stdout} ${result.stderr}',
    );
  }
}
