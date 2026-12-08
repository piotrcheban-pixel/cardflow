/// Каталог данных приложения и совместимость с прежним именем CardFlow.
///
/// На Windows `path_provider.getApplicationSupportDirectory()` собирает путь
/// из VERSIONINFO исполняемого файла: `%APPDATA%\<CompanyName>\<ProductName>`.
/// До ребрендинга `ProductName` был `cardflow`, после — `TEZO`, поэтому у
/// существующей установки данные оказались бы в старом каталоге. Этот модуль
/// один раз безопасно копирует их в новый каталог; старые данные не
/// удаляются.
///
/// Идентификаторы `cardflow` внутри application support (`cardflow/`,
/// `cardflow.sqlite`) сохранены как идентификаторы совместимости — их
/// переименование не улучшает бренд (путь не виден пользователю), но
/// потребовало бы второй миграции и риска для данных.
library;

import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import 'database_opener.dart';

/// Каталог компании в VERSIONINFO (не меняется ребрендингом).
const String windowsCompanyDirectoryName = 'ru.example';

/// Исторический `ProductName` Windows — имя каталога поддержки CardFlow.
const String legacyWindowsProductDirectoryName = 'cardflow';

/// Префикс временного каталога миграции внутри нового application support.
const String migrationStagingPrefix = 'cardflow.migrating-';

/// Результат подготовки каталога данных.
class AppSupportResolution {
  /// Создаёт результат.
  const AppSupportResolution({
    required this.supportDirectory,
    this.migrated = false,
    this.usedLegacyFallback = false,
  });

  /// Каталог, который нужно использовать как application support.
  final Directory supportDirectory;

  /// Данные CardFlow перенесены в новый каталог в этом запуске.
  final bool migrated;

  /// Миграция не удалась, приложение продолжает работать на старом каталоге.
  final bool usedLegacyFallback;
}

