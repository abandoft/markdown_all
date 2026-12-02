// Optional manual visual check; generated PNGs stay under ignored build/.
// flutter test tool/preview_test.dart --dart-define=PREVIEW_FONT=/path/to/font.ttf
import 'dart:io';
import 'dart:ui' as ui;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

// The showcase is deliberately outside the package's public library.
// ignore: avoid_relative_lib_imports
import '../example/lib/main.dart';

void main() {
  testWidgets('render light and dark package showcase', (tester) async {
    const font = String.fromEnvironment('PREVIEW_FONT');
    const codeFont = String.fromEnvironment(
      'PREVIEW_CODE_FONT',
      defaultValue: font,
    );
    await tester.runAsync(() async {
      await (FontLoader(
        'MaterialIcons',
      )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
    });
    await tester.runAsync(() async {
      for (final entry in {'Roboto': font, 'monospace': codeFont}.entries) {
        if (entry.value.isEmpty) continue;
        final data = ByteData.sublistView(
          await File(entry.value).readAsBytes(),
        );
        await (FontLoader(entry.key)..addFont(Future.value(data))).load();
      }
    });
    tester.view.physicalSize = const Size(980, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final key = GlobalKey();
    await tester.pumpWidget(RepaintBoundary(key: key, child: const Showcase()));
    await tester.pumpAndSettle();
    for (final theme in ['light', 'dark']) {
      if (theme == 'dark') {
        await tester.tap(find.byTooltip('Theme'));
        await tester.pumpAndSettle();
      }
      expect(tester.takeException(), null);
      await tester.runAsync(() async {
        final boundary =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await boundary.toImage();
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        final file = File('build/preview-$theme.png');
        await file.parent.create(recursive: true);
        await file.writeAsBytes(bytes!.buffer.asUint8List());
        image.dispose();
      });
    }
  });
}
