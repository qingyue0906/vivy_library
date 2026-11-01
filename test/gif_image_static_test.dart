import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import 'package:vivy_library/services/settings_service.dart';
import 'package:vivy_library/widgets/gif_image.dart';

void main() {
  testWidgets('GifImage static mode renders the first frame at target width',
      (tester) async {
    final dir = await tester.runAsync(
      () => Directory.systemTemp.createTemp('vivy_gif_freeze_test'),
    );
    addTearDown(() async {
      await dir!.delete(recursive: true);
    });

    final first = img.Image(width: 64, height: 64);
    img.fill(first, color: img.ColorRgb8(255, 0, 0));
    final second = img.Image(width: 64, height: 64);
    img.fill(second, color: img.ColorRgb8(0, 255, 0));
    first.addFrame(second);

    final file = File('${dir!.path}/anim.gif');
    await tester.runAsync(
      () => file.writeAsBytes(img.encodeGif(first)),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 40,
            height: 40,
            child: GifImage(
              file: file,
              gifMode: GifDisplayMode.static,
              cacheWidth: 8,
              filterQuality: FilterQuality.none,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(tester.takeException(), isNull);
    final image = tester.widget<Image>(find.byType(Image));
    expect(image.filterQuality, FilterQuality.none);
    final raw = tester.widget<RawImage>(find.byType(RawImage));
    expect(raw.image, isNotNull);
    expect(raw.image!.width, 8);
  });
}
