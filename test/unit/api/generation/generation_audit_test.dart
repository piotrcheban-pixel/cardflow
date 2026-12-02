import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:cardflow/api/generation/generation_audit.dart';

void main() {
  test('журнал: записи, кольцо, файловый sink и очистка', () async {
    final List<String> lines = <String>[];
    final DateTime fixed = DateTime.utc(2026, 12, 2, 17, 20, 0);
    final GenerationAuditLog log = GenerationAuditLog(
      maxEntries: 2,
      onLine: lines.add,
      clock: () => fixed,
    );
    final List<void> events = <void>[];
    final StreamSubscription<void> sub = log.changes.listen(events.add);

    log.add(stage: 'router', message: 'первая');
    log.add(
      stage: 'router',
      message: 'вторая',
      details: '{"status":"all","selectedUnitIds":[],"explanation":"нет"}',
    );
    log.add(stage: 'plan', message: 'третья');

    expect(log.entries.map((GenerationAuditEntry e) => e.message), <String>[
      'вторая',
      'третья',
    ], reason: 'старые записи вытесняются');
    expect(lines, hasLength(3));
    expect(lines.first, contains('[router/info] первая'));
    expect(lines[1], contains('{"status":"all"'));
    expect(log.allText(), contains('третья'));
    expect(log.entries.first.timeLabel, '17:20:00');

    log.clear();
    expect(log.entries, isEmpty);
    await Future<void>.delayed(Duration.zero);
    expect(events, hasLength(4));
    await sub.cancel();
    log.dispose();
  });

  test('журнал редактирует секретоподобные значения', () {
    final GenerationAuditLog log = GenerationAuditLog();
    log.add(stage: 'router', message: 'Authorization: Bearer sk-secret-value');
    expect(log.allText(), isNot(contains('sk-secret-value')));
  });
}
