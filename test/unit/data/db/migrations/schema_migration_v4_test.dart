// Тест миграции схемы 3 → 4 (P7.1, ADR-068): персистентный план прогона,
// покрытие, принятые карточки и отклонения.
//
// Проверяется то, что требует приёмка:
//  - миграция **пустой** v3: таблицы/индексы P7 на месте, `generation_jobs`
//    пуст, новые таблицы пусты;
//  - миграция **заполненной** v3 (`testWithDataIntegrity`): строки A5 и v3-прогона
//    переживают, `migrateAndValidate` сверяет схему с dump-файлом v4;
//  - CHECK статусов реально отвергает неизвестное значение (P7.1);
//  - понижение версии и будущая версия — fail-fast StateError (ADR-005);
//  - `.bak` до миграции: копия — состояние «до» (v3, без таблиц P7).
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift_dev/api/migrations_native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';

import 'package:cardflow/data/db/app_database.dart';
import 'package:cardflow/data/db/database_opener.dart';

import 'generated/schema.dart';
import 'generated/schema_v3.dart' as v3;
import 'generated/schema_v4.dart' as v4;

/// Таблицы и индексы, которые добавляет P7.1 (ADR-068).
const List<String> _p7Tables = <String>[
  'generation_plan_units',
  'generation_coverage_elements',
  'generation_cards',
  'generation_coverage_rejections',
];

const List<String> _p7Indexes = <String>[
  'idx_plan_units_job_status',
  'idx_plan_units_job_order',
  'idx_coverage_job_status',
  'idx_coverage_rejections_job_unit',
];

/// Строка `decks` версии 1: колода, которая обязана пережить 3 → 4.
const Map<String, Object?> _deck = <String, Object?>{
  'id': 'deck-1',
  'name': 'Колода до миграции',
  'settings_json': '{"newPerDay":7}',
  'archived_at': null,
  'created_at': 1000,
  'updated_at': 2000,
};

/// Строка `cards` версии 1.
const Map<String, Object?> _card = <String, Object?>{
  'id': 'card-1',
  'deck_id': 'deck-1',
  'front': 'Вопрос до миграции',
  'back': 'Ответ до миграции',
  'hint': null,
  'card_type': 'basic',
  'tags_json': '["миграция"]',
  'media_json': '[]',
  'latex': null,
  'occlusion_json': null,
  'source_doc_id': null,
  'source_excerpt': 'цитата',
  'state': 'review',
  'fsrs_json': '{"stability":1.0}',
  'due': 5000,
  'suspended': 0,
  'buried_until': null,
  'flagged': 1,
  'sibling_id': null,
  'content_hash': 'hash-1',
  'created_at': 1000,
  'updated_at': 2000,
};

/// Строка `review_logs` версии 1.
const Map<String, Object?> _reviewLog = <String, Object?>{
  'id': 'log-1',
  'card_id': 'card-1',
  'rating': 3,
  'reviewed_at': 3000,
  'mode': 'classic',
  'recognition_flag': 0,
  'scheduled_days': 2.0,
  'actual_days': 1.0,
  'elapsed_ms': 4200,
};

/// Строка `generation_jobs` версии 1 (SPEC A5): живое представление, не теряется.
const Map<String, Object?> _job = <String, Object?>{
  'id': 'job-1',
  'status': 'done',
  'created_at': 1000,
  'provider': 'deepseek',
  'model': 'deepseek-flash',
  'tokens_used': 1200,
  'prompt_version': 'gen-ru-v13',
  'error_code': null,
  'cards_count': 5,
  'chunk_count': 2,
  'files_json': '["методичка.pdf"]',
  'result_deck_id': 'deck-1',
};

/// Строка `generation_runs` версии 2: v3-журнал обязан пережить 3 → 4.
const Map<String, Object?> _run = <String, Object?>{
  'id': 'run-1',
  'stage': 'generating',
  'status': 'running',
  'created_at': 1000,
  'updated_at': 2000,
  'provider': 'deepseek',
  'model': 'deepseek-flash',
  'deck_id': null,
  'prompt_versions_json': null,
};

