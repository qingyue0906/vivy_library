import 'dart:io';

/// Windows 系统外壳调用集中入口。
///
/// 统一处理 explorer 的路径分隔符、`cmd /c start` 的空标题参数以及 URL 的
/// 协议处理器，避免各页面各写一份 `Process.run(...)`。
class SystemShell {
  SystemShell._();

  /// 在资源管理器中选中并显示 [path]。
  static Future<void> revealInExplorer(String path) async {
    await Process.run('explorer.exe', ['/select,', _windowsPath(path)]);
  }

  /// 在资源管理器中打开目录 [path]。
  static Future<void> openDirectory(String path) async {
    await Process.run('explorer.exe', [_windowsPath(path)]);
  }

  /// 用系统默认程序打开文件 [path]。
  static Future<void> openPath(String path) async {
    await Process.run('cmd', ['/c', 'start', '', path]);
  }

  /// 用指定可执行文件 [executable] 打开 [filePath]。
  static Future<void> openWith(String executable, String filePath) async {
    await Process.run(executable, [filePath]);
  }

  /// 用系统默认协议处理器打开 [url]。
  static Future<void> openUrl(String url) async {
    await Process.run('rundll32', ['url.dll,FileProtocolHandler', url]);
  }

  /// explorer 会把 `/` 开头的参数当作命令行开关，必须使用反斜杠。
  static String _windowsPath(String path) => path.replaceAll('/', r'\');
}
