import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html;
import 'package:markdown/markdown.dart' as md;

import 'policy.dart';

part 'plain_text.dart';

/// Input syntax. HTML input goes directly through the HTML filter.
enum MarkdownFormat { markdown, html }

/// An immutable document node. Nodes returned by [MarkdownParser] have
/// already been filtered according to the parser's policy.
class MarkdownNode {
  MarkdownNode({
    required this.tag,
    this.text = '',
    Map<String, String> attributes = const {},
    List<MarkdownNode> children = const [],
  }) : attributes = Map.unmodifiable(attributes),
       children = List.unmodifiable(children);

  final String tag;
  final String text;
  final Map<String, String> attributes;
  final List<MarkdownNode> children;

  /// The ID passed to a media builder for a parsed media placeholder.
  String? get mediaId => tag == 'div'
      ? attributes['data-media-id'] ?? attributes['data-community-media-id']
      : null;

  bool get isText => tag == '#text';

  /// Text from this node and its descendants, including explicit line breaks.
  String get textContent => switch (tag) {
    '#text' => text,
    'br' => '\n',
    _ => children.map((n) => n.textContent).join(),
  };

  /// Serializes this node, escaping text and attribute values.
  String toHtml() {
    const escape = HtmlEscape(HtmlEscapeMode.element);
    if (isText) return escape.convert(text);
    final attrs = attributes.entries
        .map(
          (e) =>
              ' ${e.key}="${const HtmlEscape(HtmlEscapeMode.attribute).convert(e.value)}"',
        )
        .join();
    if (const {'br', 'hr', 'img', 'input'}.contains(tag)) return '<$tag$attrs>';
    return '<$tag$attrs>${children.map((n) => n.toHtml()).join()}</$tag>';
  }
}

/// A heading's anchor, visible title and level (1 through 6).
class MarkdownHeading {
  const MarkdownHeading(this.id, this.title, this.level);
  final String id;
  final String title;
  final int level;
}

/// A parsed document and the headings available for a table of contents.
class MarkdownDocument {
  MarkdownDocument(List<MarkdownNode> nodes, List<MarkdownHeading> headings)
    : nodes = List.unmodifiable(nodes),
      headings = List.unmodifiable(headings);
  final List<MarkdownNode> nodes;
  final List<MarkdownHeading> headings;

  /// HTML representation of the document tree.
  String get html => nodes.map((n) => n.toHtml()).join();

  /// Readable text with block and row breaks, tab-separated cells, image
  /// alternatives and the original whitespace inside code.
  String get plainText => _DocumentText.read(nodes);
}

/// Bounded LRU cache, scoped to a single policy (including origin). Applications
/// may use a private parser and clear it at logout for sensitive documents.
class MarkdownParser {
  MarkdownParser({
    this.policy = const MarkdownPolicy(),
    this.maxCacheEntries = 64,
    this.maxCacheCharacters = 2000000,
  });

  /// Default parser used by widgets that do not supply their own.
  static final shared = MarkdownParser();
  final MarkdownPolicy policy;
  final int maxCacheEntries;
  final int maxCacheCharacters;
  final _cache = <(MarkdownFormat, String), MarkdownDocument>{};
  final _pending = <(MarkdownFormat, String), Future<MarkdownDocument>>{};
  int _cachedCharacters = 0;
  int _cacheGeneration = 0;
  int get cachedDocumentCount => _cache.length;

  /// Drops cached documents and discards cache writes from pending parses.
  void clearCache() {
    _cacheGeneration++;
    _cache.clear();
    _pending.clear();
    _cachedCharacters = 0;
  }

  MarkdownDocument? _cached(String source, MarkdownFormat format) {
    final key = (format, source);
    final found = _cache.remove(key);
    if (found != null) _cache[key] = found;
    return found;
  }

  MarkdownDocument _remember(
    String source,
    MarkdownFormat format,
    MarkdownDocument doc,
  ) {
    if (maxCacheEntries <= 0 || source.length > maxCacheCharacters) return doc;
    final key = (format, source);
    if (_cache.remove(key) != null) _cachedCharacters -= source.length;
    while (_cache.isNotEmpty &&
        (_cache.length >= maxCacheEntries ||
            _cachedCharacters + source.length > maxCacheCharacters)) {
      final oldest = _cache.keys.first;
      _cache.remove(oldest);
      _cachedCharacters -= oldest.$2.length;
    }
    _cache[key] = doc;
    _cachedCharacters += source.length;
    return doc;
  }

