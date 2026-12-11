import 'package:flutter/material.dart';

import '../../../app/theme/app_theme.dart';
import 'ai_nutrition_chat_screen.dart';

/// Nút pop tròn nổi mở khung Chat Trợ lý dinh dưỡng AI (kéo thả tự do, tự hít về mép trái/phải).
class AiChatFloatingOverlay extends StatefulWidget {
  const AiChatFloatingOverlay({
    super.key,
    required this.child,
    this.visible = true,
    this.bottomInset = 16,
  });

  final Widget child;
  final bool visible;

  /// Khoảng trống an toàn phía đáy (tránh đè lên thanh điều hướng kính mờ khi `extendBody: true`).
  final double bottomInset;

  @override
  State<AiChatFloatingOverlay> createState() => _AiChatFloatingOverlayState();
}

class _AiChatFloatingOverlayState extends State<AiChatFloatingOverlay> {
  static const double _size = 54;
  static const double _edgeMargin = 14;

  double? _left;
  double? _top;
  bool _dragging = false;

  void _snapToNearestEdge(BoxConstraints constraints, double topSafe) {
    final maxLeft = (constraints.maxWidth - _size - _edgeMargin).clamp(
      _edgeMargin,
      double.infinity,
    );
    final minTop = topSafe + _edgeMargin;
    final maxTop = (constraints.maxHeight - _size - widget.bottomInset).clamp(
      minTop,
      double.infinity,
    );
    final curLeft = _left ?? maxLeft;
    final curTop = _top ?? maxTop;
    final snapLeft = (curLeft + _size / 2) < constraints.maxWidth / 2
        ? _edgeMargin
        : maxLeft;
    setState(() {
      _dragging = false;
      _left = snapLeft;
      _top = curTop.clamp(minTop, maxTop);
    });
  }

  @override
  Widget build(BuildContext context) {
    final topSafe = MediaQuery.paddingOf(context).top;
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxLeft = (constraints.maxWidth - _size - _edgeMargin).clamp(
          _edgeMargin,
          double.infinity,
        );
        final minTop = topSafe + _edgeMargin;
        final maxTop = (constraints.maxHeight - _size - widget.bottomInset)
            .clamp(minTop, double.infinity);
        final effectiveLeft = (_left ?? maxLeft).clamp(_edgeMargin, maxLeft);
        final effectiveTop = (_top ?? maxTop).clamp(minTop, maxTop);

        return Stack(
          children: [
            widget.child,
            if (widget.visible)
              AnimatedPositioned(
                duration: _dragging
                    ? Duration.zero
                    : const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                left: effectiveLeft,
                top: effectiveTop,
                child: GestureDetector(
                  onPanStart: (_) => setState(() {
                    _dragging = true;
                    _left = effectiveLeft;
                    _top = effectiveTop;
                  }),
                  onPanUpdate: (details) {
                    setState(() {
                      _left = ((_left ?? effectiveLeft) + details.delta.dx)
                          .clamp(_edgeMargin, maxLeft);
                      _top = ((_top ?? effectiveTop) + details.delta.dy).clamp(
                        minTop,
                        maxTop,
                      );
                    });
                  },
                  onPanEnd: (_) => _snapToNearestEdge(constraints, topSafe),
                  child: _AiBubbleButton(
                    size: _size,
                    onTap: () => openAiNutritionChat(context),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _AiBubbleButton extends StatelessWidget {
  const _AiBubbleButton({required this.size, required this.onTap});

  final double size;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    return Tooltip(
      message: 'Chat với Trợ lý dinh dưỡng AI',
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF10B981), Color(0xFF059669)],
          ),
          border: Border.all(
            color: isDark
                ? Colors.white.withValues(alpha: 0.22)
                : Colors.white.withValues(alpha: 0.85),
            width: 2,
          ),
          boxShadow: [
            BoxShadow(
              color: const Color(
                0xFF059669,
              ).withValues(alpha: isDark ? 0.35 : 0.30),
              blurRadius: 14,
              offset: const Offset(0, 5),
            ),
          ],
        ),
        child: Material(
          color: Colors.transparent,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: const Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.auto_awesome_rounded,
                    color: Colors.white,
                    size: 21,
                  ),
                  Text(
                    'AI',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      height: 1.0,
                      letterSpacing: 0.4,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
