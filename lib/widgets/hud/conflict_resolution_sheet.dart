import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import '../../models/sync_models.dart';
import '../../providers/sync_provider.dart';

class ConflictResolutionSheet extends ConsumerWidget {
  const ConflictResolutionSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final syncState = ref.watch(syncProvider);
    final notifier = ref.read(syncProvider.notifier);
    final cs = Theme.of(context).colorScheme;
    final conflicts = syncState.conflicts;

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Конфликты синхронизации (${conflicts.length})',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
            ),
            const SizedBox(height: 8),
            if (conflicts.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Text('Все конфликты разрешены.'),
              )
            else
              for (final c in conflicts)
                _ConflictCard(
                  conflict: c,
                  colorScheme: cs,
                  onResolve: (strategy) => notifier.resolveConflict(c, strategy),
                ),
          ],
        ),
      ),
    );
  }
}

class _ConflictCard extends StatelessWidget {
  const _ConflictCard({
    required this.conflict,
    required this.colorScheme,
    required this.onResolve,
  });

  final SyncConflict conflict;
  final ColorScheme colorScheme;
  final ValueChanged<String> onResolve;

  @override
  Widget build(BuildContext context) {
    final clientTitle = conflict.clientPayload['title']?.toString() ??
        (conflict.reason == 'delete_vs_edit' ? '(Удалено на телефоне)' : '—');
    final clientContent = conflict.clientPayload['content']?.toString() ?? '';
    final serverTitle = conflict.serverPayload['title']?.toString() ??
        (conflict.reason == 'edit_vs_delete' ? '(Удалено на ПК)' : '—');
    final serverContent = conflict.serverPayload['content']?.toString() ?? '';

    return Card(
      color: colorScheme.surfaceContainerLow,
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Тип: ${conflict.entityType} · Причина: ${conflict.reason}',
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: colorScheme.primary,
                  ),
            ),
            const SizedBox(height: 8),
            Text(
              'Телефон: $clientTitle',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            if (clientContent.isNotEmpty)
              Text(
                clientContent,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            const Divider(height: 16),
            Text(
              'ПК (rev ${conflict.serverRev}): $serverTitle',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            if (serverContent.isNotEmpty)
              Text(
                serverContent,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  onPressed: () => onResolve('keep_both'),
                  icon: const Icon(Symbols.content_copy_rounded, size: 16),
                  label: const Text('Оставить оба'),
                ),
                FilledButton.tonal(
                  onPressed: () => onResolve('keep_phone'),
                  child: const Text('Оставить телефон'),
                ),
                OutlinedButton(
                  onPressed: () => onResolve('keep_pc'),
                  child: const Text('Оставить ПК'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
