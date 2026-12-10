import 'dart:io';
import 'package:window_manager/window_manager.dart';
import '../services/app_data_service.dart';
import '../services/settings_service.dart';

/// 统一的应用退出函数。
///
/// 1. 最小化时不保存当前位置（Windows 最小化窗口 GetWindowRect 返回 -32000，
///    会污染持久化状态导致下次启动窗口在屏幕外）。
/// 2. 用 exit(0) 立即终止进程，替代 windowManager.destroy()（后者只
///    PostQuitMessage(0)，要等消息循环退出，表现为"卡住过一会才关"）。
/// 3. 退出前等待设置写队列清空，避免最后一次改动还在排队就被 exit 掉。
Future<void> quitApp() async {
  try {
    if (!await windowManager.isMinimized()) {
      // 全屏（最大化）退出时仅保留已实时保存的正常尺寸与全屏标志，
      // 不把全屏尺寸写入持久化，避免下次启动时变成"全屏尺寸的窗口"。
      if (!await windowManager.isMaximized()) {
        final pos = await windowManager.getPosition();
        final size = await windowManager.getSize();
        await SettingsService.saveWindowState(
          WindowState(
            dx: pos.dx,
            dy: pos.dy,
            width: size.width,
            height: size.height,
          ),
        );
      }
    }
  } catch (_) {
    // 窗口状态保存失败不应阻止退出。
  }

  try {
    await AppDataService.flushSettings();
  } catch (_) {
    // 队列里已有写入失败时也不要卡住退出。
  }

  exit(0);
}
