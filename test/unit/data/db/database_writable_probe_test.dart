// Проба доступности записи БД при открытии (ADR-059).
//
// Приложение должно честно сказать «папка данных только для чтения», а не
// падать позже на первой записи общим текстом «хранилище недоступно».
// Проверка идёт на **настоящем** read-only файле (атрибут Windows / права 444),
// SQLite при этом открывается read-only и отказывает на `BEGIN IMMEDIATE`.
import 'dart:io';

import 'package:drift/drift.dart' show QueryRow;
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:cardflow/data/db/app_database.dart';
import 'package:cardflow/data/db/database_opener.dart';

import '../../../helpers/file_permissions.dart';

void main() {
  late Directory base;

  setUp(() async {
    base = await Directory.systemTemp.createTemp('cardflow_write_probe_');
  });

  tearDown(() async {
    if (base.existsSync()) await base.delete(recursive: true);
  });

  /// Файл БД production-пути внутри [base].
  File databaseFile() =>
      File(p.join(base.path, appDataDirectoryName, appDatabaseFileName));

  test('записываемая БД: проба не сообщает read-only', () async {
    final AppDatabase database = await openAppDatabase(baseDirectory: base);
    await database.close();

    expect(isDatabaseReadOnly(databaseFile()), isFalse);
  });

  test('read-only файл: проба true, а открытие БД всё ещё удаётся', () async {
    final AppDatabase database = await openAppDatabase(baseDirectory: base);
    await database.close();
    final File file = databaseFile();
    await setFileReadOnly(file, readOnly: true);

    expect(isDatabaseReadOnly(file), isTrue);

    // Открытие не падает: чтение библиотеки остаётся доступным, а о
    // невозможности записи приложение предупреждает (ADR-059 §4).
    final OpenedDatabase opened = await openAppDatabaseWithRecovery(
      baseDirectory: base,
    );
    addTearDown(opened.database.close);
    expect(opened.storageReadOnly, isTrue);
    final QueryRow version = await opened.database
        .customSelect('PRAGMA user_version')
        .getSingle();
    expect(version.read<int>('user_version'), AppDatabase.currentSchemaVersion);
  });

  test('нет файла: проба не пугает пользователя read-only', () async {
    expect(isDatabaseReadOnly(databaseFile()), isFalse);
  });
}
