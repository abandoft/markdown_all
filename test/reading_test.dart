// ignore: deprecated_member_use
import 'package:flutter/cupertino.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:markdown_all/markdown_all.dart';

import 'widget_test.dart' show DelayedParser, host, richText;

void main() {
  testWidgets('heading semantics and text shaping follow the document', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(
        const Markdown(
          format: MarkdownFormat.html,
          data:
              '<h3 dir="rtl" lang="ar-EG">عنوان</h3><p lang="zh-Hant-TW">正文</p>',
        ),
      ),
    );
    expect(
      find.byWidgetPredicate(
        (w) => w is Semantics && w.properties.headingLevel == 3,
      ),
      findsOneWidget,
    );
    expect(
      Directionality.of(tester.element(richText('عنوان'))),
      TextDirection.rtl,
    );
    expect(
      tester.widget<Text>(richText('正文')).style!.locale!.toLanguageTag(),
      'zh-Hant-TW',
    );
  });

  testWidgets(
    'fragment navigation reveals a target deep in a mounted closed section',
    (tester) async {
      final padding = List.generate(34, (i) => '<p>Item $i</p>').join();
      final callbacks = <Uri>[];
      await tester.pumpWidget(
        host(
          Markdown(
            format: MarkdownFormat.html,
            onTapLink: callbacks.add,
            data:
                '<p><a href="#deep">Jump</a></p><details><summary>More</summary>'
                '$padding<h2 id="deep">Deep heading</h2></details>',
          ),
        ),
      );
      expect(richText('Deep heading'), findsNothing);
      await tester.tapAt(
        tester.getTopLeft(richText('Jump')) + const Offset(6, 8),
      );
      await tester.pumpAndSettle();
      expect(richText('Deep heading').hitTestable(), findsOneWidget);
      expect(callbacks, isEmpty);
    },
  );
  testWidgets('system copy preserves selected paragraphs and table columns', (
    tester,
  ) async {
    String? copied;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied = (call.arguments as Map)['text'] as String;
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await tester.pumpWidget(
      host(
        const Markdown(
          format: MarkdownFormat.html,
          data:
              '<p>First paragraph</p><p>Second paragraph</p>'
              '<table><caption>Values</caption><tr><th>A</th><th>B</th></tr>'
              '<tr><td></td><td>2</td></tr><tr><td>3</td><td></td></tr></table>',
        ),
      ),
    );
    await tester.pumpAndSettle();
    final region = tester.state<SelectableRegionState>(
      find.byType(SelectableRegion),
    );
    region.selectAll(SelectionChangedCause.keyboard);
    await tester.pump();
    void copy() => Actions.invoke(
      tester.element(richText('First paragraph')),
      CopySelectionTextIntent.copy,
    );
    copy();
    await tester.pump();
    expect(copied, 'First paragraph\nSecond paragraph\nValues\nA\tB\n\t2\n3\t');
    final a =
        tester.getTopLeft(richText('First paragraph')) + const Offset(45, 9);
    final b =
        tester.getTopLeft(richText('Second paragraph')) + const Offset(55, 9);
    final drag = await tester.startGesture(a, kind: PointerDeviceKind.mouse);
    await drag.moveTo(b);
    await drag.up();
    await tester.pump();
    copy();
    await tester.pump();
    expect(copied, contains('\nSec'));
    expect(copied, isNot(contains('First paragraph')));
    expect(copied, isNot(contains('Values')));
  });

  testWidgets(
    'keyboard links follow document order and preserve inline wrapping',
    (tester) async {
      final before = FocusNode(), after = FocusNode();
      addTearDown(before.dispose);
      addTearDown(after.dispose);
      final opened = <Uri>[];
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(platform: TargetPlatform.windows),
          home: Scaffold(
            body: Column(
              children: [
                TextButton(
                  focusNode: before,
                  onPressed: () {},
                  child: const Text('Before'),
                ),
                SizedBox(
                  width: 120,
                  child: Markdown(
                    data:
                        '[First **guide**](https://example.org/a) then [second](https://example.org/b)',
                    onTapLink: opened.add,
                  ),
                ),
                TextButton(
                  focusNode: after,
                  onPressed: () {},
                  child: const Text('After'),
                ),
              ],
            ),
          ),
        ),
      );
      expect(richText('First guide then second'), findsOneWidget);
      before.requestFocus();
      await tester.pump();
      for (var i = 0; i < 5 && !after.hasPrimaryFocus; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        if (!after.hasPrimaryFocus) {
          await tester.sendKeyEvent(LogicalKeyboardKey.enter);
          await tester.pump();
        }
      }
      expect(after.hasPrimaryFocus, isTrue);
      expect(opened.map((u) => u.path), ['/a', '/b']);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      expect(opened.last.path, '/b');
      expect(opened.length, 3);
    },
  );

  testWidgets('Cupertino hosts support selection, details and image preview', (
    tester,
  ) async {
    await tester.pumpWidget(
      CupertinoApp(
        home: CupertinoPageScaffold(
          child: Markdown(
            data:
                '<details><summary>More</summary><p>Details body</p></details>'
                '<p><img src="https://example.org/c.png" alt="Cover"></p><pre>code</pre>',
            format: MarkdownFormat.html,
            imageBuilder: (_, _) =>
                const SizedBox(width: 100, height: 40, child: Text('Cover')),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(SelectionArea), findsOneWidget);
    expect(find.byTooltip('Copy code'), findsOneWidget);
    await tester.tap(find.text('More', findRichText: true).first);
    await tester.pumpAndSettle();
    expect(richText('Details body'), findsOneWidget);
    await tester.tap(find.text('Cover'));
    await tester.pumpAndSettle();
    expect(find.byType(InteractiveViewer), findsOneWidget);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('alert dialog content can ask for the document intrinsic width', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: AlertDialog(
            content: Markdown(data: 'A paragraph.\n\n```\nshort\n```'),
          ),
        ),
      ),
    );
    expect(richText('A paragraph.'), findsOneWidget);
    expect(find.byTooltip('Copy code'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('SVG image decoding, HTML dimensions and full-size preview', (
    tester,
  ) async {
    const url = 'https://example.org/badge.SVG?v=2';
    var requests = 0;
    final picture = await tester.runAsync(
      () => http.runWithClient(
        () => vg.loadPicture(const SvgNetworkLoader(url), null),
        () => MockClient((request) async {
          expect(request.url.toString(), url);
          requests++;
          return http.Response(
            '<svg xmlns="http://www.w3.org/2000/svg" width="80" height="30">'
            '<rect width="80" height="30" fill="blue"/></svg>',
            200,
          );
        }),
      ),
    );
    expect(picture!.size, const Size(80, 30));
    picture.picture.dispose();
    expect(requests, 1);
    await tester.pumpWidget(
      host(
        const Markdown(
          format: MarkdownFormat.html,
          data: '<img src="$url" alt="Build" width="40" height="15">',
        ),
      ),
    );
    await tester.pumpAndSettle();
    final svg = find.byType(SvgPicture);
    expect(tester.getSize(svg), const Size(40, 15));
    expect(tester.widget<SvgPicture>(svg).semanticsLabel, 'Build');
    await tester.tap(svg);
    await tester.pumpAndSettle();
    final preview = find.descendant(
      of: find.byType(InteractiveViewer),
      matching: svg,
    );
    expect(tester.widget<SvgPicture>(preview).width, isNull);
    expect(tester.widget<SvgPicture>(preview).height, isNull);
  });

  testWidgets(
    'a failing custom highlighter leaves the source and copy action available',
    (tester) async {
      final errors = <Object>[];
      await tester.pumpWidget(
        host(
          Markdown(
            data: '```dart\n  code();\n```',
            highlighter: (_, _, _, _) => throw StateError('highlight failed'),
            onError: (error, _) => errors.add(error),
          ),
        ),
      );
      expect(richText('  code();\n'), findsOneWidget);
      expect(find.byTooltip('Copy code'), findsOneWidget);
      expect(errors.single, isA<StateError>());
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'debounced previews keep the previous document and drop intermediate edits',
    (tester) async {
      final parser = DelayedParser();
      final notified = <String>[];
      Future<void> show(String data, {MarkdownParser? override}) =>
          tester.pumpWidget(
            host(
              Markdown(
                data: data,
                parser: override ?? parser,
                asyncThreshold: 0,
                previewDebounce: const Duration(milliseconds: 70),
                onDocument: (doc) => notified.add(doc.plainText),
              ),
            ),
          );
      await show('old');
      parser.pending['old']!.complete(parser.parse('old'));
      await tester.pump();
      await show('first edit');
      await tester.pump(const Duration(milliseconds: 40));
      await show('latest');
      await tester.pump(const Duration(milliseconds: 75));
      expect(parser.pending.keys, ['old', 'latest']);
      expect(richText('old'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      parser.pending['latest']!.complete(parser.parse('latest'));
      await tester.pumpAndSettle();
      expect(richText('latest'), findsOneWidget);
      expect(notified, ['old', 'latest']);
      await show('slow edit');
      await tester.pump(const Duration(milliseconds: 75));
      await show('superseded');
      await tester.pump(const Duration(milliseconds: 75));
      await show('final edit');
      await tester.pump(const Duration(milliseconds: 75));
      expect(parser.pending.keys, isNot(contains('superseded')));
      expect(parser.pending.keys, isNot(contains('final edit')));
      parser.pending['slow edit']!.complete(parser.parse('slow edit'));
      await tester.pump();
      parser.pending['final edit']!.complete(parser.parse('final edit'));
      await tester.pumpAndSettle();
      expect(notified, ['old', 'latest', 'final edit']);
      await show('new account', override: DelayedParser());
      expect(richText('final edit'), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
    },
  );

  testWidgets(
    'long read-only documents mount a window and reveal folded offscreen targets',
    (tester) async {
      final controller = MarkdownController();
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      final paragraphs = List.generate(
        300,
        (i) => 'Paragraph $i.',
      ).join('\n\n');
      final data =
          '$paragraphs\n\n'
          '<details><summary>Outer</summary><details><summary>Inner</summary>'
          '<h2 id="destination">Destination</h2></details></details>';
      expect(await controller.scrollToAnchor('destination'), isFalse);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 360,
                height: 600,
                child: Markdown(
                  data: data,
                  selectable: false,
                  scrollable: true,
                  controller: controller,
                  scrollController: scroll,
                ),
              ),
            ),
          ),
        ),
      );
      final mounted = find
          .byWidgetPredicate(
            (w) =>
                w is Text &&
                (w.textSpan?.toPlainText().startsWith('Paragraph ') ?? false),
          )
          .evaluate()
          .length;
      expect(mounted, inInclusiveRange(1, 60));
      expect(richText('Paragraph 298.'), findsNothing);
      expect(await controller.scrollToAnchor('missing'), isFalse);
      final jump = controller.scrollToAnchor('destination');
      await tester.pump();
      await tester.pumpAndSettle();
      expect(await jump, isTrue);
      expect(richText('Destination').hitTestable(), findsOneWidget);
      expect(scroll.offset, greaterThan(0));
      await tester.pumpWidget(const SizedBox());
      expect(await controller.scrollToAnchor('destination'), isFalse);
      expect(tester.takeException(), isNull);
    },
  );
}
