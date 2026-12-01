// Drift-база приложения CardFlow: 10 таблиц SPEC A5 + 5 таблиц прогона
// генерации v3 (TASK «Срез 8», ADR-051) + 4 таблицы персистентного плана P7
// (ADR-068), schemaVersion = 4.
//
// Политика миграций — ADR-005:
//  - onCreate: createAll() создаёт таблицы и объявленные индексы;
//  - beforeOpen: `PRAGMA foreign_keys = ON` (иначе не работает `ON DELETE CASCADE`);
//  - onUpgrade: шаговая миграция 1 → 2 (таблицы прогона генерации), 2 → 3
//    (пометки дедупа в `card_drafts`) и 3 → 4 (план P7, покрытие, карточки,
//    rejections), снимки схемы — `drift_schemas/drift_schema_v{1,2,3,4}.json`;
//    апгрейд на версию без шага и понижение версии — fail-fast StateError
//    (данные не теряются молча); перед миграцией файл БД копируется в
//    `cardflow.sqlite.bak` (`database_opener.dart`).
import 'package:drift/drift.dart';
import 'package:drift/native.dart';

import 'tables.dart';

part 'app_database.g.dart';

/// База данных приложения (SPEC A5 + ADR-051 + ADR-068).
@DriftDatabase(
  tables: <Type>[
    Decks,
    Cards,
    ReviewLogs,
    PracticeLogs,
    Media,
    SourceDocs,
    SyncMeta,
    GenerationJobs,
    AppSettings,
    SessionPresets,
    GenerationRuns,
    GenerationUnits,
    GenerationBatches,
    CardDrafts,
    KnowledgeMaps,
    GenerationPlanUnits,
    GenerationCoverageElements,
    GenerationCards,
    GenerationCoverageRejections,
  ],
)
class AppDatabase extends _$AppDatabase {
  /// Открывает БД поверх готового drift-исполнителя.
  AppDatabase(super.e);

  /// Тестовая/локальная БД в памяти (`NativeDatabase.memory()`, ADR-005).
  factory AppDatabase.inMemory() => AppDatabase(NativeDatabase.memory());

  /// Версия схемы: 4 — персистентный план прогона P7 (ADR-068).
  static const int currentSchemaVersion = 4;

  @override
  int get schemaVersion => currentSchemaVersion;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (Migrator m) async {
      await m.createAll();
    },
    onUpgrade: (Migrator m, int from, int to) async {
      if (to < from) {
        // Понижение версии не поддерживается (ADR-005 §5): открытие «новой» БД
        // старым кодом — ошибка, а не повод пересоздать схему.
        throw StateError(
          'Понижение версии БД с $from на $to не поддерживается (ADR-005): '
          'данные не пересоздаются.',
        );
      }
      if (to > currentSchemaVersion) {
        // ADR-005: шага миграции нет — fail-fast вместо потери данных.
        throw StateError(
          'Миграция БД с версии $from на $to не реализована (ADR-005): '
          'добавьте шаг миграции, dump схемы и upgrade-тест.',
        );
      }
      if (from < 2) {
        // ADR-051: новые таблицы прогона генерации. Порядок — по внешним
        // ключам: generation_runs создаётся первой, затем зависимые таблицы и
        // объявленный уникальный индекс черновиков (ключ идемпотентности
        // импорта: `run_id` + `content_hash`).
        await m.createTable(generationRuns);
        await m.createTable(generationUnits);
        await m.createTable(generationBatches);
        await m.createTable(cardDrafts);
        await m.createIndex(idxCardDraftsRunHash);
        await m.createTable(knowledgeMaps);
      }
      if (from >= 2 && from < 3) {
        // TASK «Срез 13»: пометки этапа Dedup переживают перезапуск прогона
        // (L219). Обе колонки nullable — существующие черновики не меняются:
        // «дублем не признана» остаётся `NULL`, а не пустой строкой.
        //
        // Шаг только для БД, где `card_drafts` уже была создана по схеме v2:
        // при апгрейде с v1 `createTable` выше создаёт таблицу сразу с этими
        // колонками (Migrator берёт актуальное определение таблицы).
        await m.addColumn(cardDrafts, cardDrafts.isDuplicateOf);
        await m.addColumn(cardDrafts, cardDrafts.dedupLevel);
      }
      if (from < 4) {
        // P7.1 (ADR-068): персистентный план прогона, покрытие, принятые
        // карточки и отклонения. Шаг выполняется для любой БД старее v4
        // (с v1 таблицы v2 уже созданы выше в актуальном виде).
        //
        // Таблицы создаются в порядке FK: все четыре ссылаются только на
        // `generation_jobs`, которая существует с v1. Индексы — отдельными
        // вызовами: `Migrator` индексы вместе с таблицей не создаёт.
        await m.createTable(generationPlanUnits);
        await m.createIndex(idxPlanUnitsJobStatus);
        await m.createIndex(idxPlanUnitsJobOrder);
        await m.createTable(generationCoverageElements);
        await m.createIndex(idxCoverageJobStatus);
        await m.createTable(generationCards);
        await m.createTable(generationCoverageRejections);
        await m.createIndex(idxCoverageRejectionsJobUnit);
      }
    },
    beforeOpen: (OpeningDetails details) async {
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );
}
