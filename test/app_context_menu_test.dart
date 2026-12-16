import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:vivy_library/services/translations.dart';
import 'package:vivy_library/theme/app_theme.dart';
import 'package:vivy_library/widgets/app_context_menu.dart';

void main() {
  testWidgets('AppContextMenu 支持二级菜单并能执行子项', (tester) async {
    var ran = false;
    const metrics = AppContextMenuMetrics.regular;

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(locale: AppLocale.zhHans),
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: ElevatedButton(
                onPressed: () {
                  showAppContextMenu(
                    context: context,
                    position: const Offset(120, 120),
                    metrics: metrics,
                    children: [
                      appContextMenuItem(
                        metrics: metrics,
                        icon: Icons.edit,
                        label: '编辑',
                        onPressed: () {},
                      ),
                      appContextMenuDivider(context, metrics),
                      appContextMenuSubmenu(
                        metrics: metrics,
                        icon: Icons.code,
                        label: '脚本',
                        children: [
                          appContextMenuItem(
                            metrics: metrics,
                            icon: Icons.code,
                            label: '测试脚本',
                            onPressed: () => ran = true,
                          ),
                        ],
                      ),
                    ],
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('编辑'), findsOneWidget);
    expect(find.text('脚本'), findsOneWidget);
    expect(find.text('测试脚本'), findsNothing);

    // 悬停展开二级菜单
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(find.text('脚本')));
    await tester.pumpAndSettle();
    expect(find.text('测试脚本'), findsOneWidget);

    await tester.tap(find.text('测试脚本'));
    await tester.pumpAndSettle();
    expect(ran, isTrue);
    expect(find.text('编辑'), findsNothing);
    expect(find.text('测试脚本'), findsNothing);
  });

  testWidgets('右侧空间不足时二级菜单翻到左侧且紧贴主菜单', (tester) async {
    tester.view.physicalSize = const Size(500, 400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    const metrics = AppContextMenuMetrics.regular;

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(locale: AppLocale.zhHans),
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: ElevatedButton(
                onPressed: () {
                  showAppContextMenu(
                    context: context,
                    position: const Offset(370, 100),
                    metrics: metrics,
                    children: [
                      appContextMenuItem(
                        metrics: metrics,
                        icon: Icons.edit,
                        label: '编辑',
                        onPressed: () {},
                      ),
                      appContextMenuSubmenu(
                        metrics: metrics,
                        icon: Icons.code,
                        label: '脚本',
                        children: [
                          appContextMenuItem(
                            metrics: metrics,
                            icon: Icons.code,
                            label: '测试脚本',
                            onPressed: () {},
                          ),
                        ],
                      ),
                    ],
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(find.text('脚本')));
    await tester.pumpAndSettle();

    final parentRect = tester.getRect(
      find.ancestor(of: find.text('编辑'), matching: find.byType(Material)).first,
    );
    final submenuRect = tester.getRect(
      find
          .ancestor(of: find.text('测试脚本'), matching: find.byType(Material))
          .first,
    );
    // 翻到左侧后，子菜单右边缘应紧贴主菜单左边缘，中间无空隙。
    expect(submenuRect.right, closeTo(parentRect.left, 0.01));
  });
}
