import 'package:flutter/widgets.dart';
import 'package:window_manager/window_manager.dart';

/// 页面级窗口最大化状态。
///
/// 统一处理“初始化时读取最大化状态 + 监听最大化/还原事件 + 切换最大化”，
/// 避免每个播放器/阅读器页各写一份 `_isMaximized` 与 `_toggleMaximize`。
///
/// 子类仍需自行调用 `windowManager.addListener(this)` / `removeListener(this)`，
/// 以保留各页面自己的 initState/dispose 清理顺序。
abstract class WindowMaximizeState<T extends StatefulWidget> extends State<T>
    with WindowListener {
  bool isMaximized = false;

  @override
  void initState() {
    super.initState();
    windowManager.isMaximized().then((value) {
      if (mounted) setState(() => isMaximized = value);
    });
  }

  @override
  void onWindowMaximize() {
    if (mounted) setState(() => isMaximized = true);
  }

  @override
  void onWindowUnmaximize() {
    if (mounted) setState(() => isMaximized = false);
  }

  Future<void> toggleMaximize() async {
    if (isMaximized) {
      await windowManager.unmaximize();
    } else {
      await windowManager.maximize();
    }
  }
}
