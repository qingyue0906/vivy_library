import 'package:flutter_test/flutter_test.dart';
import 'package:vivy_library/models/category_node.dart';
import 'package:vivy_library/models/direct_file.dart';
import 'package:vivy_library/models/item_info.dart';
import 'package:vivy_library/models/library_item.dart';
import 'package:vivy_library/providers/library_selection.dart';

ItemInfo _info(String title) => ItemInfo(
  title: title,
  description: '',
  type: '',
  contentRating: '',
  rating: 0,
  tags: const [],
  classes: const [],
);

LibraryItem _item(String name) => LibraryItem(
  category: 'category',
  categoryPath: r'C:\lib\category',
  folderName: name,
  path: r'C:\lib\category\' + name,
  info: _info(name),
  sizeInBytes: 1,
  modifiedTime: DateTime(2026, 1, 1),
);

CategoryNode _folder(String name) =>
    CategoryNode(path: r'C:\lib\' + name, name: name);

DirectFile _file(String name) => DirectFile(
  path: r'C:\lib\' + name,
  name: name,
  sizeInBytes: 1,
  modifiedTime: DateTime(2026, 1, 1),
);

void main() {
  group('项目选择', () {
    test('选中项目会清空文件夹/文件选择并设置锚点', () {
      final selection = LibrarySelection();
      final a = _item('a');
      selection.selectFolder(_folder('folder'));
      selection.selectFile(_file('f.txt'));
      selection.selectBrowserFile(r'C:\lib\browser.txt');

      selection.selectItem(a);

      expect(selection.item, a);
      expect(selection.folder, isNull);
      expect(selection.file, isNull);
      expect(selection.itemPaths, {a.path});
      expect(selection.folderPaths, isEmpty);
      expect(selection.browserPaths, isEmpty);
    });

    test('选择不同项目时清空底部文件选择；同一项目保留', () {
      final selection = LibrarySelection();
      final a = _item('a');
      final b = _item('b');

      selection.selectItem(a);
      selection.selectBrowserFile('x');
      selection.selectItem(b);
      expect(selection.browserPaths, isEmpty);

      selection.selectItem(b);
      selection.selectBrowserFile('y');
      selection.selectItem(b);
      expect(selection.browserPaths, {'y'});
    });

    test('toggleItem 添加/移除，移除当前项目时清空 item', () {
      final selection = LibrarySelection();
      final a = _item('a');
      final b = _item('b');

      selection.toggleItem(a);
      expect(selection.item, a);
      expect(selection.itemPaths, {a.path});

      selection.toggleItem(b);
      expect(selection.itemPaths, {a.path, b.path});
      expect(selection.item, b);

      selection.toggleItem(b);
      expect(selection.itemPaths, {a.path});
      expect(selection.item, isNull);
    });

    test('区间选择包含锚点到目标之间的所有项目', () {
      final selection = LibrarySelection();
      final a = _item('a');
      final b = _item('b');
      final c = _item('c');
      final list = [a, b, c];

      selection.selectItem(a);
      selection.selectItemRange(c, list);

      expect(selection.itemPaths, {a.path, b.path, c.path});
      expect(selection.item, c);
      expect(selection.folder, isNull);
    });

    test('全选后 selectedItem 为最后一项', () {
      final selection = LibrarySelection();
      final a = _item('a');
      final b = _item('b');

      selection.selectAllItems([a, b]);
      expect(selection.itemPaths, {a.path, b.path});
      expect(selection.item, b);
    });

    test('右键未选中项时重置选择，已选中项则保留多选', () {
      final selection = LibrarySelection();
      final a = _item('a');
      final b = _item('b');

      selection.selectAllItems([a, b]);
      selection.selectItemForContextMenu(a);
      expect(selection.itemPaths, {a.path, b.path});

      selection.selectItemForContextMenu(_item('c'));
      expect(selection.itemPaths, {_item('c').path});
    });
  });

  group('文件夹选择', () {
    test('选中文件夹会清空项目选择并设置文件夹锚点', () {
      final selection = LibrarySelection();
      final a = _item('a');
      final folder = _folder('folder');

      selection.selectItem(a);
      selection.selectFolder(folder);

      expect(selection.folder, folder);
      expect(selection.item, isNull);
      expect(selection.folderPaths, {folder.path});
      expect(selection.itemPaths, isEmpty);
    });

    test('文件夹区间选择与全选', () {
      final selection = LibrarySelection();
      final a = _folder('a');
      final b = _folder('b');
      final c = _folder('c');
      final list = [a, b, c];

      selection.toggleFolder(a);
      selection.selectFolderRange(c, list);
      expect(selection.folderPaths, {a.path, b.path, c.path});
      expect(selection.folder, c);

      selection.selectAllFolders(list);
      expect(selection.folderPaths, {a.path, b.path, c.path});
      expect(selection.folder, c);
    });

    test('右键未选中文件夹时重置选择，已选中项保留', () {
      final selection = LibrarySelection();
      final a = _folder('a');
      final b = _folder('b');

      selection.selectAllFolders([a, b]);
      selection.selectFolderForContextMenu(a);
      expect(selection.folderPaths, {a.path, b.path});
    });
  });

  group('底部文件面板选择', () {
    test('单选/切换/区间/全选', () {
      final selection = LibrarySelection();

      selection.selectBrowserFile('a');
      expect(selection.browserPaths, {'a'});

      selection.selectBrowserFile('b');
      expect(selection.browserPaths, {'b'});

      selection.toggleBrowserSelection('c');
      expect(selection.browserPaths, {'b', 'c'});

      selection.selectBrowserFile('a');
      selection.selectBrowserRange('c', ['a', 'b', 'c']);
      expect(selection.browserPaths, {'a', 'b', 'c'});

      selection.selectAllBrowserFiles(['x', 'y']);
      expect(selection.browserPaths, {'x', 'y'});
    });

    test('clearBrowserSelection 返回是否发生变化', () {
      final selection = LibrarySelection();
      expect(selection.clearBrowserSelection(), isFalse);
      selection.selectBrowserFile('a');
      expect(selection.clearBrowserSelection(), isTrue);
      expect(selection.browserPaths, isEmpty);
    });
  });

  test('重新加载库时清空选择但保留 file 与锚点（保持原有行为）', () {
    final selection = LibrarySelection();
    final a = _item('a');
    final file = _file('f.txt');

    selection.selectItem(a);
    selection.selectFile(file);
    selection.selectBrowserFile('b');
    selection.resetForLibraryLoad();

    expect(selection.item, isNull);
    expect(selection.folder, isNull);
    expect(selection.itemPaths, isEmpty);
    expect(selection.folderPaths, isEmpty);
    expect(selection.browserPaths, isEmpty);
    // 原有实现只清 item/folder/browser，不清 selectedFile。
    expect(selection.file, file);
  });

  test('保存后替换选中的项目/文件夹对象', () {
    final selection = LibrarySelection();
    final oldItem = _item('a');
    final newItem = LibraryItem(
      category: oldItem.category,
      categoryPath: oldItem.categoryPath,
      folderName: oldItem.folderName,
      path: oldItem.path,
      info: _info('new'),
      sizeInBytes: oldItem.sizeInBytes,
      modifiedTime: oldItem.modifiedTime,
    );
    selection.selectItem(oldItem);
    selection.replaceSelectedItem(newItem);
    expect(selection.item, newItem);

    final oldFolder = _folder('folder');
    final newFolder = CategoryNode(path: oldFolder.path, name: 'renamed');
    selection.selectFolder(oldFolder);
    selection.replaceSelectedFolder(oldFolder.path, newFolder);
    expect(selection.folder, newFolder);
  });
}