  /// Parses [source] with this parser's policy or returns a cached result.
  /// A [FormatException] reports a source, node or nesting limit violation.
  MarkdownDocument parse(
    String source, {
    MarkdownFormat format = MarkdownFormat.markdown,
  }) =>
      _cached(source, format) ??
      _remember(source, format, _parse((source, format, policy)));

  /// Parsing is off the UI isolate on native platforms. Flutter web's compute
  /// runs on the current event loop. Source/node/depth limits still apply.
  Future<MarkdownDocument> parseAsync(
    String source, {
    MarkdownFormat format = MarkdownFormat.markdown,
  }) {
    final cached = _cached(source, format);
    if (cached != null) return Future.value(cached);
    final key = (format, source);
    return _pending.putIfAbsent(key, () async {
      final generation = _cacheGeneration;
      try {
        final result = await compute(_parse, (source, format, policy));
        if (generation != _cacheGeneration) return result;
        return _remember(source, format, result);
      } finally {
        if (generation == _cacheGeneration) _pending.remove(key);
      }
    });
  }
}

MarkdownDocument _parse((String, MarkdownFormat, MarkdownPolicy) input) {
  final (source, format, policy) = input;
  if (source.length > policy.maxSourceLength) {
    throw const FormatException('Markdown source limit exceeded');
  }
  final markup = format == MarkdownFormat.html
      ? source
      : md.markdownToHtml(
          source.replaceAll('\u0000', ''),
          extensionSet: md.ExtensionSet.gitHubFlavored,
          inlineSyntaxes: _gfmFixes,
        );
  return _DocumentBuilder(policy).build(html.parseFragment(markup));
}

final _gfmFixes = <md.InlineSyntax>[
  md.TextSyntax(r'~{3,}', startCharacter: 0x7e),
  _ProtocolEmailSyntax(),
];

// GFM treats a protocol-prefixed address as one link, including an optional
// XMPP resource. MarkdownPolicy still decides whether its URI is actionable.
class _ProtocolEmailSyntax extends md.InlineSyntax {
  static const _address =
      r'[-_.+a-z0-9]+@(?:[-_a-z0-9]+\.)+[-_a-z0-9]*[a-z0-9](?![-_a-z0-9])';
  _ProtocolEmailSyntax()
    : super(
        '(?:mailto:$_address|xmpp:$_address(?:/[a-z0-9@.]+)?)',
        caseSensitive: false,
      );

  @override
  bool onMatch(md.InlineParser parser, Match match) {
    final uri = match[0]!;
    parser.addNode(md.Element.text('a', uri)..attributes['href'] = uri);
    return true;
  }
}

class _DocumentBuilder {
  _DocumentBuilder(this.policy);
  final MarkdownPolicy policy;
  int count = 0;
  final headings = <MarkdownHeading>[];
  final ids = <String>{};
  final _nextSuffix = <String, int>{};
  static final _validMediaId = RegExp(r'^[A-Za-z0-9_-]{8,80}$');
  static final _languageTag = RegExp(r'^[a-zA-Z]{2,8}(?:-[a-zA-Z0-9]{1,8})*$');
  static const allowed = {
    'p',
    'br',
    'hr',
    'blockquote',
    'pre',
    'code',
    'strong',
    'b',
    'em',
    'i',
    'del',
    's',
    'u',
    'ul',
    'ol',
    'li',
    'h1',
    'h2',
    'h3',
    'h4',
    'h5',
    'h6',
    'table',
    'caption',
    'thead',
    'tbody',
    'tfoot',
    'tr',
    'th',
    'td',
    'a',
    'img',
    'input',
    'div',
    'span',
    'section',
    'details',
    'summary',
    'kbd',
    'samp',
    'sub',
    'sup',
    'dl',
    'dt',
    'dd',
    'mark',
    'abbr',
  };
  static const forbidden = {
    'script',
    'style',
    'iframe',
    'object',
    'embed',
    'form',
    'button',
    'select',
    'textarea',
    'link',
    'meta',
    'base',
    'svg',
    'math',
    'template',
    'noscript',
    'audio',
    'video',
    'source',
    'title',
    'plaintext',
    'xmp',
  };

  MarkdownDocument build(dom.DocumentFragment fragment) =>
      MarkdownDocument(convert(fragment.nodes, 0), headings);

