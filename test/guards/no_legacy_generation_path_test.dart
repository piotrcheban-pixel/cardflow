import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Cleanup-гарантия (задача «убрать следы старых архитектур»).
///
/// В приложении остаётся **единственный** путь генерации — P-путь. Имена
/// старых классов не должны возвращаться ни файлами, ни символами в `lib/`:
/// иначе настройка/ветвление снова попадёт в production незаметно.
void main() {
  const List<String> removedFiles = <String>[
    'lib/api/generation/generation_pipeline.dart',
    'lib/api/generation/generation_v3_facade.dart',
    'lib/api/generation/generation_v3_path.dart',
    'lib/domain/generation/generation_path.dart',
  ];

  test('файлы старых путей удалены', () {
    for (final String path in removedFiles) {
      expect(
        File(path).existsSync(),
        isFalse,
        reason: 'старый путь генерации должен быть удалён: $path',
      );
    }
  });

  test('в lib/ нет символов старых путей и переключателя', () {
    // Точные имена, а не слово «legacy»: «legacy fallback» роутера — законное
    // поведение, а вот классы/настройка старого пути — нет.
    final RegExp forbidden = RegExp(
      r'GenerationPipeline\b|GenerationV3Facade|GenerationV3Path\b|'
      r'GenerationPathMode|generationPathMode|selectGenerationPath|'
      r'generation_path_mode|generation_pipeline_v3|pipelineV3',
    );
    final List<String> violations = <String>[];
    for (final FileSystemEntity entity in Directory(
      'lib',
    ).listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final String text = entity.readAsStringSync();
      for (final RegExpMatch match in forbidden.allMatches(text)) {
        violations.add('${entity.path}: ${match.group(0)}');
      }
    }
    expect(
      violations,
      isEmpty,
      reason:
          'в lib/ остались следы старых путей генерации:\n'
          '${violations.join('\n')}',
    );
  });
}
