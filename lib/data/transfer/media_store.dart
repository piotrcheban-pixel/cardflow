import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import 'package:cardflow/domain/cards/media_metadata.dart';

/// Хранилище медиафайлов приложения (каталог `media/`).
///
/// Контракт конструктора: `MediaStore(Directory rootDirectory)`. Публичные
/// методы принимают **относительный** путь внутри корневого каталога
/// (например `media/<id>` или `<deckId>/<id>`). Любая попытка выйти за корень
/// (`..`, абсолютный путь, другой диск) отклоняется `ArgumentError`.
///
/// Запись атомарна: байты пишутся во временный файл в том же каталоге и затем
/// переименовываются на место, поэтому при сбое не остаётся частичного файла.
///
/// С 7.14 рядом с файлом может лежать побочный JSON `<путь>.meta.json`
/// с атрибуцией и флагом заглушки (`MediaMetadata`); он не считается медиа.
class MediaStore {
  /// Создаёт хранилище с корневым каталогом.
  MediaStore(this.rootDirectory);

  /// Корневой каталог медиа (создаётся при записи).
  final Directory rootDirectory;

  /// Суффикс побочного файла метаданных.
  static const String metadataSuffix = '.meta.json';

  static final RegExp _windowsDrive = RegExp(r'^[A-Za-z]:');
  static int _tempSequence = 0;

  /// Читает медиа по относительному пути; `null`, если файла нет.
  Future<Uint8List?> readMedia(String relativePath) async {
    final file = _fileFor(relativePath);
    if (!await file.exists()) {
      return null;
    }
    return file.readAsBytes();
  }

  /// Записывает медиа по относительному пути (создаёт каталоги).
  Future<void> writeMedia({
    required String relativePath,
    required Uint8List bytes,
  }) async {
    final file = _fileFor(relativePath);
    await file.parent.create(recursive: true);
    final temp = File(
      p.join(file.parent.path, '${_tempPrefix()}${_nextSequence()}'),
    );
    try {
      await temp.writeAsBytes(bytes, flush: true);
      await temp.rename(file.path);
    } finally {
      if (await temp.exists()) {
        await temp.delete();
      }
    }
  }

  /// Перечисляет относительные пути реальных файлов медиа для GC.
  Future<List<String>> listMedia() async {
    final mediaDirectory = Directory(p.join(rootDirectory.path, 'media'));
    if (!await mediaDirectory.exists()) return <String>[];
    final paths = <String>[];
    await for (final entity in mediaDirectory.list(
      recursive: true,
      followLinks: false,
    )) {
      if (entity is! File ||
          p.basename(entity.path).startsWith(_tempPrefix()) ||
          entity.path.endsWith(metadataSuffix)) {
        continue;
      }
      paths.add(
        p.relative(entity.path, from: rootDirectory.path).replaceAll('\\', '/'),
      );
    }
    paths.sort();
    return List<String>.unmodifiable(paths);
  }

  /// Перечисляет относительные пути побочных файлов метаданных (`…meta.json`).
  Future<List<String>> listMetadata() async {
    final mediaDirectory = Directory(p.join(rootDirectory.path, 'media'));
    if (!await mediaDirectory.exists()) return <String>[];
    final paths = <String>[];
    await for (final entity in mediaDirectory.list(
      recursive: true,
      followLinks: false,
    )) {
      if (entity is File && entity.path.endsWith(metadataSuffix)) {
        paths.add(
          p
              .relative(entity.path, from: rootDirectory.path)
              .replaceAll('\\', '/'),
        );
      }
    }
    paths.sort();
    return List<String>.unmodifiable(paths);
  }

  /// Записывает метаданные медиа рядом с файлом (`<путь>.meta.json`).
  Future<void> writeMetadata({
    required String relativePath,
    required MediaMetadata metadata,
  }) async {
    final file = _fileFor('$relativePath$metadataSuffix');
    await file.parent.create(recursive: true);
    await file.writeAsString(jsonEncode(metadata.toJson()), flush: true);
  }

  /// Читает метаданные медиа; `null` — файла нет/JSON битый/версия новее.
  Future<MediaMetadata?> readMetadata(String relativePath) async {
    final file = _fileFor('$relativePath$metadataSuffix');
    if (!await file.exists()) return null;
    try {
      final Object? json = jsonDecode(await file.readAsString());
      return MediaMetadata.fromJson(json);
    } on Object {
      return null;
    }
  }