  List<MarkdownNode> convert(List<dom.Node> nodes, int depth) {
    if (depth > policy.maxDepth) {
      throw const FormatException('Markdown nesting limit exceeded');
    }
    final result = <MarkdownNode>[];
    for (final node in nodes) {
      if (++count > policy.maxNodes) {
        throw const FormatException('Markdown node limit exceeded');
      }
      if (node is dom.Text) {
        result.add(MarkdownNode(tag: '#text', text: node.data));
        continue;
      }
      if (node is! dom.Element) continue;
      final tag = node.localName!;
      if (forbidden.contains(tag)) continue;
      if (!allowed.contains(tag)) {
        result.addAll(convert(node.nodes, depth + 1));
        continue;
      }
      if (tag == 'input' && node.attributes['type'] != 'checkbox') continue;
      final attrs = <String, String>{};
      final language = node.attributes['lang'];
      if (language != null &&
          language.length <= 80 &&
          _languageTag.hasMatch(language)) {
        attrs['lang'] = language;
      }
      final direction = node.attributes['dir'];
      if (direction == 'rtl' || direction == 'ltr' || direction == 'auto') {
        attrs['dir'] = direction!;
      }
      for (final attr in ['title', 'alt']) {
        if (node.attributes[attr] != null) attrs[attr] = node.attributes[attr]!;
      }
      final id = node.attributes['id'];
      if (id != null &&
          id.length <= 160 &&
          !RegExp(r'[\s\x00-\x1f]').hasMatch(id)) {
        attrs['id'] = uniqueId(id);
      }
      if (tag == 'a' || tag == 'img') {
        final key = tag == 'a' ? 'href' : 'src';
        final url = policy.resolveUrl(
          node.attributes[key] ?? '',
          image: tag == 'img',
        );
        if (url != null) attrs[key] = url.toString();
      }
      if (tag == 'img') {
        for (final dimension in ['width', 'height']) {
          final size = int.tryParse(node.attributes[dimension] ?? '');
          if (size != null && size > 0 && size <= 65535) {
            attrs[dimension] = '$size';
          }
        }
      }
      if (tag == 'code' || tag == 'pre') {
        final language = RegExp(
          r'(?:^|\s)language-([a-zA-Z0-9_+.#-]{1,40})(?:\s|$)',
        ).firstMatch(node.attributes['class'] ?? '')?.group(1);
        if (language != null) attrs['class'] = 'language-$language';
      }
      if (tag == 'th' || tag == 'td') {
        // Dart markdown uses style="text-align: ..."; Goldmark uses align.
        final align =
            node.attributes['align'] ??
            RegExp(
              r'^\s*text-align:\s*(left|center|right)\s*;?\s*$',
            ).firstMatch(node.attributes['style'] ?? '')?.group(1);
        if (const {'left', 'center', 'right'}.contains(align)) {
          attrs['align'] = align!;
        }
      }
      if (tag == 'ol') {
        final start = int.tryParse(node.attributes['start'] ?? '');
        if (start != null && start.abs() <= 999999999) {
          attrs['start'] = '$start';
        }
      }
      if (tag == 'input') {
        attrs.addAll({'type': 'checkbox', 'disabled': ''});
        if (node.attributes.containsKey('checked')) attrs['checked'] = '';
      }
      if (tag == 'details' && node.attributes.containsKey('open')) {
        attrs['open'] = '';
      }
      if (tag == 'div') {
        final legacy =
            !node.attributes.containsKey('data-media-id') &&
            node.classes.contains('community-media-slot');
        final key = legacy ? 'data-community-media-id' : 'data-media-id';
        final id = node.attributes[key];
        if (id != null && _validMediaId.hasMatch(id)) {
          if (legacy) attrs['class'] = 'community-media-slot';
          attrs[key] = id;
        }
      }
      final children = convert(node.nodes, depth + 1);
      if (RegExp(r'^h[1-6]$').hasMatch(tag)) {
        final title = children.map((n) => n.textContent).join();
        attrs['id'] ??= uniqueId(
          title
              .toLowerCase()
              .trim()
              .replaceAll(RegExp(r'[^\p{L}\p{N}_\-\s]', unicode: true), '')
              .replaceAll(RegExp(r'\s+'), '-'),
        );
        headings.add(MarkdownHeading(attrs['id']!, title, int.parse(tag[1])));
      }
      result.add(MarkdownNode(tag: tag, attributes: attrs, children: children));
    }
    return result;
  }

  String uniqueId(String value) {
    final base = value.isEmpty ? 'section' : value;
    if (ids.add(base)) return base;
    var suffix = _nextSuffix[base] ?? 1;
    String id;
    do {
      id = '$base-${suffix++}';
    } while (!ids.add(id));
    _nextSuffix[base] = suffix;
    return id;
  }
}