/// Строка `generation_units` версии 2.
const Map<String, Object?> _unit = <String, Object?>{
  'run_id': 'run-1',
  'unit_id': 'ku:0',
  'section_id': 's1',
  'topic': 'тема',
  'kind': 'fact',
  'statement': 'Утверждение материала.',
  'salience': 0.8,
  'splittable': 0,
  'anchors_json': '[{"block_id":"b1","quote":"Утверждение"}]',
  'order_index': 0,
};

/// Строка `generation_batches` версии 2.
const Map<String, Object?> _batch = <String, Object?>{
  'run_id': 'run-1',
  'batch_index': 0,
  'status': 'done',
  'requested': 5,
  'generated': 5,
  'invalid': 0,
  'duplicates': 0,
  'attempts': 1,
  'cause': null,
};

/// Строка `card_drafts` версии 3: пометки дедупа сохраняются.
const Map<String, Object?> _draft = <String, Object?>{
  'id': 'draft-1',
  'run_id': 'run-1',
  'batch_index': 0,
  'content_hash': 'hash-draft',
  'unit_id': 'ku:0',
  'angle': null,
  'card_json': '{"version":1,"front":"Вопрос","back":"Ответ"}',
  'created_at': 1500,
  'imported_card_id': null,
  'imported_at': null,
  'is_duplicate_of': null,
  'dedup_level': null,
};

/// Строка `knowledge_maps` версии 2.
const Map<String, Object?> _knowledgeMap = <String, Object?>{
  'document_id': 'doc:методичка.pdf',
  'content_hash': 'hash-map',
  'map_json': '{"version":1,"document_id":"doc:методичка.pdf","units":[]}',
  'created_at': 1600,
};

RawValuesInsertable _raw(Map<String, Object?> values) =>
    RawValuesInsertable(<String, Expression<Object>>{
      for (final MapEntry<String, Object?> entry in values.entries)
        entry.key: Variable<Object>(entry.value),
    });

Future<List<String>> _objectNames(dynamic db, {required String type}) async {
  final List<QueryRow> rows = await db
      .customSelect(
        "SELECT name FROM sqlite_master WHERE type = '$type' "
        "AND name NOT LIKE 'sqlite_%' ORDER BY name",
      )
      .get();
  return <String>[for (final QueryRow row in rows) row.read<String>('name')];
}