  /// Удаляет медиа по относительному пути (нет файла — не ошибка).
  ///
  /// Побочный файл метаданных удаляется вместе с медиа.
  Future<void> deleteMedia(String relativePath) async {
    final file = _fileFor(relativePath);
    if (await file.exists()) {
      await file.delete();
    }
    final metadata = _fileFor('$relativePath$metadataSuffix');
    if (await metadata.exists()) {
      await metadata.delete();
    }
  }

  /// Каталог карантина (вне `media/`, чтобы GC не сканировал его повторно).
  static const String quarantineDirectory = 'media-quarantine';

  /// Переносит медиа в карантин `media-quarantine/<stamp>/<имя>`.
  ///
  /// Возвращает новый относительный путь; `null` — файла нет. Побочный
  /// `<путь>.meta.json` переносится вместе с файлом. Карантин вместо удаления —
  /// ADR-069: файлы, потерявшие связь с БД (восстановление/пустая БД), не
  /// уничтожаются, а остаются для ручного восстановления.
  Future<String?> quarantineMedia(
    String relativePath, {
    required String stamp,
  }) async {
    final String? moved = await _quarantine(relativePath, stamp);
    if (moved == null) return null;
    await _quarantine('$relativePath$metadataSuffix', stamp);
    return moved;
  }

  /// Переносит осиротевший побочный файл метаданных в карантин.
  Future<String?> quarantineMetadata(
    String relativePath, {
    required String stamp,
  }) => _quarantine(relativePath, stamp);

  /// Общий перенос файла в `media-quarantine/<stamp>/` с уникальным именем.
  Future<String?> _quarantine(String relativePath, String stamp) async {
    final File source = _fileFor(relativePath);
    if (!await source.exists()) return null;
    final String safeStamp = stamp.replaceAll(RegExp(r'[^0-9A-Za-z_-]'), '_');
    final String base = p.posix.basename(relativePath);
    var targetPath = p.posix.join(quarantineDirectory, safeStamp, base);
    File target = _fileFor(targetPath);
    var attempt = 0;
    while (await target.exists()) {
      attempt++;
      targetPath = p.posix.join(
        quarantineDirectory,
        safeStamp,
        '${attempt}_$base',
      );
      target = _fileFor(targetPath);
    }
    await target.parent.create(recursive: true);
    await source.rename(target.path);
    return targetPath;
  }

  /// Временный префикс имени файла (не совпадает с basename реального файла).
  String _tempPrefix() => '.cardflow-tmp-';

  /// Уникальный номер временного файла в рамках процесса.
  int _nextSequence() {
    _tempSequence = (_tempSequence + 1) & 0x7fffffff;
    return _tempSequence;
  }

  /// Проверяет относительный путь и возвращает файл внутри корня.
  File _fileFor(String relativePath) {
    final normalized = _normalizeRelativePath(relativePath);
    final rootPath = p.normalize(rootDirectory.absolute.path);
    final target = p.normalize(p.join(rootPath, normalized));
    final rootPrefix = rootPath.endsWith(p.separator)
        ? rootPath
        : '$rootPath${p.separator}';
    if (!target.startsWith(rootPrefix)) {
      throw ArgumentError.value(
        relativePath,
        'relativePath',
        'Путь выходит за корневой каталог медиа',
      );
    }
    return File(target);
  }

  /// Нормализует относительный путь и отклоняет выход за корень.
  String _normalizeRelativePath(String relativePath) {
    // Оба вида слэшей считаем разделителем: так медиа-пути, созданные на
    // Windows, остаются безопасными и на других платформах.
    final normalized = p.posix.normalize(relativePath.replaceAll('\\', '/'));
    final invalid =
        normalized.isEmpty ||
        normalized == '.' ||
        normalized == '..' ||
        normalized.startsWith('../') ||
        p.posix.isAbsolute(normalized) ||
        _windowsDrive.hasMatch(normalized);
    if (invalid) {
      throw ArgumentError.value(
        relativePath,
        'relativePath',
        'Недопустимый относительный путь медиа',
      );
    }
    return normalized;
  }
}
