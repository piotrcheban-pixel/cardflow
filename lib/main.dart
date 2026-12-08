import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'data/cards/media_garbage_collector.dart';
import 'data/db/app_data_directory.dart';
import 'data/db/app_database.dart';
import 'data/db/database_opener.dart';
import 'data/transfer/media_store.dart';
import 'ui/app.dart';
import 'ui/state/app_providers.dart';

/// Точка входа TEZO.
///
/// Открывает файловую БД (ADR-005) и медиа-хранилище, передаёт их в граф
/// провайдеров через `ProviderScope.overrides`, затем запускает приложение.
///
/// Если инициализация упала (несовместимый файл БД, нет прав, fail-fast
/// миграции по ADR-005) — показывается экран ошибки с сообщением из ARB,
/// без сырых исключений (SPEC A8.6). Повреждённый файл БД приложение не теряет:
/// он откладывается рядом (`cardflow.sqlite.corrupted_<дата>`), а запуск
/// продолжается с новой базой (ADR-057); об этом сообщает уведомление.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final AppDatabase database;
  final MediaStore mediaStore;
  final String? recoveredFileName;
  final bool storageReadOnly;
  try {
    // Ребрендинг TEZO: на Windows путь application support зависит от
    // ProductName в VERSIONINFO, поэтому данные существующей установки
    // CardFlow копируются в новый каталог (старые не удаляются).
    final Directory supportDirectory = await getApplicationSupportDirectory();
    final AppSupportResolution resolution = await resolveAppSupportDirectory(
      supportDirectory,
    );
    final Directory baseDirectory = resolution.supportDirectory;
    final OpenedDatabase opened = await openAppDatabaseWithRecovery(
      baseDirectory: baseDirectory,
    );
    database = opened.database;
    recoveredFileName = opened.corruptedFile?.path;
    storageReadOnly = opened.storageReadOnly;
    // Корень медиа-хранилища — каталог данных приложения: относительные пути
    // медиа имеют вид `media/<id>.<ext>` (ADR-006), без двойного вложения.
    mediaStore = MediaStore(
      Directory(p.join(baseDirectory.path, appDataDirectoryName)),
    );
  } on Object catch (error, stackTrace) {
    // В release — только тип сбоя (ни путей, ни данных пользователя); полный
    // текст и стек доступны в debug-сборке для диагностики.
    debugPrint('TEZO: база данных не открыта (${error.runtimeType})');
    assert(() {
      debugPrint('$error\n$stackTrace');
      return true;
    }());
    runApp(StartupErrorApp(accessDenied: isDatabaseAccessFailure(error)));
    return;
  }

  final ProviderContainer container = ProviderContainer(
    overrides: <Override>[
      appDatabaseProvider.overrideWithValue(database),
      mediaStoreProvider.overrideWithValue(mediaStore),
    ],
  );

  unawaited(
    MediaGarbageCollector(database, mediaStore).collect().catchError((_) => 0),
  );

  runApp(
    UncontrolledProviderScope(
      container: container,
      child: TezoApp(
        recoveredDatabaseFileName: recoveredFileName,
        storageReadOnly: storageReadOnly,
      ),
    ),
  );
}
