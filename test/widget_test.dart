import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:markdown_all/markdown_all.dart';

Widget host(
  Widget child, {
  double width = 360,
  Brightness brightness = Brightness.light,
}) => MaterialApp(
  theme: ThemeData(brightness: brightness),
  home: Scaffold(
    body: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: width,
        child: SingleChildScrollView(child: child),
      ),
    ),
  ),
);

Finder richText(String value) => find.byWidgetPredicate(
  (w) => w is Text && w.textSpan?.toPlainText() == value,
);

void main() {
  testWidgets(
    'a stale asynchronous parse cannot replace newer language content',
    (tester) async {
      final parser = DelayedParser();
      await tester.pumpWidget(
        host(MarkdownAll(data: 'English', parser: parser, asyncThreshold: 0)),
      );
      await tester.pumpWidget(
        host(MarkdownAll(data: '中文', parser: parser, asyncThreshold: 0)),
      );
      parser.pending['中文']!.complete(MarkdownParser().parse('中文'));
      await tester.pump();
      parser.pending['English']!.complete(MarkdownParser().parse('English'));
      await tester.pump();
      expect(find.text('中文', findRichText: true), findsWidgets);
      expect(find.text('English', findRichText: true), findsNothing);
    },
  );
  testWidgets('nested images respect the available list and table cell width', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(
        MarkdownAll(
          data:
              '- ![cover](https://example.com/a.png)\n\n|Image|Other|\n|---|---|\n|![cell](https://example.com/b.png)|x|',
          imageBuilder: (_, _) => const SizedBox(
            width: 800,
            height: 400,
            child: ColoredBox(color: Colors.blue),
          ),
        ),
        width: 220,
      ),
    );
    expect(tester.takeException(), null);
  });
  testWidgets('footnote references scroll to the generated list item ID', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MarkdownAll(
            scrollable: true,
            scrollController: controller,
            data:
                'Reference[^note]\n\n${List.generate(25, (i) => 'Paragraph $i').join('\n\n')}\n\n[^note]: Footnote body',
          ),
        ),
      ),
    );
    // The generated footnote link is inside a superscript.
    await tester.tapAt(
      tester.getTopLeft(
            find
                .byWidgetPredicate(
                  (w) =>
                      w is Text &&
                      w.textSpan?.toPlainText(includePlaceholders: false) ==
                          '1',
                )
                .first,
          ) +
          const Offset(3, 4),
    );
    await tester.pumpAndSettle();
    expect(controller.offset, greaterThan(0));
    expect(tester.takeException(), null);
  });
  testWidgets(
    'narrow GFM document supports code and table overflow without page overflow',
    (tester) async {
      await tester.pumpWidget(
        host(
          MarkdownAll(
            data:
                '''# Title

Paragraph **bold**, *italic*, ~~deleted~~ and <kbd>Ctrl</kbd>.

> Quoted text

- [x] Task
  - Nested

| Name | Value | Extra |
| :--- | ---: | :---: |
| Example | 42 | Third |

```gdscript
extends Node
func _ready():
    print("${'wide ' * 40}")
```
''',
          ),
          width: 260,
        ),
      );
      expect(find.text('Title', findRichText: true), findsWidgets);
      expect(find.byType(Table), findsOneWidget);
      expect(find.byTooltip('Copy code'), findsOneWidget);
      expect(tester.takeException(), null);
    },
  );

  testWidgets('code copying retains exact whitespace and entities', (
    tester,
  ) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    const code = 'if a < b:\n\tprint("&中文")\n';
    await tester.pumpWidget(
      host(
        const MarkdownAll(
          data: '```gdscript\n$code```',
          labels: MarkdownLabels.zh(),
        ),
      ),
    );
    await tester.tap(find.byTooltip('复制代码'));
    await tester.pump();
    expect(copied, code);
    expect(find.byTooltip('已复制'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets(
    'short unlabelled resource snippets use only their actual lines',
    (tester) async {
      const source = '```\ntimer 3\n```';
      await tester.pumpWidget(host(const MarkdownAll(data: source)));
      final block = tester.getRect(find.byType(MarkdownAll));
      final line = tester.getRect(richText('timer 3\n'));
      expect(block.height, kMinInteractiveDimension);
      expect(line.center.dy, closeTo(block.center.dy, .1));
      expect(
        tester.getSize(find.byType(IconButton)).shortestSide,
        greaterThanOrEqualTo(kMinInteractiveDimension),
      );

      await tester.pumpWidget(
        host(const MarkdownAll(data: '```\nfirst\nsecond\nthird\n```')),
      );
      final threeLines = tester.getRect(richText('first\nsecond\nthird\n'));
      expect(threeLines.height, closeTo(3 * line.height, 1));
      expect(
        tester.getSize(find.byType(MarkdownAll)).height,
        closeTo(threeLines.height + 16, .1),
      );

      await tester.pumpWidget(
        host(const MarkdownAll(data: '```gdscript\ntimer 3\n```')),
      );
      expect(find.text('gdscript'), findsOneWidget);
      expect(tester.getSize(find.byType(MarkdownAll)).height, lessThan(64));
    },
  );

  testWidgets('copy stays clear of the code through horizontal scrolling', (
    tester,
  ) async {
    const code = 'await get_tree().create_timer(3).timeout';
    for (final (width, direction) in [
      (328.0, TextDirection.ltr),
      (220.0, TextDirection.rtl),
      (80.0, TextDirection.ltr),
    ]) {
      await tester.pumpWidget(
        host(
          MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(1.6)),
            child: Directionality(
              textDirection: direction,
              child: MarkdownAll(key: ValueKey(width), data: '```\n$code\n```'),
            ),
          ),
          width: width,
        ),
      );
      final scroll = find.byWidgetPredicate(
        (w) =>
            w is SingleChildScrollView && w.scrollDirection == Axis.horizontal,
      );
      final viewport = tester.getRect(scroll);
      final copy = tester.getRect(find.byType(IconButton));
      expect(viewport.overlaps(copy), isFalse);
      final position = tester
          .state<ScrollableState>(
            find.descendant(of: scroll, matching: find.byType(Scrollable)),
          )
          .position;
      expect(position.maxScrollExtent, greaterThan(0));
      await tester.drag(scroll, const Offset(-1500, 0));
      await tester.pumpAndSettle();
      expect(position.pixels, closeTo(position.maxScrollExtent, .1));
      final codeText = richText('$code\n');
      final paragraph = tester.renderObject<RenderParagraph>(
        find.descendant(of: codeText, matching: find.byType(RichText)),
      );
      final lastChar = paragraph
          .getBoxesForSelection(
            const TextSelection(
              baseOffset: code.length - 1,
              extentOffset: code.length,
            ),
          )
          .single
          .toRect()
          .shift(tester.getTopLeft(codeText));
      expect(viewport.contains(lastChar.center), isTrue);
      expect(lastChar.left, greaterThanOrEqualTo(viewport.left));
      expect(lastChar.right, lessThanOrEqualTo(viewport.right));
      expect(tester.getRect(find.byType(IconButton)), copy);
      expect(copy.overlaps(lastChar), isFalse);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('HTML pre preserves intentional blank lines, spaces and breaks', (
    tester,
  ) async {
    const source = '\n  sample  \n\nnext\n\n';
    String? highlighted;
    await tester.pumpWidget(
      host(
        MarkdownAll(
          format: MarkdownFormat.html,
          data: '<pre><code>\n  sample  <br>\nnext\n\n</code></pre>',
          highlighter: (code, _, style, _) {
            highlighted = code;
            return TextSpan(text: code, style: style);
          },
        ),
      ),
    );
    expect(highlighted, source);
    final display = tester.widget<Text>(richText(source));
    final height = tester.getSize(richText(source)).height;
    await tester.pumpWidget(host(const MarkdownAll(data: '```\nnext\n```')));
    expect(height, closeTo(5 * tester.getSize(richText('next\n')).height, 1));
    expect(display.textSpan!.toPlainText(), source);
  });

  testWidgets('a replacement code sample starts at its first column', (
    tester,
  ) async {
    final scroll = find.byWidgetPredicate(
      (w) => w is SingleChildScrollView && w.scrollDirection == Axis.horizontal,
    );
    Future<void> show(String prefix) => tester.pumpWidget(
      host(MarkdownAll(data: '```\n$prefix ${'long line ' * 10}\n```')),
    );
    await show('first');
    await tester.drag(scroll, const Offset(-180, 0));
    await tester.pumpAndSettle();
    expect(
      tester.widget<SingleChildScrollView>(scroll).controller!.offset,
      greaterThan(0),
    );
    await show('updated');
    expect(tester.widget<SingleChildScrollView>(scroll).controller!.offset, 0);
  });

  testWidgets(
    'empty HTML wrappers add no gaps and inline spaces collapse across tags',
    (tester) async {
      await tester.pumpWidget(
        host(
          const MarkdownAll(
            format: MarkdownFormat.html,
            data:
                '<p>  A <b> bold </b> <i> word </i> <br> next&nbsp;line  </p>'
                '<div><p>  <em></em> </p></div><blockquote> </blockquote><p>B</p><section>\n</section>',
            style: MarkdownStyle(blockSpacing: 9),
          ),
        ),
      );
      final first = tester.getRect(richText('A bold word\nnext\u00a0line'));
      final last = tester.getRect(richText('B'));
      expect(last.top - first.bottom, 9);
      expect(
        tester.getSize(find.byType(MarkdownAll)).height,
        closeTo(last.bottom - first.top, .1),
      );
    },
  );

  testWidgets('task markers and wrapped list items share a text column', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(
        const MarkdownAll(
          format: MarkdownFormat.html,
          data:
              '<ul><li><p><input type="checkbox" checked> First</p>'
              '<ul><li>Nested</li></ul></li><li>Second</li></ul>'
              '<ol start="99"><li>Ninety nine</li><li>One hundred</li></ol>',
        ),
      ),
    );
    final task = tester.getRect(richText('First'));
    final ordinary = tester.getRect(richText('Second'));
    expect(task.left, ordinary.left);
    expect(
      tester.getRect(find.byIcon(Icons.check_box_outlined)).right,
      lessThan(task.left),
    );
    expect(tester.getRect(richText('Nested')).left, greaterThan(task.left));
    expect(
      tester.getRect(richText('Ninety nine')).left,
      tester.getRect(richText('One hundred')).left,
    );
    expect(find.text('100.'), findsOneWidget);
  });

  testWidgets('tables fit their parent and retain blocks and alignment in cells', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(
        const MarkdownAll(
          format: MarkdownFormat.html,
          data:
              '<blockquote><table><tr><td align="right"><p>First</p><p>Second</p></td>'
              '<td><pre><code>run</code></pre></td></tr></table></blockquote>',
        ),
        width: 250,
      ),
    );
    final grid = tester.getRect(find.byType(Table));
    final document = tester.getRect(find.byType(MarkdownAll));
    expect(grid.left, greaterThan(document.left));
    expect(grid.right, closeTo(document.right, .1));
    expect(
      tester.getRect(richText('First')).bottom,
      lessThan(tester.getRect(richText('Second')).top),
    );
    final label = tester.widget<RichText>(
      find.descendant(of: richText('First'), matching: find.byType(RichText)),
    );
    expect(label.textAlign, TextAlign.right);
    expect(find.byTooltip('Copy code'), findsOneWidget);

    await tester.pumpWidget(
      host(
        const MarkdownAll(data: '|a|b|c|d|\n|---|---|---|---|\n|1|2|3|4|'),
        width: 180,
      ),
    );
    final scroll = find.ancestor(
      of: find.byType(Table),
      matching: find.byWidgetPredicate(
        (w) =>
            w is SingleChildScrollView && w.scrollDirection == Axis.horizontal,
      ),
    );
    expect(tester.getSize(scroll).width, 180);
    expect(tester.getSize(find.byType(Table)).width, greaterThan(180));
    expect(tester.takeException(), isNull);
  });

  testWidgets('explicit HTML does not transform literal Markdown', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(
        const MarkdownAll(
          data: '<p>**literal**</p>',
          format: MarkdownFormat.html,
        ),
      ),
    );
    expect(find.text('**literal**', findRichText: true), findsWidgets);
    expect(tester.takeException(), null);
  });

  testWidgets('safe links reach callbacks and dangerous links never do', (
    tester,
  ) async {
    Uri? opened;
    await tester.pumpWidget(
      host(
        MarkdownAll(
          data: '[site](https://example.com)',
          onTapLink: (uri) => opened = uri,
        ),
      ),
    );
    await tester.tapAt(
      tester.getTopLeft(find.text('site', findRichText: true).first) +
          const Offset(8, 8),
    );
    expect(opened.toString(), 'https://example.com');
    opened = null;
    await tester.pumpWidget(
      host(
        MarkdownAll(
          data: '<a href="javascript:evil()">site</a>',
          format: MarkdownFormat.html,
          onTapLink: (uri) => opened = uri,
        ),
      ),
    );
    await tester.tapAt(
      tester.getTopLeft(find.text('site', findRichText: true).first) +
          const Offset(8, 8),
    );
    expect(opened, null);
  });

  testWidgets(
    'media callbacks get validated IDs and unknown media has a fallback',
    (tester) async {
      final seen = <String>[];
      await tester.pumpWidget(
        host(
          MarkdownAll(
            format: MarkdownFormat.html,
            data:
                '<div data-media-id="allowed123"></div>'
                '<div class="community-media-slot" data-community-media-id="unknown123"></div>'
                '<div class="community-media-slot" data-community-media-id="../bad"></div>',
            mediaBuilder: (_, id) {
              seen.add(id);
              return id == 'allowed123' ? const Text('authorized image') : null;
            },
          ),
        ),
      );
      expect(seen, ['allowed123', 'unknown123']);
      expect(find.text('authorized image'), findsOneWidget);
      expect(find.text('Media unavailable'), findsOneWidget);
    },
  );

  testWidgets('images use application builders and open a zoomable preview', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(
        MarkdownAll(
          data: '![Cover](https://example.com/image.png)',
          imageBuilder: (_, image) =>
              SizedBox(width: 180, height: 100, child: Text(image.alt)),
        ),
      ),
    );
    await tester.tap(find.text('Cover'));
    await tester.pumpAndSettle();
    expect(find.byType(InteractiveViewer), findsOneWidget);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), null);
  });

  testWidgets('details expand and theme changes refresh code styling', (
    tester,
  ) async {
    const data =
        '<details><summary>More</summary><p>Hidden</p></details>\n\n```json\n{"a": true}\n```';
    await tester.pumpWidget(host(const MarkdownAll(data: data)));
    expect(find.text('Hidden', findRichText: true), findsNothing);
    await tester.tap(find.text('More', findRichText: true).first);
    await tester.pumpAndSettle();
    expect(find.text('Hidden', findRichText: true), findsWidgets);
    await tester.pumpWidget(
      host(const MarkdownAll(data: data), brightness: Brightness.dark),
    );
    expect(tester.takeException(), null);
  });

  testWidgets('same-document anchors scroll in the enclosing scroll view', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MarkdownAll(
            scrollable: true,
            scrollController: controller,
            data:
                '[jump](#target)\n\n${List.generate(25, (i) => 'Paragraph $i').join('\n\n')}\n\n# Target\n\nEnd',
          ),
        ),
      ),
    );
    await tester.tapAt(
      tester.getTopLeft(find.text('jump', findRichText: true).first) +
          const Offset(8, 8),
    );
    await tester.pumpAndSettle();
    expect(controller.offset, greaterThan(0));
    expect(tester.takeException(), null);
  });

  testWidgets('limits use the error callback and safe error UI', (
    tester,
  ) async {
    Object? failure;
    await tester.pumpWidget(
      host(
        MarkdownAll(
          data: 'too long',
          parser: MarkdownParser(
            policy: const MarkdownPolicy(maxSourceLength: 2),
          ),
          onError: (error, _) => failure = error,
        ),
      ),
    );
    expect(failure, isFormatException);
    expect(find.text('Could not display content'), findsOneWidget);
  });

  testWidgets('large text scaling, RTL and repeated headings do not overflow', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(2)),
            child: Directionality(
              textDirection: TextDirection.rtl,
              child: SizedBox(
                width: 260,
                child: const SingleChildScrollView(
                  child: MarkdownAll(
                    data: '# عنوان\n\n# عنوان\n\n1. مرحبا\n\n```json\n{}\n```',
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    expect(tester.takeException(), null);
  });

  test(
    'supported highlighters preserve exact original code including unknown languages',
    () {
      for (final language in [
        'gdscript',
        'gd',
        'gdshader',
        'csharp',
        'cpp',
        'dart',
        'js',
        'typescript',
        'json',
        'python',
        'bash',
        'xml',
        'css',
        'yaml',
        'sql',
        'unknown',
        '',
      ]) {
        const code =
            '@export var count = 12 # 中文\nfunc _ready():\n\tprint("<a>&")\n';
        final span = MarkdownHighlighter.highlight(
          code,
          language,
          const TextStyle(),
          Brightness.light,
        );
        expect(span.toPlainText(), code, reason: language);
        if (language == 'gdscript') expect(span.children, isNotEmpty);
      }
    },
  );
}

class DelayedParser extends MarkdownParser {
  final pending = <String, Completer<MarkdownDocument>>{};
  @override
  Future<MarkdownDocument> parseAsync(
    String source, {
    MarkdownFormat format = MarkdownFormat.markdown,
  }) => (pending[source] = Completer<MarkdownDocument>()).future;
}
