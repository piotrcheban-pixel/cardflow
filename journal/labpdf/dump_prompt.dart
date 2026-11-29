// Генерирует дословную копию системного промпта для docs/prompts.
//
// Запуск: dart run journal/labpdf/dump_prompt.dart <версия>
library;

import 'dart:io';

import 'package:cardflow/api/prompts/system_prompt.dart';

void main(List<String> args) {
  final String version = args.isNotEmpty ? args.first : systemPromptVersion;
  final String text = switch (version) {
    'gen-ru-v12' => systemPromptGenRuV12,
    'gen-ru-v11' => systemPromptGenRuV11,
    'gen-ru-v10' => systemPromptGenRuV10,
    _ => throw ArgumentError('Неизвестная версия: $version'),
  };
  File('docs/prompts/$version.txt').writeAsStringSync(text);
  stdout.writeln('Записано: docs/prompts/$version.txt (${text.length} симв.)');
}

