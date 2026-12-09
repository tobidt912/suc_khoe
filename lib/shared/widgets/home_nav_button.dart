import 'package:flutter/material.dart';

import '../../app/app_shell.dart';

/// Nút 1 chạm ở góc phải AppBar của các màn hình phụ để quay thẳng về Trang chủ (Tổng quan).
class HomeActionButton extends StatelessWidget {
  const HomeActionButton({super.key});

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: 'Về trang chủ',
      icon: const Icon(Icons.home_rounded),
      onPressed: () => AppShell.goHome(context),
    );
  }
}
