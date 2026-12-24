import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import '../../models/attachment.dart';
import '../../services/storage/asset_storage_service.dart';

class FullScreenImageViewer extends StatelessWidget {
  const FullScreenImageViewer({
    super.key,
    required this.attachment,
    required this.assetStorage,
  });

  final NodeAttachment attachment;
  final AssetStorageService assetStorage;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final padding = MediaQuery.paddingOf(context);

    Widget imageWidget;
    if (attachment.type == AttachmentType.file) {
      final file = assetStorage.resolveAssetFileSync(attachment.target);
      imageWidget = Image.file(
        file,
        fit: BoxFit.contain,
        errorBuilder: (_, _, _) => _buildError(context, cs),
      );
    } else {
      imageWidget = Image.network(
        attachment.target,
        fit: BoxFit.contain,
        loadingBuilder: (context, child, progress) {
          if (progress == null) return child;
          return const Center(child: CircularProgressIndicator());
        },
        errorBuilder: (_, _, _) => _buildError(context, cs),
      );
    }

    return Scaffold(
      backgroundColor: cs.scrim,
      body: Stack(
        children: [
          Positioned.fill(
            child: InteractiveViewer(
              minScale: 0.8,
              maxScale: 5.0,
              child: Center(child: imageWidget),
            ),
          ),
          Positioned(
            top: padding.top + 8,
            left: 12,
            right: 12,
            child: Row(
              children: [
                Material(
                  color: cs.surfaceContainerHigh.withValues(alpha: 0.9),
                  shape: const CircleBorder(),
                  child: IconButton(
                    constraints: const BoxConstraints(
                      minWidth: 48,
                      minHeight: 48,
                    ),
                    tooltip: 'Закрыть',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Symbols.close_rounded),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    attachment.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          color: cs.onInverseSurface,
                        ),
                  ),
                ),
                Material(
                  color: cs.surfaceContainerHigh.withValues(alpha: 0.9),
                  shape: const CircleBorder(),
                  child: IconButton(
                    constraints: const BoxConstraints(
                      minWidth: 48,
                      minHeight: 48,
                    ),
                    tooltip: 'Открыть внешне',
                    onPressed: () => assetStorage.openAttachment(attachment),
                    icon: const Icon(Symbols.open_in_new_rounded),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildError(BuildContext context, ColorScheme cs) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Symbols.broken_image_rounded, size: 48, color: cs.onInverseSurface),
        const SizedBox(height: 12),
        Text(
          'Не удалось загрузить изображение',
          style: TextStyle(color: cs.onInverseSurface),
        ),
      ],
    );
  }
}
