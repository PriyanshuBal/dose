import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// Global controller allowing any theme-toggle button to trigger a circular
/// ink-spread reveal animation originating from the exact tap position.
class ThemeInkRevealController {
  ThemeInkRevealController._();
  static final ThemeInkRevealController instance = ThemeInkRevealController._();

  _ThemeInkRevealState? _state;

  Future<void> toggleWithInk({
    required Offset origin,
    required Future<void> Function() onToggle,
  }) async {
    final state = _state;
    if (state == null) {
      await onToggle();
      return;
    }
    await state.animateToggle(origin: origin, onToggle: onToggle);
  }
}

/// Captures the current theme frame, swaps to the new theme underneath, and
/// shrinks/reveals via a smooth circular clip so the new theme spreads like ink.
class ThemeInkReveal extends StatefulWidget {
  const ThemeInkReveal({super.key, required this.child});

  final Widget child;

  @override
  State<ThemeInkReveal> createState() => _ThemeInkRevealState();
}

class _ThemeInkRevealState extends State<ThemeInkReveal>
    with SingleTickerProviderStateMixin {
  final GlobalKey _boundaryKey = GlobalKey();
  late final AnimationController _controller;
  ui.Image? _snapshot;
  Offset _origin = Offset.zero;
  bool _animating = false;

  @override
  void initState() {
    super.initState();
    ThemeInkRevealController.instance._state = this;
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 520),
    )..addStatusListener((status) {
        if (status == AnimationStatus.completed && mounted) {
          setState(() {
            _snapshot?.dispose();
            _snapshot = null;
            _animating = false;
          });
        }
      });
  }

  @override
  void dispose() {
    if (ThemeInkRevealController.instance._state == this) {
      ThemeInkRevealController.instance._state = null;
    }
    _snapshot?.dispose();
    _controller.dispose();
    super.dispose();
  }

  Future<void> animateToggle({
    required Offset origin,
    required Future<void> Function() onToggle,
  }) async {
    if (_animating) return;
    try {
      final boundary = _boundaryKey.currentContext?.findRenderObject()
          as RenderRepaintBoundary?;
      if (boundary == null) {
        await onToggle();
        return;
      }
      final image = await boundary.toImage(pixelRatio: 1.5);
      if (!mounted) {
        image.dispose();
        return;
      }
      setState(() {
        _snapshot = image;
        _origin = origin;
        _animating = true;
      });
      await onToggle();
      _controller.forward(from: 0);
    } catch (_) {
      // Safe fallback in headless tests or unsupported render layers.
      _snapshot?.dispose();
      _snapshot = null;
      _animating = false;
      await onToggle();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        RepaintBoundary(
          key: _boundaryKey,
          child: widget.child,
        ),
        if (_animating && _snapshot != null)
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: _controller,
                builder: (context, _) {
                  final progress =
                      Curves.easeInOutCubic.transform(_controller.value);
                  return CustomPaint(
                    painter: _InkSpreadPainter(
                      snapshot: _snapshot!,
                      origin: _origin,
                      progress: progress,
                    ),
                  );
                },
              ),
            ),
          ),
      ],
    );
  }
}

/// Draws the captured OLD theme everywhere EXCEPT inside an expanding circle
/// centered on [origin] — visually making the NEW theme spread like ink.
class _InkSpreadPainter extends CustomPainter {
  _InkSpreadPainter({
    required this.snapshot,
    required this.origin,
    required this.progress,
  });

  final ui.Image snapshot;
  final Offset origin;
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final maxDx = math.max(origin.dx, size.width - origin.dx);
    final maxDy = math.max(origin.dy, size.height - origin.dy);
    final maxRadius = math.sqrt(maxDx * maxDx + maxDy * maxDy);
    final radius = maxRadius * progress;

    final path = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addOval(Rect.fromCircle(center: origin, radius: radius));

    canvas.save();
    canvas.clipPath(path);
    final src = Rect.fromLTWH(
      0,
      0,
      snapshot.width.toDouble(),
      snapshot.height.toDouble(),
    );
    final dst = Offset.zero & size;
    canvas.drawImageRect(snapshot, src, dst, Paint());
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _InkSpreadPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.origin != origin;
}
