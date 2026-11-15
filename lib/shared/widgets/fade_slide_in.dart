import 'dart:async';

import 'package:flutter/material.dart';

/// Hiện dần (fade + trượt nhẹ lên) một lần khi widget xuất hiện; [index] càng lớn càng trễ (~60ms/thẻ, tối đa 540ms).
class FadeSlideIn extends StatefulWidget {
  const FadeSlideIn({super.key, required this.child, this.index = 0});

  final Widget child;
  final int index;

  /// Bọc từng widget của danh sách bằng FadeSlideIn với độ trễ tăng dần.
  static List<Widget> stagger(List<Widget> items) => [
    for (var i = 0; i < items.length; i++)
      FadeSlideIn(index: i, child: items[i]),
  ];

  @override
  State<FadeSlideIn> createState() => _FadeSlideInState();
}

class _FadeSlideInState extends State<FadeSlideIn> {
  bool _visible = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    final delay = Duration(milliseconds: (widget.index.clamp(0, 9)) * 60);
    _timer = Timer(delay, () {
      if (mounted) setState(() => _visible = true);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedOpacity(
      opacity: _visible ? 1 : 0,
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeOut,
      child: AnimatedSlide(
        offset: _visible ? Offset.zero : const Offset(0, 0.08),
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeOutCubic,
        child: widget.child,
      ),
    );
  }
}
