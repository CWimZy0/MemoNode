import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';
import '../../theme/mind_theme_extension.dart';
import 'onboarding_step.dart';

typedef OnboardingTargetResolver = Rect? Function(OnboardingTargetId target);
typedef OnboardingPrepareTarget = Future<void> Function(
  OnboardingTargetId target,
);

/// Интерактивный spotlight-оверлей первого запуска MemoNode.
class OnboardingOverlay extends StatefulWidget {
  const OnboardingOverlay({
    super.key,
    required this.platformMode,
    required this.resolveTargetRect,
    required this.onClose,
    this.onPrepareTarget,
  });

  final OnboardingPlatformMode platformMode;
  final OnboardingTargetResolver resolveTargetRect;
  final OnboardingPrepareTarget? onPrepareTarget;
  final ValueChanged<OnboardingCloseReason> onClose;

  @override
  State<OnboardingOverlay> createState() => _OnboardingOverlayState();
}

class _OnboardingOverlayState extends State<OnboardingOverlay>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  static const Duration _animDuration = Duration(milliseconds: 240);

  late final AnimationController _animController;
  late final Animation<double> _curvedAnim;
  final FocusNode _overlayFocusNode = FocusNode(
    debugLabel: 'OnboardingOverlayFocus',
  );

  late OnboardingPlatformMode _activeMode;
  late List<OnboardingStep> _steps;
  int _currentIndex = 0;

  Rect? _fromRect;
  Rect? _toRect;
  double _fromHoleOpacity = 0.0;
  double _toHoleOpacity = 0.0;
  double _fromRadius = 18.0;
  double _toRadius = 18.0;

  bool _isClosing = false;
  int _transitionToken = 0;

  OnboardingStep get _step => _steps[_currentIndex];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _activeMode = widget.platformMode;
    _steps = buildOnboardingSteps(_activeMode);

    _animController = AnimationController(
      vsync: this,
      duration: _animDuration,
      value: 1.0,
    );
    _curvedAnim = CurvedAnimation(
      parent: _animController,
      curve: Curves.easeOutCubic,
    );

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _overlayFocusNode.requestFocus();
      unawaited(_syncTargetForCurrentStep(animate: false));
    });
  }

  @override
  void didUpdateWidget(covariant OnboardingOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.platformMode != widget.platformMode) {
      _handlePlatformModeSwitch(widget.platformMode);
    }
  }

  @override
  void didChangeMetrics() {
    if (!mounted || _isClosing) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _isClosing) return;
      unawaited(_syncTargetForCurrentStep(animate: false));
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _animController.dispose();
    _overlayFocusNode.dispose();
    super.dispose();
  }

  void _handlePlatformModeSwitch(OnboardingPlatformMode nextMode) {
    final nextSteps = buildOnboardingSteps(nextMode);
    final clampedIndex = _currentIndex.clamp(0, nextSteps.length - 1);
    setState(() {
      _activeMode = nextMode;
      _steps = nextSteps;
      _currentIndex = clampedIndex;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _isClosing) return;
      unawaited(_syncTargetForCurrentStep(animate: false));
    });
  }

  double _computeRadiusFor(Rect rect, OnboardingSpotlightShape shape) {
    return switch (shape) {
      OnboardingSpotlightShape.circle => math.max(rect.width, rect.height) / 2,
      OnboardingSpotlightShape.pill => math.min(rect.width, rect.height) / 2,
      OnboardingSpotlightShape.roundedRect => 18.0,
    };
  }

  Future<void> _syncTargetForCurrentStep({required bool animate}) async {
    final token = ++_transitionToken;
    final step = _step;

    if (step.target != OnboardingTargetId.none &&
        widget.onPrepareTarget != null) {
      try {
        await widget.onPrepareTarget!(step.target);
      } catch (_) {
        // Не прерываем гайд, если прокрутка цели недоступна.
      }
      if (!mounted || _isClosing || token != _transitionToken) return;
      // Дождёмся кадра после возможной прокрутки дока.
      final completer = Completer<void>();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!completer.isCompleted) completer.complete();
      });
      await completer.future;
      if (!mounted || _isClosing || token != _transitionToken) return;
    }

    final rawRect = step.target == OnboardingTargetId.none
        ? null
        : widget.resolveTargetRect(step.target);

    Rect? paddedRect;
    if (rawRect != null &&
        rawRect.width > 0 &&
        rawRect.height > 0 &&
        rawRect.left.isFinite &&
        rawRect.top.isFinite) {
      paddedRect = rawRect.inflate(step.spotlightPadding);
    }

    final currentT = _curvedAnim.value;
    final curRect = (_fromRect != null && _toRect != null)
        ? Rect.lerp(_fromRect, _toRect, currentT)
        : (_toRect ?? _fromRect);
    final curOpacity =
        _fromHoleOpacity + (_toHoleOpacity - _fromHoleOpacity) * currentT;
    final curRadius = _fromRadius + (_toRadius - _fromRadius) * currentT;

    final nextOpacity = paddedRect != null ? 1.0 : 0.0;
    final nextRadius = paddedRect != null
        ? _computeRadiusFor(paddedRect, step.spotlightShape)
        : curRadius;

    final disableAnim = MediaQuery.disableAnimationsOf(context);

    setState(() {
      _fromRect = curRect ?? paddedRect;
      _toRect = paddedRect ?? curRect;
      _fromHoleOpacity = curOpacity;
      _toHoleOpacity = nextOpacity;
      _fromRadius = curRadius;
      _toRadius = nextRadius;
    });

    if (!animate || disableAnim) {
      _animController.value = 1.0;
    } else {
      unawaited(_animController.forward(from: 0.0));
    }
  }

  void _goNext() {
    if (_isClosing) return;
    if (_currentIndex >= _steps.length - 1) {
      _close(OnboardingCloseReason.completed);
      return;
    }
    setState(() => _currentIndex++);
    unawaited(_syncTargetForCurrentStep(animate: true));
  }

  void _goBack() {
    if (_isClosing || _currentIndex <= 0) return;
    setState(() => _currentIndex--);
    unawaited(_syncTargetForCurrentStep(animate: true));
  }

  void _close(OnboardingCloseReason reason) {
    if (_isClosing) return;
    _isClosing = true;
    widget.onClose(reason);
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (event is KeyDownEvent) {
      final key = event.logicalKey;
      if (key == LogicalKeyboardKey.escape) {
        _close(OnboardingCloseReason.skipped);
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.arrowRight ||
          key == LogicalKeyboardKey.enter ||
          key == LogicalKeyboardKey.numpadEnter) {
        _goNext();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.arrowLeft) {
        _goBack();
        return KeyEventResult.handled;
      }
    }
    // Блокируем все остальные горячие клавиши, чтобы холст под оверлеем не реагировал.
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final screenSize = media.size;
    final safePadding = media.padding;
    final disableAnim = media.disableAnimations;

    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final ext = theme.extension<MindThemeExtension>();
    final isDark = theme.brightness == Brightness.dark;
    final isAmoled = ext?.isAmoled ?? false;

    final scrimAlpha = isAmoled ? 0.80 : (isDark ? 0.68 : 0.50);
    final scrimColor = cs.scrim.withValues(alpha: scrimAlpha);

    final edgeInset = screenSize.width < 420 ? 12.0 : 16.0;
    final safeRect = Rect.fromLTRB(
      safePadding.left + edgeInset,
      safePadding.top + edgeInset,
      math.max(
        safePadding.left + edgeInset + 220.0,
        screenSize.width - safePadding.right - edgeInset,
      ),
      math.max(
        safePadding.top + edgeInset + 180.0,
        screenSize.height - safePadding.bottom - edgeInset,
      ),
    );

    final hasVisibleTarget = _toHoleOpacity > 0.5 && _toRect != null;
    final cardPlacement = _computeCardPlacement(
      safeRect: safeRect,
      targetRect: hasVisibleTarget ? _toRect : null,
      preferred: _step.preferredPlacement,
      isDesktop: _activeMode == OnboardingPlatformMode.desktop,
    );

    return Positioned.fill(
      child: Focus(
        focusNode: _overlayFocusNode,
        autofocus: true,
        onKeyEvent: _handleKeyEvent,
        child: Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: (_) {},
          onPointerSignal: (_) {},
          onPointerPanZoomStart: (_) {},
          onPointerPanZoomUpdate: (_) {},
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {},
            onSecondaryTap: () {},
            child: Stack(
              children: [
                // 1. Затемнение + анимированный вырез + контрастная подсветка
                Positioned.fill(
                  child: AnimatedBuilder(
                    animation: _curvedAnim,
                    builder: (context, _) {
                      final t = _curvedAnim.value;
                      final rect = (_fromRect != null && _toRect != null)
                          ? Rect.lerp(_fromRect, _toRect, t)
                          : (_toRect ?? _fromRect);
                      final holeOpacity = _fromHoleOpacity +
                          (_toHoleOpacity - _fromHoleOpacity) * t;
                      final radius =
                          _fromRadius + (_toRadius - _fromRadius) * t;

                      return CustomPaint(
                        painter: _SpotlightScrimPainter(
                          holeRect: rect,
                          holeOpacity: holeOpacity,
                          borderRadius: radius,
                          scrimColor: scrimColor,
                          highlightColor: cs.primary,
                          isAmoled: isAmoled,
                        ),
                      );
                    },
                  ),
                ),

                // 2. Карточка подсказки с жёстким clamp внутри безопасной области
                if (cardPlacement.centered)
                  Positioned.fromRect(
                    rect: safeRect,
                    child: Center(
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: cardPlacement.width,
                          maxHeight: cardPlacement.maxHeight,
                        ),
                        child: _buildCard(
                          cs: cs,
                          tt: theme.textTheme,
                          ext: ext,
                          isAmoled: isAmoled,
                          disableAnim: disableAnim,
                        ),
                      ),
                    ),
                  )
                else
                  AnimatedPositioned(
                    duration: disableAnim ? Duration.zero : _animDuration,
                    curve: Curves.easeOutCubic,
                    left: cardPlacement.left,
                    top: cardPlacement.anchorBottom ? null : cardPlacement.top,
                    bottom: cardPlacement.anchorBottom
                        ? (screenSize.height - cardPlacement.bottom!)
                        : null,
                    width: cardPlacement.width,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxHeight: cardPlacement.maxHeight,
                      ),
                      child: _buildCard(
                        cs: cs,
                        tt: theme.textTheme,
                        ext: ext,
                        isAmoled: isAmoled,
                        disableAnim: disableAnim,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCard({
    required ColorScheme cs,
    required TextTheme tt,
    required MindThemeExtension? ext,
    required bool isAmoled,
    required bool disableAnim,
  }) {
    final step = _step;
    final total = _steps.length;
    final progress = (_currentIndex + 1) / total;

    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: 'Обучающий гайд MemoNode, шаг ${_currentIndex + 1} из $total: ${step.title}',
      child: Material(
        color: cs.surfaceContainerHigh,
        elevation: isAmoled ? 0 : 8,
        shadowColor: cs.shadow.withValues(alpha: 0.35),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(
            color: isAmoled ? cs.outline : cs.outlineVariant,
            width: isAmoled ? 1.25 : 1.0,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Тонкий индикатор прогресса сверху карточки
            LinearProgressIndicator(
              value: progress,
              minHeight: 3,
              backgroundColor: cs.surfaceContainerHighest,
              valueColor: AlwaysStoppedAnimation<Color>(cs.primary),
            ),

            // Шапка: категория + счётчик + кнопка закрытия
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: cs.primaryContainer,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              step.icon,
                              size: 14,
                              color: cs.onPrimaryContainer,
                            ),
                            const SizedBox(width: 5),
                            Flexible(
                              child: Text(
                                step.badge,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: ext?.applyTagTypography(
                                      tt.labelSmall?.copyWith(
                                            color: cs.onPrimaryContainer,
                                            fontWeight: FontWeight.w600,
                                          ) ??
                                          TextStyle(
                                            color: cs.onPrimaryContainer,
                                            fontSize: 11,
                                            fontWeight: FontWeight.w600,
                                          ),
                                    ) ??
                                    tt.labelSmall?.copyWith(
                                      color: cs.onPrimaryContainer,
                                      fontWeight: FontWeight.w600,
                                    ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '${_currentIndex + 1} / $total',
                    style: ext?.applyTagTypography(
                          tt.labelSmall?.copyWith(
                                color: cs.onSurfaceVariant,
                                fontWeight: FontWeight.w600,
                              ) ??
                              TextStyle(color: cs.onSurfaceVariant),
                        ) ??
                        tt.labelSmall?.copyWith(
                          color: cs.onSurfaceVariant,
                          fontWeight: FontWeight.w600,
                        ),
                  ),
                  const SizedBox(width: 4),
                  Semantics(
                    button: true,
                    label: 'Закрыть гайд',
                    child: IconButton(
                      constraints: const BoxConstraints(
                        minWidth: 34,
                        minHeight: 34,
                      ),
                      padding: EdgeInsets.zero,
                      tooltip: 'Закрыть (Esc)',
                      onPressed: () => _close(OnboardingCloseReason.skipped),
                      icon: const Icon(Symbols.close_rounded, size: 18),
                    ),
                  ),
                ],
              ),
            ),

            // Основной прокручиваемый контент
            Flexible(
              child: AnimatedSwitcher(
                duration: disableAnim
                    ? Duration.zero
                    : const Duration(milliseconds: 180),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                child: SingleChildScrollView(
                  key: ValueKey(step.id),
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Semantics(
                        header: true,
                        child: Text(
                          step.title,
                          style: tt.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: cs.onSurface,
                          ),
                        ),
                      ),
                      if (step.lead != null) ...[
                        const SizedBox(height: 8),
                        Text(
                          step.lead!,
                          style: tt.bodyMedium?.copyWith(
                            color: cs.onSurface.withValues(alpha: 0.9),
                            height: 1.38,
                          ),
                        ),
                      ],
                      if (step.shortcuts.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (var i = 0; i < step.shortcuts.length; i++) ...[
                              if (i > 0) const SizedBox(height: 6),
                              _ShortcutRow(
                                shortcut: step.shortcuts[i],
                                cs: cs,
                                tt: tt,
                                ext: ext,
                              ),
                            ],
                          ],
                        ),
                      ],
                      if (step.bullets.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        for (var i = 0; i < step.bullets.length; i++) ...[
                          if (i > 0) const SizedBox(height: 6),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Padding(
                                padding: const EdgeInsets.only(top: 6),
                                child: Container(
                                  width: 5,
                                  height: 5,
                                  decoration: BoxDecoration(
                                    color: cs.primary,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  step.bullets[i],
                                  style: tt.bodySmall?.copyWith(
                                    color: cs.onSurfaceVariant,
                                    height: 1.38,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],
                      if (step.footnote != null) ...[
                        const SizedBox(height: 10),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: cs.surfaceContainerHighest.withValues(
                              alpha: isAmoled ? 0.9 : 0.65,
                            ),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: cs.outlineVariant),
                          ),
                          child: Text(
                            step.footnote!,
                            style: tt.labelSmall?.copyWith(
                              color: cs.onSurfaceVariant,
                              height: 1.35,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),

            const Divider(height: 1),

            // Нижняя панель кнопок управления
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
              child: _buildActionsRow(step: step),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildActionsRow({required OnboardingStep step}) {
    if (step.isWelcome) {
      return SizedBox(
        width: double.infinity,
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 6,
          children: [
            Semantics(
              button: true,
              label: 'Пропустить гайд',
              child: TextButton(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  minimumSize: const Size(0, 36),
                ),
                onPressed: () => _close(OnboardingCloseReason.skipped),
                child: const Text('Пропустить'),
              ),
            ),
            Semantics(
              button: true,
              label: 'Начать обзор',
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  minimumSize: const Size(0, 36),
                ),
                onPressed: _goNext,
                icon: const Icon(Symbols.arrow_forward_rounded, size: 18),
                iconAlignment: IconAlignment.end,
                label: const Text('Начать обзор'),
              ),
            ),
          ],
        ),
      );
    }

    return SizedBox(
      width: double.infinity,
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        runSpacing: 6,
        children: [
          if (!step.isFinal)
            Semantics(
              button: true,
              label: 'Пропустить гайд',
              child: TextButton(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  minimumSize: const Size(0, 36),
                ),
                onPressed: () => _close(OnboardingCloseReason.skipped),
                child: const Text('Пропустить'),
              ),
            )
          else
            const SizedBox.shrink(),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (_currentIndex > 0)
                Semantics(
                  button: true,
                  label: 'Предыдущий шаг',
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      minimumSize: const Size(0, 36),
                    ),
                    onPressed: _goBack,
                    child: const Text('Назад'),
                  ),
                ),
              Semantics(
                button: true,
                label: step.isFinal ? 'Начать работу' : 'Следующий шаг',
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    minimumSize: const Size(0, 36),
                  ),
                  onPressed: _goNext,
                  child: Text(step.isFinal ? 'Начать работу' : 'Далее'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  _CardPlacement _computeCardPlacement({
    required Rect safeRect,
    required Rect? targetRect,
    required OnboardingTooltipPlacement preferred,
    required bool isDesktop,
  }) {
    final maxCardWidth = isDesktop ? 368.0 : 352.0;
    final cardWidth = math.min(maxCardWidth, math.max(220.0, safeRect.width));

    if (targetRect == null || preferred == OnboardingTooltipPlacement.center) {
      return _CardPlacement(
        centered: true,
        left: safeRect.left,
        top: safeRect.top,
        bottom: null,
        width: cardWidth,
        maxHeight: safeRect.height,
        anchorBottom: false,
      );
    }

    const gap = 14.0;
    const minVerticalSpace = 210.0;

    final spaceRight = safeRect.right - (targetRect.right + gap);
    final spaceLeft = (targetRect.left - gap) - safeRect.left;
    final spaceBottom = safeRect.bottom - (targetRect.bottom + gap);
    final spaceTop = (targetRect.top - gap) - safeRect.top;

    final fitsRight = spaceRight >= cardWidth;
    final fitsLeft = spaceLeft >= cardWidth;
    final fitsBottom = spaceBottom >= minVerticalSpace;
    final fitsTop = spaceTop >= minVerticalSpace;

    OnboardingTooltipPlacement? chosen;
    switch (preferred) {
      case OnboardingTooltipPlacement.right:
        if (fitsRight) chosen = OnboardingTooltipPlacement.right;
      case OnboardingTooltipPlacement.left:
        if (fitsLeft) chosen = OnboardingTooltipPlacement.left;
      case OnboardingTooltipPlacement.bottom:
        if (fitsBottom) chosen = OnboardingTooltipPlacement.bottom;
      case OnboardingTooltipPlacement.top:
        if (fitsTop) chosen = OnboardingTooltipPlacement.top;
      case OnboardingTooltipPlacement.auto:
      case OnboardingTooltipPlacement.center:
        break;
    }

    if (chosen == null) {
      final candidates = <(OnboardingTooltipPlacement, double)>[
        if (fitsRight) (OnboardingTooltipPlacement.right, spaceRight),
        if (fitsLeft) (OnboardingTooltipPlacement.left, spaceLeft),
        if (fitsBottom) (OnboardingTooltipPlacement.bottom, spaceBottom),
        if (fitsTop) (OnboardingTooltipPlacement.top, spaceTop),
      ];
      if (candidates.isNotEmpty) {
        candidates.sort((a, b) => b.$2.compareTo(a.$2));
        chosen = candidates.first.$1;
      }
    }

    if (chosen == null) {
      return _CardPlacement(
        centered: true,
        left: safeRect.left,
        top: safeRect.top,
        bottom: null,
        width: cardWidth,
        maxHeight: safeRect.height,
        anchorBottom: false,
      );
    }

    final maxLeft = math.max(safeRect.left, safeRect.right - cardWidth);

    switch (chosen) {
      case OnboardingTooltipPlacement.right:
        final left =
            (targetRect.right + gap).clamp(safeRect.left, maxLeft).toDouble();
        final desiredTop = targetRect.center.dy - 140.0;
        final maxTop = math.max(safeRect.top, safeRect.bottom - 260.0);
        final top = desiredTop.clamp(safeRect.top, maxTop).toDouble();
        return _CardPlacement(
          centered: false,
          left: left,
          top: top,
          bottom: null,
          width: cardWidth,
          maxHeight: math.max(180.0, safeRect.bottom - top),
          anchorBottom: false,
        );

      case OnboardingTooltipPlacement.left:
        final left = (targetRect.left - gap - cardWidth)
            .clamp(safeRect.left, maxLeft)
            .toDouble();
        final desiredTop = targetRect.center.dy - 140.0;
        final maxTop = math.max(safeRect.top, safeRect.bottom - 260.0);
        final top = desiredTop.clamp(safeRect.top, maxTop).toDouble();
        return _CardPlacement(
          centered: false,
          left: left,
          top: top,
          bottom: null,
          width: cardWidth,
          maxHeight: math.max(180.0, safeRect.bottom - top),
          anchorBottom: false,
        );

      case OnboardingTooltipPlacement.bottom:
        final left = (targetRect.center.dx - cardWidth / 2)
            .clamp(safeRect.left, maxLeft)
            .toDouble();
        final top = (targetRect.bottom + gap)
            .clamp(
              safeRect.top,
              math.max(safeRect.top, safeRect.bottom - 180.0),
            )
            .toDouble();
        return _CardPlacement(
          centered: false,
          left: left,
          top: top,
          bottom: null,
          width: cardWidth,
          maxHeight: math.max(180.0, safeRect.bottom - top),
          anchorBottom: false,
        );

      case OnboardingTooltipPlacement.top:
        final left = (targetRect.center.dx - cardWidth / 2)
            .clamp(safeRect.left, maxLeft)
            .toDouble();
        final bottomY = (targetRect.top - gap)
            .clamp(
              math.min(safeRect.bottom, safeRect.top + 180.0),
              safeRect.bottom,
            )
            .toDouble();
        return _CardPlacement(
          centered: false,
          left: left,
          top: safeRect.top,
          bottom: bottomY,
          width: cardWidth,
          maxHeight: math.max(180.0, bottomY - safeRect.top),
          anchorBottom: true,
        );

      case OnboardingTooltipPlacement.auto:
      case OnboardingTooltipPlacement.center:
        return _CardPlacement(
          centered: true,
          left: safeRect.left,
          top: safeRect.top,
          bottom: null,
          width: cardWidth,
          maxHeight: safeRect.height,
          anchorBottom: false,
        );
    }
  }
}

class _CardPlacement {
  const _CardPlacement({
    required this.centered,
    required this.left,
    required this.top,
    required this.bottom,
    required this.width,
    required this.maxHeight,
    required this.anchorBottom,
  });

  final bool centered;
  final double left;
  final double top;
  final double? bottom;
  final double width;
  final double maxHeight;
  final bool anchorBottom;
}

class _ShortcutRow extends StatelessWidget {
  const _ShortcutRow({
    required this.shortcut,
    required this.cs,
    required this.tt,
    required this.ext,
  });

  final OnboardingShortcut shortcut;
  final ColorScheme cs;
  final TextTheme tt;
  final MindThemeExtension? ext;

  @override
  Widget build(BuildContext context) {
    final keyStyle = ext?.applyTagTypography(
          tt.labelSmall?.copyWith(
                color: cs.onSurface,
                fontWeight: FontWeight.w600,
              ) ??
              TextStyle(
                color: cs.onSurface,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
        ) ??
        tt.labelSmall?.copyWith(
          color: cs.onSurface,
          fontWeight: FontWeight.w600,
        );

    return Wrap(
      spacing: 8,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: cs.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(7),
            border: Border.all(color: cs.outlineVariant),
          ),
          child: Text(shortcut.keys, style: keyStyle),
        ),
        Text(
          shortcut.description,
          style: tt.bodySmall?.copyWith(
            color: cs.onSurfaceVariant,
            fontSize: 12.5,
          ),
        ),
      ],
    );
  }
}

class _SpotlightScrimPainter extends CustomPainter {
  const _SpotlightScrimPainter({
    required this.holeRect,
    required this.holeOpacity,
    required this.borderRadius,
    required this.scrimColor,
    required this.highlightColor,
    required this.isAmoled,
  });

  final Rect? holeRect;
  final double holeOpacity;
  final double borderRadius;
  final Color scrimColor;
  final Color highlightColor;
  final bool isAmoled;

  @override
  void paint(Canvas canvas, Size size) {
    final fullRect = Offset.zero & size;
    final bgPaint = Paint()..color = scrimColor;

    if (holeRect == null || holeOpacity <= 0.01) {
      canvas.drawRect(fullRect, bgPaint);
      return;
    }

    final rrect = RRect.fromRectAndRadius(
      holeRect!,
      Radius.circular(borderRadius),
    );
    final bgPath = Path()..addRect(fullRect);
    final holePath = Path()..addRRect(rrect);
    final diffPath = Path.combine(PathOperation.difference, bgPath, holePath);

    canvas.drawPath(diffPath, bgPaint);

    if (holeOpacity < 0.99) {
      final fadePaint = Paint()
        ..color = scrimColor.withValues(
          alpha: scrimColor.a * (1.0 - holeOpacity),
        );
      canvas.drawRRect(rrect, fadePaint);
    }

    if (isAmoled) {
      final haloPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5.0
        ..color = highlightColor.withValues(alpha: 0.24 * holeOpacity);
      canvas.drawRRect(rrect.inflate(1.5), haloPaint);
    }

    final borderPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..color = highlightColor.withValues(alpha: 0.95 * holeOpacity);
    canvas.drawRRect(rrect, borderPaint);
  }

  @override
  bool shouldRepaint(covariant _SpotlightScrimPainter oldDelegate) {
    return oldDelegate.holeRect != holeRect ||
        oldDelegate.holeOpacity != holeOpacity ||
        oldDelegate.borderRadius != borderRadius ||
        oldDelegate.scrimColor != scrimColor ||
        oldDelegate.highlightColor != highlightColor ||
        oldDelegate.isAmoled != isAmoled;
  }
}
