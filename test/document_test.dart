import 'package:flutter_test/flutter_test.dart';
import 'package:markdown_all/markdown_all.dart';

Iterable<MarkdownNode> walk(List<MarkdownNode> nodes) sync* {
  for (final node in nodes) {
    yield node;
    yield* walk(node.children);
  }
}

void main() {
  test(
    'concurrent readers share a parse until the parser cache is cleared',
    () async {
      final parser = MarkdownParser();
      final first = parser.parseAsync('# One');
      expect(parser.parseAsync('# One'), same(first));
      parser.clearCache();
      final next = parser.parseAsync('# One');
      expect(next, isNot(same(first)));
      await first;
      final result = await next;
      expect(parser.parse('# One'), same(result));
    },
  );
  test('plain text follows reading order and keeps code whitespace', () {
    final parser = MarkdownParser();
    MarkdownDocument html(String source) =>
        parser.parse(source, format: MarkdownFormat.html);
    expect(parser.parse('Alpha\n\nBeta').plainText, 'Alpha\nBeta');
    expect(
      html(
        '<ul><li>Alpha<ul><li>Nested</li></ul></li><li>Beta</li></ul>',
      ).plainText,
      'Alpha\nNested\nBeta',
    );
    expect(
      html(
        '<p>  First <b> bold</b>   word <br> line&nbsp;two </p>'
        '<table><caption>Prices</caption><tr><th>A</th><th>B</th></tr>'
        '<tr><td></td><td>3</td></tr></table>'
        '<p><img src="https://example.org/a.svg" alt="Cover"></p>'
        '<pre><code>  x\n\n</code></pre><p>End</p>',
      ).plainText,
      'First bold word\nline\u00a0two\nPrices\nA\tB\n\t3\nCover\n  x\n\nEnd',
    );
    expect(
      html('<pre><code>\n  x\t\n\n</code></pre>').plainText,
      '\n  x\t\n\n',
    );
  });

  test(
    'GFM literal tilde runs and protocol autolinks follow their delimiters',
    () {
      final parser = MarkdownParser();
      final doc = parser.parse(
        'This is ~~~literal~~~ and ~~struck~~.\n\n'
        'mailto:a.b-c_d@a.b. xmpp:foo@bar.baz/txt@bin.com/more',
      );
      expect(doc.html, contains('~~~literal~~~ and <del>struck</del>'));
      expect(
        doc.html,
        contains('<a href="mailto:a.b-c_d@a.b">mailto:a.b-c_d@a.b</a>.'),
      );
      expect(doc.html, contains('<a>xmpp:foo@bar.baz/txt@bin.com</a>/more'));
      expect(parser.parse('mailto:a@b.co-').html, isNot(contains('href=')));
      expect(
        parser.parse('~~~dart\n~~~literal~~~\n~~~').plainText,
        '~~~literal~~~\n',
      );
      expect(
        parser.parse('\x60mailto:a@b.co\x60').html,
        contains('<code>mailto:a@b.co</code>'),
      );
    },
  );
  test(
    'GFM lists, tasks, tables, autolinks, strike and inline HTML share a tree',
    () {
      final doc = MarkdownParser().parse('''# Hello 中文

~~removed~~ **strong** <kbd>Ctrl</kbd> https://example.com

- [x] done
- [ ] pending

3. three
4. four

| Left | Right |
| :--- | ---: |
| A | B |

<details><summary>More</summary><p>Safe <em>HTML</em></p></details>
''');
      final nodes = walk(doc.nodes).toList();
      for (final tag in [
        'h1',
        'del',
        'strong',
        'kbd',
        'a',
        'ul',
        'ol',
        'input',
        'table',
        'details',
        'summary',
      ]) {
        expect(nodes.any((n) => n.tag == tag), true, reason: tag);
      }
      expect(
        nodes
            .where((n) => n.tag == 'input')
            .map((n) => n.attributes.containsKey('checked')),
        [true, false],
      );
      expect(nodes.firstWhere((n) => n.tag == 'ol').attributes['start'], '3');
      expect(
        nodes.where((n) => n.tag == 'th').map((n) => n.attributes['align']),
        ['left', 'right'],
      );
      expect(doc.headings.single.id, 'hello-中文');
      expect(() => doc.nodes.clear(), throwsUnsupportedError);
    },
  );

  test('HTML format is explicit, never reinterprets literal markdown', () {
    final parser = MarkdownParser();
    const source =
        '<p>**literal** _not italic_</p><pre><code class="language-gdscript">if a &lt; b:\n\tprint("&amp;")\n</code></pre>';
    final doc = parser.parse(source, format: MarkdownFormat.html);
    expect(doc.html, contains('**literal** _not italic_'));
    expect(
      walk(doc.nodes).firstWhere((n) => n.tag == 'pre').textContent,
      'if a < b:\n\tprint("&")\n',
    );
    expect(parser.parse(doc.html, format: MarkdownFormat.html).html, doc.html);
  });

  test(
    'code is never treated as HTML or translated, including nested fences',
    () {
      const code = '<script>hello()</script>\n**bold** & \\ # 中文\n```\n';
      final doc = MarkdownParser().parse('````gdscript\n$code````');
      final node = walk(doc.nodes).firstWhere((n) => n.tag == 'code');
      expect(node.textContent, code);
      expect(node.attributes['class'], 'language-gdscript');
      expect(doc.html, contains('&lt;script&gt;'));
    },
  );

  test(
    'filters dangerous trees, attributes and unsafe URLs, not safe text',
    () {
      final doc = MarkdownParser().parse(
        '''<script>evil()</script><style>bad()</style><iframe>bad()</iframe>
<svg><a>hidden</a></svg><form>secret</form><unknown>keep</unknown>
<a href="java&#x73;cript:evil()" onclick="evil()">text</a>
<img src="file:///secret" onerror="evil()" style="background:url(file:///secret)">
<input type="text" value="secret"><input type="checkbox" checked>
<p style="color:red" data-any="x">visible</p>''',
        format: MarkdownFormat.html,
      );
      expect(doc.html, isNot(contains('evil')));
      expect(doc.html, isNot(contains('bad()')));
      expect(doc.html, isNot(contains('secret')));
      expect(doc.html, isNot(contains('style=')));
      expect(doc.html, contains('keep'));
      expect(doc.html, contains('type="checkbox" disabled="" checked=""'));
    },
  );

  test('relative URLs require a base and media slots preserve only valid IDs', () {
    final parser = MarkdownParser(
      policy: MarkdownPolicy(baseUri: Uri.parse('https://example.com/docs/')),
    );
    final doc = parser.parse(
      '<a href="guide">Guide</a><img src="/img.png">'
      '<div class="community-media-slot evil" data-community-media-id="abcdefgh1234" onclick="evil()"></div>'
      '<div class="community-media-slot" data-community-media-id="../../secret"></div>',
      format: MarkdownFormat.html,
    );
    expect(doc.html, contains('https://example.com/docs/guide'));
    expect(doc.html, contains('https://example.com/img.png'));
    expect(doc.html, contains('data-community-media-id="abcdefgh1234"'));
    expect(doc.html, isNot(contains('evil')));
    expect(doc.html, isNot(contains('../')));
    expect(
      MarkdownParser().parse('![image](/relative)').html,
      isNot(contains('src=')),
    );
  });

  test('public and legacy media placeholders survive an HTML round trip', () {
    const markup =
        '<div data-media-id="chart-001"></div>'
        '<div class="community-media-slot" data-community-media-id="audio-001"></div>'
        '<div data-media-id="video-001" class="community-media-slot" data-community-media-id="old-id-01"></div>'
        '<div data-media-id="short"></div>'
        '<p data-media-id="notes-001">Notes</p>';
    final parser = MarkdownParser();
    final doc = parser.parse(markup, format: MarkdownFormat.html);
    expect(doc.nodes.map((node) => node.mediaId), [
      'chart-001',
      'audio-001',
      'video-001',
      null,
      null,
    ]);
    expect(doc.nodes[1].attributes['data-community-media-id'], 'audio-001');
    expect(doc.nodes[2].attributes, {'data-media-id': 'video-001'});
    expect(parser.parse(doc.html, format: MarkdownFormat.html).html, doc.html);
  });

  test(
    'URL policy blocks local capabilities before callbacks or image loads',
    () {
      const policy = MarkdownPolicy();
      for (final url in [
        'javascript:alert(1)',
        'data:image/png;base64,a',
        'file:///a',
        'asset:/a',
        'https://user:password@example.com/x',
        'https://localhost/a',
        'http://127.0.0.1',
        'http://10.0.0.2',
        'http://172.16.1.1',
        'http://192.168.1.1',
        'http://169.254.169.254',
        'http://[::1]',
        'http://[::ffff:127.0.0.1]',
        'http://2130706433',
        'http://0177.0.0.1',
        'http://127.1',
        'http://9999999999999999999999.0.0.1',
        'https://example.com\\@localhost/a',
        'java\nscript:x',
      ]) {
        expect(policy.resolveUrl(url), null, reason: url);
      }
      expect(
        policy.resolveUrl('https://example.com/image.png?x=1&y=2'),
        isNotNull,
      );
      expect(policy.resolveUrl('#heading'), isNotNull);
      expect(policy.resolveUrl('mailto:author@example.com'), isNotNull);
      expect(policy.resolveUrl('mailto:author@example.com', image: true), null);
      expect(
        const MarkdownPolicy(
          allowImages: false,
        ).resolveUrl('https://example.com/a.png', image: true),
        null,
      );
    },
  );

  test('anchors are stable, unique and preserve explicit HTML IDs', () {
    final doc = MarkdownParser().parse(
      '# Hello\n\n# Hello\n\n<h2 id="hello">Title</h2>\n\n# 中文 标题',
    );
    expect(doc.headings.map((h) => h.id), [
      'hello',
      'hello-1',
      'hello-2',
      '中文-标题',
    ]);
  });

  test('numbered heading IDs skip explicit IDs in the same sequence', () {
    final doc = MarkdownParser().parse(
      '<h2 id="part-1">Intro</h2><h2>Part</h2><h2>Part</h2>'
      '<h2 id="part-3">Middle</h2><h2>Part</h2><h2>Part</h2>',
      format: MarkdownFormat.html,
    );
    expect(doc.headings.map((h) => h.id), [
      'part-1',
      'part',
      'part-2',
      'part-3',
      'part-4',
      'part-5',
    ]);
  });

  test('bounded LRU cache includes format and scopes policy per parser', () {
    final parser = MarkdownParser(maxCacheEntries: 2, maxCacheCharacters: 16);
    final first = parser.parse('one');
    expect(identical(first, parser.parse('one')), true);
    parser.parse('two');
    parser.parse('three');
    expect(identical(first, parser.parse('one')), false);
    expect(
      identical(
        parser.parse('one'),
        parser.parse('one', format: MarkdownFormat.html),
      ),
      false,
    );
    expect(parser.cachedDocumentCount, 2);
    parser.parse('x' * 20);
    expect(parser.cachedDocumentCount, 2);
    parser.clearCache();
    expect(parser.cachedDocumentCount, 0);
  });

  test('input, node and depth limits fail explicitly rather than truncate', () {
    expect(
      () => MarkdownParser(
        policy: const MarkdownPolicy(maxSourceLength: 3),
      ).parse('1234'),
      throwsFormatException,
    );
    expect(
      () => MarkdownParser(
        policy: const MarkdownPolicy(maxNodes: 2),
      ).parse('<p>a</p><p>b</p>', format: MarkdownFormat.html),
      throwsFormatException,
    );
    expect(
      () => MarkdownParser(
        policy: const MarkdownPolicy(maxDepth: 2),
      ).parse('<div><div><p>a</p></div></div>', format: MarkdownFormat.html),
      throwsFormatException,
    );
  });

  test(
    'async parser uses the same semantics and cache as synchronous parser',
    () async {
      final parser = MarkdownParser();
      final doc = await parser.parseAsync('# Async\n\n- [x] done');
      expect(doc.headings.single.title, 'Async');
      expect(identical(doc, parser.parse('# Async\n\n- [x] done')), true);
    },
  );

  test('clearing the cache also invalidates in-flight cache writes', () async {
    final parser = MarkdownParser();
    final pending = parser.parseAsync('old document');
    parser.clearCache();
    final current = parser.parse('current document');
    expect((await pending).plainText.trim(), 'old document');
    expect(parser.cachedDocumentCount, 1);
    expect(identical(parser.parse('current document'), current), isTrue);
  });
}
