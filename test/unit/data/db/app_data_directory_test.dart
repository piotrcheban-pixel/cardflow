import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:tezo/data/db/app_data_directory.dart';
import 'package:tezo/data/db/database_opener.dart';

/// Миграция каталога данных Windows CardFlow → TEZO (ADR-083).
void main() {
  late Directory temp;
  late Directory appData;
  late Directory newSupport;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('tezo_app_data_test_');
    appData = Directory(p.join(temp.path, 'appdata'));
    newSupport = Directory(p.join(temp.path, 'Roaming', 'ru.example', 'TEZO'));
    await newSupport.create(recursive: true);
  });

  tearDown(() async {
    if (await temp.exists()) {
      await temp.delete(recursive: true);
    }
  });

  Directory legacySupport() => Directory(
    p.join(
      appData.path,
      windowsCompanyDirectoryName,
      legacyWindowsProductDirectoryName,
    ),
  );

  Directory legacyData() =>
      Directory(p.join(legacySupport().path, appDataDirectoryName));

  Directory newData() =>
      Directory(p.join(newSupport.path, appDataDirectoryName));

  Future<File> seedLegacy({
    List<int> databaseBytes = const <int>[1, 2, 3, 4],
  }) async {
    final Directory data = legacyData();
    await data.create(recursive: true);
    final File database = File(p.join(data.path, appDatabaseFileName));
    await database.writeAsBytes(databaseBytes);
    final File media = File(p.join(data.path, 'media', 'image-1.png'));
    await media.create(recursive: true);
    await media.writeAsBytes(const <int>[9, 8, 7]);
    return database;
  }

  Future<AppSupportResolution> resolve({
    Future<void> Function(Directory, Directory)? copyDirectory,
    Future<String> Function(File)? hashFile,
    DateTime Function()? clock,
  }) {
    return resolveAppSupportDirectory(
      newSupport,
      environment: <String, String>{'APPDATA': appData.path},
      isWindows: true,
      copyDirectory: copyDirectory,
      hashFile: hashFile,
      clock: clock,
    );
  }

  List<String> entryNames(Directory directory) => directory
      .listSync()
      .map((FileSystemEntity entity) => p.basename(entity.path))
      .toList();

  test('копирует данные CardFlow в каталог TEZO и не удаляет старые', () async {
    final File legacyDatabase = await seedLegacy();

    final AppSupportResolution result = await resolve();

    expect(result.migrated, isTrue);
    expect(result.usedLegacyFallback, isFalse);
    expect(result.supportDirectory.path, newSupport.path);
    final File migrated = File(p.join(newData().path, appDatabaseFileName));
    expect(await migrated.readAsBytes(), await legacyDatabase.readAsBytes());
    expect(
      await File(p.join(newData().path, 'media', 'image-1.png')).exists(),
      isTrue,
    );
    // Старый каталог не удаляется: он остаётся страховкой.
    expect(await legacyDatabase.exists(), isTrue);
    expect(
      entryNames(newSupport)
          .where((String name) => name.startsWith(migrationStagingPrefix)),
      isEmpty,
    );
  });

  test('идемпотентна: существующая БД TEZO не перезаписывается', () async {
    await seedLegacy(databaseBytes: const <int>[1, 1, 1]);
    final Directory data = newData();
    await data.create(recursive: true);
    final File current = File(p.join(data.path, appDatabaseFileName));
    await current.writeAsBytes(const <int>[7, 7, 7]);

    final AppSupportResolution result = await resolve();

    expect(result.migrated, isFalse);
    expect(await current.readAsBytes(), const <int>[7, 7, 7]);
  });

  test('чистая установка TEZO: старого каталога нет — миграции нет', () async {
    final AppSupportResolution result = await resolve();

    expect(result.migrated, isFalse);
    expect(result.usedLegacyFallback, isFalse);
    expect(result.supportDirectory.path, newSupport.path);
    expect(await newData().exists(), isFalse);
  });

  test('прерванная миграция: staging прошлого запуска удаляется', () async {
    await seedLegacy();
    final Directory stale = Directory(
      p.join(newSupport.path, '${migrationStagingPrefix}1'),
    );
    await stale.create(recursive: true);
    await File(p.join(stale.path, appDatabaseFileName))
        .writeAsBytes(const <int>[0]);

    final AppSupportResolution result = await resolve(
      clock: () => DateTime.fromMillisecondsSinceEpoch(123),
    );

    expect(result.migrated, isTrue);
    expect(await stale.exists(), isFalse);
    expect(
      await File(p.join(newData().path, appDatabaseFileName)).exists(),
      isTrue,
    );
  });

  test('пустой целевой каталог не блокирует переименование staging', () async {
    await seedLegacy();
    await newData().create(recursive: true);

    final AppSupportResolution result = await resolve();

    expect(result.migrated, isTrue);
    expect(
      await File(p.join(newData().path, appDatabaseFileName)).exists(),
      isTrue,
    );
  });

  test(
    'сбой копирования: приложение продолжает работать на старом каталоге',
    () async {
      final File legacyDatabase = await seedLegacy();

      final AppSupportResolution result = await resolve(
        copyDirectory: (Directory source, Directory destination) async {
          throw const FileSystemException('нет места');
        },
      );

      expect(result.migrated, isFalse);
      expect(result.usedLegacyFallback, isTrue);
      expect(result.supportDirectory.path, legacySupport().path);
      expect(await legacyDatabase.exists(), isTrue);
      expect(await newData().exists(), isFalse);
    },
  );

  test(
    'несовпадение SHA-256 копии: миграция отменяется, старые данные целы',
    () async {
      final File legacyDatabase = await seedLegacy();

      final AppSupportResolution result = await resolve(
        copyDirectory: (Directory source, Directory destination) async {
          await destination.create(recursive: true);
          await File(p.join(destination.path, appDatabaseFileName))
              .writeAsBytes(const <int>[5, 5, 5]);
        },
      );

      expect(result.migrated, isFalse);
      expect(result.usedLegacyFallback, isTrue);
      expect(result.supportDirectory.path, legacySupport().path);
      expect(await legacyDatabase.exists(), isTrue);
      expect(
        entryNames(newSupport)
            .where((String name) => name.startsWith(migrationStagingPrefix)),
        isEmpty,
      );
    },
  );

  test(
    'не-Windows платформа: каталог не меняется и файлы не копируются',
    () async {
      await seedLegacy();

      final AppSupportResolution result = await resolveAppSupportDirectory(
        newSupport,
        environment: <String, String>{'APPDATA': appData.path},
        isWindows: false,
      );

      expect(result.migrated, isFalse);
      expect(result.usedLegacyFallback, isFalse);
      expect(result.supportDirectory.path, newSupport.path);
      expect(await newData().exists(), isFalse);
    },
  );

  test('непустой целевой каталог без БД не перезаписывается', () async {
    await seedLegacy();
    final Directory data = newData();
    await data.create(recursive: true);
    final File foreign = File(p.join(data.path, 'user-file.txt'));
    await foreign.writeAsString('данные пользователя');

    final AppSupportResolution result = await resolve();

    expect(result.migrated, isFalse);
    expect(result.usedLegacyFallback, isTrue);
    expect(await foreign.readAsString(), 'данные пользователя');
  });
}
