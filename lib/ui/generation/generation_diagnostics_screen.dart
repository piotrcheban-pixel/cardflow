/// Экран «Диагностика генерации» (ADR-073).
///
/// Всегда доступен (в том числе в release): показывает журнал выбора
/// материала/роутера, ошибки провайдера, сырой ответ LLM и счётчики юнитов.
/// Журнал дополнительно пишется в файл; путь показан сверху.
library;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cardflow/api/generation/generation_audit.dart';
import 'package:cardflow/data/generation/generation_audit_file.dart';
import 'package:cardflow/l10n/app_localizations.dart';
import 'package:cardflow/ui/decks/deck_actions.dart' show showAppMessage;
import 'package:cardflow/ui/state/app_providers.dart';
import 'package:cardflow/ui/theme/app_tokens.dart';

/// Экран журнала диагностики генерации.
class GenerationDiagnosticsScreen extends ConsumerWidget {
  /// Создаёт экран.
  const GenerationDiagnosticsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final GenerationAuditLog log = ref.watch(generationAuditLogProvider);
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.generationDiagnosticsTitle),
        actions: <Widget>[
          IconButton(
            key: const ValueKey<String>('generation-diagnostics-clear'),
            tooltip: l10n.generationDiagnosticsClear,
            icon: const Icon(Icons.delete_outline),
            onPressed: log.clear,
          ),
          IconButton(
            key: const ValueKey<String>('generation-diagnostics-copy'),
            tooltip: l10n.generationDiagnosticsCopy,
            icon: const Icon(Icons.copy_all),
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: log.allText()));
              if (!context.mounted) return;
              showAppMessage(context, l10n.generationDiagnosticsCopied);
            },
          ),
        ],
      ),
      body: StreamBuilder<void>(
        stream: log.changes,
        builder: (BuildContext context, AsyncSnapshot<void> snapshot) {
          final List<GenerationAuditEntry> entries = log.entries;
          return ListView(
            key: const ValueKey<String>('generation-diagnostics-list'),
            padding: const EdgeInsets.all(AppSpacing.md),
            children: <Widget>[
              Text(
                l10n.generationDiagnosticsHint,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              const SizedBox(height: AppSpacing.xs),
              FutureBuilder<String>(
                future: generationAuditLogFilePath(),
                builder:
                    (BuildContext context, AsyncSnapshot<String> fileSnapshot) {
                      if (!fileSnapshot.hasData) {
                        return const SizedBox.shrink();
                      }
                      return SelectableText(
                        l10n.generationDiagnosticsFilePath(fileSnapshot.data!),
                        key: const ValueKey<String>(
                          'generation-diagnostics-file',
                        ),
                        style: Theme.of(context).textTheme.bodySmall,
                      );
                    },
              ),
              const SizedBox(height: AppSpacing.md),
              if (entries.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.xl),
                  child: Text(
                    l10n.generationDiagnosticsEmpty,
                    key: const ValueKey<String>('generation-diagnostics-empty'),
                    style: Theme.of(context).textTheme.bodyLarge,
                  ),
                )
              else
                for (final GenerationAuditEntry entry
                    in entries.reversed.toList(growable: false))
                  _AuditEntryView(entry: entry),
            ],
          );
        },
      ),
    );
  }
}

class _AuditEntryView extends StatelessWidget {
  const _AuditEntryView({required this.entry});

  final GenerationAuditEntry entry;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final Color color = switch (entry.level) {
      GenerationAuditLevel.error => theme.colorScheme.error,
      GenerationAuditLevel.warning => theme.colorScheme.tertiary,
      GenerationAuditLevel.info => theme.colorScheme.onSurfaceVariant,
    };
    final String title = '${entry.timeLabel}  ${entry.stage.toUpperCase()}';
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(
            left: BorderSide(color: color, width: 3),
            bottom: BorderSide(color: theme.colorScheme.outlineVariant),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.sm,
            AppSpacing.xxs,
            AppSpacing.xs,
            AppSpacing.xs,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                title,
                style: theme.textTheme.labelSmall?.copyWith(color: color),
              ),
              const SizedBox(height: AppSpacing.xxs),
              SelectableText(entry.message, style: theme.textTheme.bodyMedium),
              if (entry.details case final String details)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.xxs),
                  child: SelectableText(
                    details,
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontFamily: 'monospace',
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
