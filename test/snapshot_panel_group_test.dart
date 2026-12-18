import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vivy_library/models/category_node.dart';
import 'package:vivy_library/models/item_info.dart';
import 'package:vivy_library/models/library_item.dart';
import 'package:vivy_library/providers/library_state.dart';
import 'package:vivy_library/services/snapshot_service.dart';
import 'package:vivy_library/services/translations.dart';
import 'package:vivy_library/widgets/snapshot_panel.dart';

void main() {
  final sep = Platform.pathSeparator;

  late Directory tmp;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('vivy_snapshot_panel_');
    SnapshotService.setRootOverrideForTest('${tmp.path}${sep}snapshots');
  });

  tearDown(() {
    SnapshotService.setRootOverrideForTest(null);
    try {
      tmp.deleteSync(recursive: true);
    } catch (_) {}
  });

  LibraryItem itemFor(String libDir, String folder, String preview) =>
      LibraryItem(
        category: 'cat',
        categoryPath: libDir,
        folderName: folder,
        path: '$libDir$sep$folder',
        info: ItemInfo.hardcodedDefaults,
        previewPath: preview,
        sizeInBytes: 0,
        modifiedTime: DateTime.now(),
      );

  testWidgets('管理所有快照按组默认收起，可点击展开/收起', (tester) async {
    final libA = '${tmp.path}${sep}libA';
    final libB = '${tmp.path}${sep}libB';
    for (final lib in [libA, libB]) {
      Directory('$lib${sep}item').createSync(recursive: true);
      File('$lib${sep}item${sep}preview.png').writeAsBytesSync(
        base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
        ),
      );
    }

    await tester.runAsync(() async {
      await SnapshotService.create(
        sourcePath: libA,
        root: CategoryNode(
          path: libA,
          name: 'libA',
          items: [itemFor(libA, 'item', '$libA${sep}item${sep}preview.png')],
        ),
        name: 'snapA',
        note: '',
        nestedFiles: false,
        onProgress: (done, total, message) {},
      );
      await SnapshotService.create(
        sourcePath: libB,
        root: CategoryNode(
          path: libB,
          name: 'libB',
          items: [itemFor(libB, 'item', '$libB${sep}item${sep}preview.png')],
        ),
        name: 'snapB',
        note: '',
        nestedFiles: false,
        onProgress: (done, total, message) {},
      );
    });

    final state = LibraryState();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SnapshotPanel(state: state),
          ),
        ),
      ),
    );
    await tester.pump();

    // 进入管理所有快照
    await tester.tap(find.text(Strings.t('manageAllSnapshots')));
    await tester.pump();
    for (var i = 0; i < 100; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
      if (find.text('libA').evaluate().isNotEmpty) break;
    }
    expect(find.text('libA'), findsOneWidget);
    expect(find.text('libB'), findsOneWidget);
    // 默认收起：组内快照不显示
    expect(find.text('snapA'), findsNothing);
    expect(find.text('snapB'), findsNothing);

    // 展开 A：只显示 A 的快照
    await tester.tap(find.text('libA'));
    await tester.pump();
    expect(find.text('snapA'), findsOneWidget);
    expect(find.text('snapB'), findsNothing);

    // 收起 A
    await tester.tap(find.text('libA'));
    await tester.pump();
    expect(find.text('snapA'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