void main() {
  late SchemaVerifier verifier;

  setUpAll(() {
    verifier = SchemaVerifier(GeneratedHelper());
  });

  group('миграция 3 → 4', () {
    test(
      'пустая v3: таблицы и индексы P7 на месте, generation_jobs пуст',
      () async {
        final DatabaseConnection connection = await verifier.startAt(3);
        final AppDatabase db = AppDatabase(connection);
        addTearDown(db.close);
        await db.customSelect('SELECT 1').get();

        for (final String table in _p7Tables) {
          final List<QueryRow> rows = await db
              .customSelect(
                "SELECT name FROM sqlite_master WHERE type = 'table' AND name = ?",
                variables: <Variable<Object>>[Variable<String>(table)],
              )
              .get();
          expect(rows, hasLength(1), reason: 'нет таблицы $table');
        }
        final List<String> indexes = await _objectNames(db, type: 'index');
        for (final String index in _p7Indexes) {
          expect(
            indexes,
            contains(index),
            reason:
                'нет индекса $index: Migrator не создаёт индексы вместе с '
                'таблицей — нужен явный createIndex в onUpgrade',
          );
        }
        expect(await db.select(db.generationJobs).get(), isEmpty);
        for (final String table in _p7Tables) {
          final List<QueryRow> rows = await db
              .customSelect('SELECT * FROM $table')
              .get();
          expect(rows, isEmpty, reason: 'таблица $table не пуста');
        }
      },
    );

    test(
      'заполненная v3: строки A5 и v3-прогона переживают, новые таблицы пусты',
      () async {
        await verifier.testWithDataIntegrity<v3.DatabaseAtV3, v4.DatabaseAtV4>(
          oldVersion: 3,
          newVersion: 4,
          createOld: v3.DatabaseAtV3.new,
          createNew: v4.DatabaseAtV4.new,
          openTestedDatabase: AppDatabase.new,
          createItems: (Batch batch, v3.DatabaseAtV3 oldDb) {
            batch.insert(oldDb.decks, _raw(_deck));
            batch.insert(oldDb.cards, _raw(_card));
            batch.insert(oldDb.reviewLogs, _raw(_reviewLog));
            batch.insert(oldDb.generationJobs, _raw(_job));
            batch.insert(oldDb.generationRuns, _raw(_run));
            batch.insert(oldDb.generationUnits, _raw(_unit));
            batch.insert(oldDb.generationBatches, _raw(_batch));
            batch.insert(oldDb.cardDrafts, _raw(_draft));
            batch.insert(oldDb.knowledgeMaps, _raw(_knowledgeMap));
          },
          validateItems: (v4.DatabaseAtV4 newDb) async {
            final List<QueryRow> decks = await newDb
                .customSelect('SELECT * FROM decks')
                .get();
            expect(decks, hasLength(1));
            expect(decks.single.read<String>('name'), 'Колода до миграции');

            final List<QueryRow> cards = await newDb
                .customSelect('SELECT * FROM cards')
                .get();
            expect(cards, hasLength(1));
            expect(cards.single.read<String>('front'), 'Вопрос до миграции');

            final List<QueryRow> logs = await newDb
                .customSelect('SELECT * FROM review_logs')
                .get();
            expect(logs, hasLength(1));
            expect(logs.single.read<int>('rating'), 3);

            // Живое совместимое представление SPEC A5 не пересоздано.
            final List<QueryRow> jobs = await newDb
                .customSelect('SELECT * FROM generation_jobs')
                .get();
            expect(jobs, hasLength(1));
            expect(jobs.single.read<String>('status'), 'done');
            expect(jobs.single.read<int>('cards_count'), 5);
            expect(jobs.single.read<String?>('result_deck_id'), 'deck-1');

            // v3-журнал не тронут.
            final List<QueryRow> runs = await newDb
                .customSelect('SELECT * FROM generation_runs')
                .get();
            expect(runs, hasLength(1));
            expect(runs.single.read<String>('stage'), 'generating');
            final List<QueryRow> drafts = await newDb
                .customSelect('SELECT * FROM card_drafts')
                .get();
            expect(drafts, hasLength(1));
            expect(drafts.single.read<String>('content_hash'), 'hash-draft');
            expect(drafts.single.read<String?>('dedup_level'), isNull);

            // Индексы P7 созданы вместе с таблицами.
            final List<QueryRow> indexRows = await newDb
                .customSelect(
                  "SELECT name FROM sqlite_master WHERE type = 'index' "
                  "AND name NOT LIKE 'sqlite_%' ORDER BY name",
                )
                .get();
            final List<String> indexes = <String>[
              for (final QueryRow row in indexRows) row.read<String>('name'),
            ];
            for (final String index in _p7Indexes) {
              expect(indexes, contains(index), reason: 'нет индекса $index');
            }

            // Миграция ничего не выдумывает: новые таблицы пусты.
            for (final String table in _p7Tables) {
              final List<QueryRow> rows = await newDb
                  .customSelect('SELECT * FROM $table')
                  .get();
              expect(rows, isEmpty, reason: 'таблица $table не пуста');
            }
          },
        );
      },
    );

    test('CHECK статуса отвергает неизвестное значение (P7.1)', () async {
      final DatabaseConnection connection = await verifier.startAt(3);
      final AppDatabase db = AppDatabase(connection);
      addTearDown(db.close);
      await db.customSelect('SELECT 1').get();

      await db
          .into(db.generationJobs)
          .insert(
            GenerationJobsCompanion.insert(
              id: 'job-check',
              status: 'running',
              createdAt: 1,
            ),
          );
      // Все NOT NULL-колонки, кроме статуса, заполнены: отказ должен прийти
      // именно от CHECK, а не от NOT NULL/FK.
      await expectLater(
        db.customStatement(
          'INSERT INTO generation_plan_units ('
          'job_id, unit_id, order_index, heading_path, file_name, text, '
          'content_hash, quota_target, status, updated_at'
          ") VALUES ('job-check', 'u1', 0, '[]', 'f.txt', 'текст', "
          "'hash', 3, 'unknown', 1)",
        ),
        throwsA(isA<SqliteException>()),
      );
    });
  });

  group('политика миграций ADR-005', () {
    test(
      'понижение версии 4 → 3 — StateError, данные не пересоздаются',
      () async {
        final AppDatabase db = AppDatabase.inMemory();
        addTearDown(db.close);
        await db.customSelect('SELECT 1').get();

        await expectLater(
          db.migration.onUpgrade(Migrator(db), 4, 3),
          throwsA(
            isA<StateError>().having(
              (StateError error) => error.message,
              'message',
              contains('Понижение версии'),
            ),
          ),
        );
      },
    );

    test('будущая версия 5 — fail-fast StateError', () async {
      final AppDatabase db = AppDatabase.inMemory();
      addTearDown(db.close);
      await db.customSelect('SELECT 1').get();

      await expectLater(
        db.migration.onUpgrade(Migrator(db), 4, 5),
        throwsA(
          isA<StateError>().having(
            (StateError error) => error.message,
            'message',
            contains('ADR-005'),
          ),
        ),
      );
    });
  });

  group('бэкап перед миграцией 3 → 4 (ADR-005 §5)', () {
    test(
      'cardflow.sqlite.bak хранит состояние «до»: v3 без таблиц P7',
      () async {
        final Directory tempDir = await Directory.systemTemp.createTemp(
          'cardflow-db-v3-p7',
        );
        addTearDown(() async {
          await tempDir.delete(recursive: true);
        });
        final Directory dataDirectory = Directory(
          '${tempDir.path}${Platform.pathSeparator}cardflow',
        )..createSync(recursive: true);
        final File dbFile = File(
          '${dataDirectory.path}${Platform.pathSeparator}cardflow.sqlite',
        );

        // Файл-фикстура ровно схемы v3: DDL берётся из dump-снимка
        // (`schemaAt(3)`), а не пишется руками — иначе фикстура и dump разойдутся.
        final InitializedSchema schema = await verifier.schemaAt(3);
        addTearDown(schema.close);
        final Database fileDb = sqlite3.open(dbFile.path);
        for (final String type in <String>['table', 'index']) {
          final ResultSet rows = schema.rawDatabase.select(
            "SELECT sql FROM sqlite_master WHERE type = '$type' "
            "AND sql IS NOT NULL AND name NOT LIKE 'sqlite_%' "
            'ORDER BY rowid',
          );
          for (final Row row in rows) {
            fileDb.execute(row['sql'] as String);
          }
        }
        fileDb.execute(
          "INSERT INTO decks (id, name, created_at, updated_at) "
          "VALUES ('deck-old', 'Колода версии 3', 1, 1)",
        );
        fileDb.execute(
          "INSERT INTO generation_jobs (id, status, created_at) "
          "VALUES ('job-old', 'done', 1)",
        );
        fileDb.execute('PRAGMA user_version = 3');
        fileDb.close();

        final AppDatabase db = await openAppDatabase(baseDirectory: tempDir);
        addTearDown(db.close);

        // Копия — «до»: версия 3 и ни одной таблицы P7.
        final File backup = File('${dbFile.path}$appDatabaseBackupSuffix');
        expect(backup.existsSync(), isTrue, reason: 'копия до миграции 3 → 4');
        final Database snapshot = sqlite3.open(backup.path);
        addTearDown(snapshot.close);
        expect(snapshot.select('PRAGMA user_version').first.columnAt(0), 3);
        final List<String> backupTables = snapshot
            .select(
              "SELECT name FROM sqlite_master WHERE type = 'table' "
              "AND name NOT LIKE 'sqlite_%'",
            )
            .map((Row row) => row['name'] as String)
            .toList();
        expect(backupTables, isNot(contains('generation_plan_units')));

        // Мигрированная БД: версия 4, таблицы P7 есть, данные на месте.
        expect(
          (await db.customSelect('PRAGMA user_version').getSingle()).read<int>(
            'user_version',
          ),
          AppDatabase.currentSchemaVersion,
        );
        final List<String> migratedTables = await _objectNames(
          db,
          type: 'table',
        );
        for (final String table in _p7Tables) {
          expect(migratedTables, contains(table));
        }
        final List<DeckRow> decks = await db.select(db.decks).get();
        expect(decks.map((DeckRow deck) => deck.name), <String>[
          'Колода версии 3',
        ]);
      },
    );
  });
}