/// Разрешает каталог application support с миграцией данных Windows.
///
/// На не-Windows платформах путь данных не меняется (applicationId, bundle
/// identifier, APPLICATION_ID и DB-файл сохранены), поэтому возвращается
/// [supportDirectory] без файловых операций.
///
/// На Windows:
/// 1. если в новом каталоге уже есть БД — миграция не нужна (идемпотентность);
/// 2. если старой БД нет — это чистая установка TEZO;
/// 3. иначе старый каталог данных копируется во временный staging, проверяется
///    SHA-256 файла БД, затем staging атомарно переименовывается в целевой;
/// 4. старый каталог не удаляется ни при каком исходе;
/// 5. при сбое приложение продолжает работать на старом каталоге (fallback),
///    миграция повторится при следующем запуске.
Future<AppSupportResolution> resolveAppSupportDirectory(
  Directory supportDirectory, {
  Map<String, String>? environment,
  bool? isWindows,
  Future<void> Function(Directory source, Directory destination)? copyDirectory,
  Future<String> Function(File file)? hashFile,
  DateTime Function()? clock,
}) async {
  final bool enabled = isWindows ?? Platform.isWindows;
  if (!enabled) {
    return AppSupportResolution(supportDirectory: supportDirectory);
  }

  final String? appData = (environment ?? Platform.environment)['APPDATA'];
  if (appData == null || appData.trim().isEmpty) {
    return AppSupportResolution(supportDirectory: supportDirectory);
  }

  final Directory legacySupport = Directory(
    p.join(
      appData,
      windowsCompanyDirectoryName,
      legacyWindowsProductDirectoryName,
    ),
  );
  final Directory newData = Directory(
    p.join(supportDirectory.path, appDataDirectoryName),
  );
  final File newDatabase = File(p.join(newData.path, appDatabaseFileName));
  if (await newDatabase.exists()) {
    return AppSupportResolution(supportDirectory: supportDirectory);
  }

  final Directory legacyData = Directory(
    p.join(legacySupport.path, appDataDirectoryName),
  );
  final File legacyDatabase = File(
    p.join(legacyData.path, appDatabaseFileName),
  );
  if (!await legacyDatabase.exists()) {
    return AppSupportResolution(supportDirectory: supportDirectory);
  }

  Directory? staging;
  try {
    await _removeStaleStaging(supportDirectory);
    // Целевой каталог мог остаться пустым после прерванного запуска — его
    // нужно убрать, иначе атомарное переименование staging не удастся.
    if (await newData.exists()) {
      if (await _isEmptyDirectory(newData)) {
        await newData.delete();
      } else if (!await newDatabase.exists()) {
        // Непустой каталог без БД не перезаписываем: данные пользователя
        // важнее, продолжаем работать на старом каталоге.
        return AppSupportResolution(
          supportDirectory: legacySupport,
          usedLegacyFallback: true,
        );
      }
    }

    final DateTime now = (clock ?? DateTime.now)();
    staging = Directory(
      p.join(
        supportDirectory.path,
        '$migrationStagingPrefix${now.millisecondsSinceEpoch}',
      ),
    );
    final Future<void> Function(Directory, Directory) copy =
        copyDirectory ?? _copyDirectory;
    await copy(legacyData, staging);
    final File stagedDatabase = File(p.join(staging.path, appDatabaseFileName));
    if (!await stagedDatabase.exists()) {
      throw const FileSystemException('migration: нет файла БД в staging');
    }
    final Future<String> Function(File) digest = hashFile ?? _sha256OfFile;
    final String sourceHash = await digest(legacyDatabase);
    final String stagedHash = await digest(stagedDatabase);
    if (sourceHash != stagedHash) {
      throw const FileSystemException('migration: копия БД не совпала');
    }
    await staging.rename(newData.path);
    return AppSupportResolution(
      supportDirectory: supportDirectory,
      migrated: true,
    );
  } on Object {
    if (staging != null) {
      await _deleteQuietly(staging);
    }
    return AppSupportResolution(
      supportDirectory: legacySupport,
      usedLegacyFallback: true,
    );
  }
}

/// Удаляет незавершённые staging-каталоги прошлых запусков.
Future<void> _removeStaleStaging(Directory supportDirectory) async {
  try {
    await for (final entity in supportDirectory.list(followLinks: false)) {
      if (entity is! Directory) continue;
      final String name = p.basename(entity.path);
      if (!name.startsWith(migrationStagingPrefix)) continue;
      await _deleteQuietly(entity);
    }
  } on FileSystemException {
    // Каталог поддержки недоступен — миграция ниже сама сообщит об ошибке.
  }
}

/// Удаляет каталог, не заслоняя исходную ошибку.
Future<void> _deleteQuietly(Directory directory) async {
  try {
    if (await directory.exists()) {
      await directory.delete(recursive: true);
    }
  } on Object {
    // Чистка — best effort: важнее исходный результат миграции.
  }
}

/// Пуст ли каталог (ошибка чтения считается «не пуст»).
Future<bool> _isEmptyDirectory(Directory directory) async {
  try {
    return await directory.list(followLinks: false).isEmpty;
  } on Object {
    return false;
  }
}

/// Рекурсивно копирует [source] в [destination] (файлы и подкаталоги).
Future<void> _copyDirectory(Directory source, Directory destination) async {
  await destination.create(recursive: true);
  await for (final entity in source.list(followLinks: false)) {
    final String name = p.basename(entity.path);
    if (entity is Directory) {
      await _copyDirectory(entity, Directory(p.join(destination.path, name)));
    } else if (entity is File) {
      await entity.copy(p.join(destination.path, name));
    }
  }
}

/// SHA-256 файла потоком (без загрузки всего файла в память).
Future<String> _sha256OfFile(File file) async {
  final Digest digest = await sha256.bind(file.openRead()).first;
  return digest.toString();
}
