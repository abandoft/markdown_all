import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
// The Material library is bundled with Flutter on the supported 3.35 SDK.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'document.dart';
import 'highlighter.dart';

/// Handles a link accepted by the parser's URL policy.
typedef MarkdownLinkCallback = FutureOr<void> Function(Uri uri);

/// Builds an inline image from a filtered URL and its text alternatives.
typedef MarkdownImageBuilder =
    Widget Function(BuildContext context, MarkdownImage image);

/// Looks up a media ID in the app's records. Return null for unavailable media.
typedef MarkdownMediaBuilder =
    Widget? Function(BuildContext context, String mediaId);

/// Overrides rendering for a block. Return null to use the default widget.
typedef MarkdownElementBuilder =
    Widget? Function(BuildContext context, MarkdownNode node);

/// Source URI, alternative text and title for an image in the document.
class MarkdownImage {
  const MarkdownImage({required this.uri, this.alt = '', this.title = ''});
  final Uri uri;
  final String alt;
  final String title;
}

/// Labels are injectable. Built-ins follow Flutter's locale, never content
/// language, so an English source on a Chinese screen keeps Chinese controls.
class MarkdownLabels {
  const MarkdownLabels({
    this.copy = 'Copy code',
    this.copied = 'Copied',
    this.copyFailed = 'Could not copy',
    this.imageUnavailable = 'Image unavailable',
    this.mediaUnavailable = 'Media unavailable',
    this.contentUnavailable = 'Could not display content',
    this.close = 'Close',
    this.openImage = 'Open image',
  });
  const MarkdownLabels.zh()
    : copy = '复制代码',
      copied = '已复制',
      copyFailed = '复制失败',
      imageUnavailable = '图片无法加载',
      mediaUnavailable = '媒体暂不可用',
      contentUnavailable = '内容无法显示',
      close = '关闭',
      openImage = '查看图片';
  final String copy, copied, copyFailed, imageUnavailable, mediaUnavailable;
  final String contentUnavailable, close, openImage;
}

/// Overrides for the document typography, spacing, code blocks and images.
class MarkdownStyle {
  const MarkdownStyle({
    this.textStyle,
    this.codeStyle,
    this.linkColor,
    this.codeBackground,
    this.blockSpacing = 12,
    this.borderRadius = 12,
    this.maxImageHeight = 420,
  });
  final TextStyle? textStyle, codeStyle;
  final Color? linkColor, codeBackground;
  final double blockSpacing, borderRadius, maxImageHeight;
}

/// Embed inside an existing scroll view, or set [scrollable] for a standalone
/// document. Business navigation, media authorization and playback are injected;
/// the package never launches URLs, attaches credentials or embeds a WebView.
class MarkdownAll extends StatefulWidget {
  const MarkdownAll({
    super.key,
    required this.data,
    this.format = MarkdownFormat.markdown,
    this.parser,
    this.style = const MarkdownStyle(),
    this.labels,
    this.selectable = true,
    this.scrollable = false,
    this.scrollController,
    this.padding = EdgeInsets.zero,
    this.onTapLink,
    this.onTapImage,
    this.imageBuilder,
    this.mediaBuilder,
    this.elementBuilder,
    this.highlighter = MarkdownHighlighter.highlight,
    this.onDocument,
    this.onError,
    this.errorBuilder,
    this.asyncThreshold = 32000,
  });

  final String data;
  final MarkdownFormat format;
  final MarkdownParser? parser;
  final MarkdownStyle style;
  final MarkdownLabels? labels;
  final bool selectable, scrollable;
  final ScrollController? scrollController;
  final EdgeInsetsGeometry padding;
  final MarkdownLinkCallback? onTapLink;
  final ValueChanged<MarkdownImage>? onTapImage;
  final MarkdownImageBuilder? imageBuilder;

  /// The caller must resolve IDs only from the document's authorized media set.
  /// Unrecognized IDs must return null. An ID in markup is NOT authorization.
  final MarkdownMediaBuilder? mediaBuilder;

  /// Receives filtered block nodes. Return null to use the built-in renderer.
  final MarkdownElementBuilder? elementBuilder;
  final MarkdownCodeHighlighter highlighter;
  final ValueChanged<MarkdownDocument>? onDocument;
  final void Function(Object error, StackTrace stack)? onError;
  final Widget Function(BuildContext context, Object error)? errorBuilder;

  /// Minimum source length in UTF-16 code units for asynchronous parsing.
  final int asyncThreshold;

  @override
  State<MarkdownAll> createState() => _MarkdownAllState();
}

class _MarkdownAllState extends State<MarkdownAll> {
  MarkdownDocument? _document;
  Object? _error;
  int _generation = 0;
  final _anchors = <String, GlobalKey>{};
  MarkdownParser get parser => widget.parser ?? MarkdownParser.shared;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(MarkdownAll oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.data != widget.data ||
        oldWidget.format != widget.format ||
        oldWidget.parser != widget.parser) {
      _load();
    }
  }

  void _load() {
    final generation = ++_generation;
    _document = null;
    _error = null;
    _anchors.clear();
    if (widget.data.length >= widget.asyncThreshold) {
      parser
          .parseAsync(widget.data, format: widget.format)
          .then(
            (doc) {
              if (!mounted || generation != _generation) return;
              setState(() => _document = doc);
              widget.onDocument?.call(doc);
            },
            onError: (Object error, StackTrace stack) {
              if (!mounted || generation != _generation) return;
              setState(() => _error = error);
              widget.onError?.call(error, stack);
            },
          );
    } else {
      try {
        _document = parser.parse(widget.data, format: widget.format);
        final doc = _document!;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && generation == _generation) {
            widget.onDocument?.call(doc);
          }
        });
      } catch (error, stack) {
        _error = error;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && generation == _generation) {
            widget.onError?.call(error, stack);
          }
        });
      }
    }
  }

  Future<void> _link(Uri uri) async {
    final checked = parser.policy.resolveUrl(uri.toString());
    if (checked == null) return;
    if (!checked.hasScheme && checked.hasFragment) {
      String id;
      try {
        id = Uri.decodeComponent(checked.fragment);
      } on FormatException {
        return;
      }
      final anchor = _anchors[id]?.currentContext;
      if (anchor != null) {
        await Scrollable.ensureVisible(
          anchor,
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 250),
          alignment: .08,
        );
        return;
      }
    }
    try {
      await widget.onTapLink?.call(checked);
    } catch (error, stack) {
      widget.onError?.call(error, stack);
    }
  }

  @override
  Widget build(BuildContext context) {
    final labels =
        widget.labels ??
        (Localizations.localeOf(context).languageCode == 'zh'
            ? const MarkdownLabels.zh()
            : const MarkdownLabels());
    if (_error != null) {
      return widget.errorBuilder?.call(context, _error!) ??
          Text(labels.contentUnavailable);
    }
    if (_document == null) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(16),
          child: CircularProgressIndicator(),
        ),
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.hasBoundedWidth
            ? constraints.maxWidth
            : MediaQuery.sizeOf(context).width;
        final renderer = _Renderer(
          context,
          widget,
          labels,
          _link,
          _anchors,
          (width -
                  widget.padding.resolve(Directionality.of(context)).horizontal)
              .clamp(0, double.infinity),
        );
        Widget body = Padding(
          padding: widget.padding,
          child: renderer.flow(_document!.nodes),
        );
        if (widget.scrollable) {
          body = SingleChildScrollView(
            controller: widget.scrollController,
            child: body,
          );
        }
        if (widget.selectable) body = SelectionArea(child: body);
        return SizedBox(width: width, child: body);
      },
    );
  }
}

class _Renderer {
  _Renderer(
    this.context,
    this.options,
    this.labels,
    this.link,
    this.anchors,
    this.width,
  );
  final BuildContext context;
  final MarkdownAll options;
  final MarkdownLabels labels;
  final MarkdownLinkCallback link;
  final Map<String, GlobalKey> anchors;
  final double width;
  _Renderer withWidth(double value) =>
      _Renderer(context, options, labels, link, anchors, value);
  ThemeData get theme => Theme.of(context);
  TextStyle get textStyle => (theme.textTheme.bodyMedium ?? const TextStyle())
      .merge(options.style.textStyle)
      .copyWith(height: options.style.textStyle?.height ?? 1.6);
  static const blocks = {
    'p',
    'hr',
    'blockquote',
    'pre',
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
    'div',
    'section',
    'details',
    'dl',
    'dt',
    'dd',
  };

  static final _htmlWhitespace = RegExp(r'^[\t\n\f\r ]*$');

  bool _hasInlineContent(MarkdownNode node) {
    if (node.isText) return !_htmlWhitespace.hasMatch(node.text);
    return node.attributes.containsKey('id') ||
        const {'br', 'img', 'input'}.contains(node.tag) ||
        node.children.any(_hasInlineContent);
  }

  Widget? flow(
    List<MarkdownNode> nodes, {
    TextStyle? style,
    bool compact = false,
    MarkdownNode? listMarker,
  }) {
    final children = <Widget>[];
    var inline = <MarkdownNode>[];
    void flush() {
      if (inline.any(_hasInlineContent)) {
        children.add(paragraph(inline, style: style));
      }
      inline = [];
    }

    for (final node in nodes) {
      if (node == listMarker) continue;
      if (blocks.contains(node.tag)) {
        flush();
        final child = block(node, style: style, listMarker: listMarker);
        if (child != null) children.add(child);
      } else {
        inline.add(node);
      }
    }
    flush();
    if (children.isEmpty) return null;
    if (children.length == 1) return children.single;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      spacing: compact
          ? math.min(4, options.style.blockSpacing)
          : options.style.blockSpacing,
      children: children,
    );
  }

  Widget paragraph(List<MarkdownNode> nodes, {TextStyle? style}) =>
      _Paragraph(nodes: nodes, renderer: this, style: style ?? textStyle);

  GlobalKey? anchorKey(MarkdownNode node) {
    final id = node.attributes['id'];
    return id == null ? null : anchors.putIfAbsent(id, GlobalKey.new);
  }

  Widget? block(
    MarkdownNode node, {
    TextStyle? style,
    MarkdownNode? listMarker,
  }) {
    final child =
        options.elementBuilder?.call(context, node) ??
        (node.tag == 'p'
            ? flow(node.children, style: style, listMarker: listMarker)
            : defaultBlock(node, style: style));
    final key = anchorKey(node);
    return key == null
        ? child
        : KeyedSubtree(key: key, child: child ?? const SizedBox.shrink());
  }

  Widget? defaultBlock(MarkdownNode node, {TextStyle? style}) {
    final effective = style ?? textStyle;
    if (RegExp(r'^h[1-6]$').hasMatch(node.tag)) {
      final level = int.parse(node.tag[1]);
      return Semantics(
        header: true,
        child: paragraph(
          node.children,
          style: effective.copyWith(
            fontWeight: FontWeight.w700,
            fontSize:
                (effective.fontSize ?? 14) *
                [2, 1.7, 1.45, 1.25, 1.1, 1][level - 1],
            height: 1.3,
          ),
        ),
      );
    }
    switch (node.tag) {
      case 'pre':
        final code = node.children.where((n) => n.tag == 'code').firstOrNull;
        final language =
            (code?.attributes['class'] ?? node.attributes['class'] ?? '')
                .replaceFirst('language-', '');
        return _CodeBlock(
          code: node.textContent,
          language: language,
          style: options.style,
          labels: labels,
          highlighter: options.highlighter,
          onError: options.onError,
        );
      case 'hr':
        return const Divider(height: 1);
      case 'blockquote':
        final content = flow(
          node.children,
          style: effective.copyWith(color: theme.colorScheme.onSurfaceVariant),
        );
        if (content == null) return null;
        return Container(
          padding: const EdgeInsetsDirectional.only(
            start: 14,
            top: 4,
            bottom: 4,
          ),
          decoration: BoxDecoration(
            border: BorderDirectional(
              start: BorderSide(
                color: theme.colorScheme.outlineVariant,
                width: 3,
              ),
            ),
          ),
          child: content,
        );
      case 'ul':
      case 'ol':
        return list(node, effective);
      case 'table':
        return table(node, effective);
      case 'details':
        final summary = node.children
            .where((n) => n.tag == 'summary')
            .firstOrNull;
        return ExpansionTile(
          key: ValueKey(node),
          initiallyExpanded: node.attributes.containsKey('open'),
          tilePadding: EdgeInsets.zero,
          expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
          title: paragraph(
            summary?.children ?? [MarkdownNode(tag: '#text', text: '…')],
            style: effective,
          ),
          children: [
            ?flow(
              node.children.where((n) => n != summary).toList(),
              style: effective,
            ),
          ],
        );
      case 'dt':
        return paragraph(
          node.children,
          style: effective.copyWith(fontWeight: FontWeight.bold),
        );
      case 'dd':
        return Padding(
          padding: const EdgeInsetsDirectional.only(start: 20),
          child: flow(node.children, style: effective),
        );
      case 'div':
        final mediaId = node.mediaId;
        if (mediaId != null) {
          return options.mediaBuilder?.call(context, mediaId) ??
              _Unavailable(
                label: labels.mediaUnavailable,
                icon: Icons.perm_media_outlined,
              );
        }
        return flow(node.children, style: effective);
      default:
        return flow(node.children, style: effective);
    }
  }

  MarkdownNode? _taskMarker(MarkdownNode item) {
    final first = item.children.where(_hasInlineContent).firstOrNull;
    if (first?.tag == 'p') return _taskMarker(first!);
    return first?.tag == 'input' ? first : null;
  }

  Widget checkbox(MarkdownNode node, double size) => Semantics(
    key: anchorKey(node),
    checked: node.attributes.containsKey('checked'),
    enabled: false,
    child: Icon(
      node.attributes.containsKey('checked')
          ? Icons.check_box_outlined
          : Icons.check_box_outline_blank,
      size: size,
      color: theme.colorScheme.onSurfaceVariant,
    ),
  );

  Widget? list(MarkdownNode node, TextStyle style) {
    final items = node.children.where((n) => n.tag == 'li').toList();
    if (items.isEmpty) return null;
    final ordered = node.tag == 'ol';
    final start = int.tryParse(node.attributes['start'] ?? '') ?? 1;
    final scaler = MediaQuery.textScalerOf(context);
    final fontSize = scaler.scale(style.fontSize ?? 14);
    double markerWidth = fontSize * 1.2;
    if (ordered) {
      final last = start + items.length - 1;
      final longest = '$start'.length > '$last'.length ? start : last;
      final painter = TextPainter(
        text: TextSpan(text: '$longest.', style: style),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
      )..layout();
      markerWidth = painter.width.ceilToDouble();
      painter.dispose();
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final gutter = math.min(markerWidth + 6, constraints.maxWidth * .45);
        Widget itemRow(int index) {
          final item = items[index];
          final task = ordered ? null : _taskMarker(item);
          final marker = task == null
              ? Text(
                  ordered ? '${start + index}.' : '•',
                  style: style,
                  textDirection: TextDirection.ltr,
                  maxLines: 1,
                  softWrap: false,
                )
              : SizedBox(
                  height: fontSize * (style.height ?? 1),
                  child: Center(child: checkbox(task, markerWidth)),
                );
          return Row(
            key: anchorKey(item),
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: gutter,
                child: Padding(
                  padding: const EdgeInsetsDirectional.only(end: 6),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.topEnd,
                    child: marker,
                  ),
                ),
              ),
              Expanded(
                child:
                    flow(
                      item.children,
                      style: style,
                      compact: true,
                      listMarker: task,
                    ) ??
                    const SizedBox.shrink(),
              ),
            ],
          );
        }

        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: math.min(4, options.style.blockSpacing),
          children: [for (var i = 0; i < items.length; i++) itemRow(i)],
        );
      },
    );
  }

  Widget? table(MarkdownNode node, TextStyle style) {
    final rows = <MarkdownNode>[];
    void visit(MarkdownNode n) {
      if (n.tag == 'tr') {
        rows.add(n);
      } else {
        for (final child in n.children) {
          visit(child);
        }
      }
    }

    visit(node);
    if (rows.isEmpty) return null;
    final cells = rows
        .map(
          (r) =>
              r.children.where((n) => n.tag == 'td' || n.tag == 'th').toList(),
        )
        .toList();
    final columns = cells.fold<int>(
      0,
      (max, r) => r.length > max ? r.length : max,
    );
    if (columns == 0) return null;
    // Prevent a malformed wide/sparse HTML table multiplying into millions of
    // Flutter cells. Keep all content readable in a linear fallback.
    if (columns > 128 || columns * cells.length > 10000) {
      return flow([
        for (final row in cells)
          for (final cell in row)
            MarkdownNode(
              tag: 'p',
              attributes: cell.attributes,
              children: cell.children,
            ),
      ], style: style);
    }
    final grid = Table(
      border: TableBorder.all(color: theme.colorScheme.outlineVariant),
      defaultVerticalAlignment: TableCellVerticalAlignment.top,
      children: [
        for (var r = 0; r < cells.length; r++)
          TableRow(
            decoration: BoxDecoration(
              color: r.isEven ? theme.colorScheme.surfaceContainerLow : null,
            ),
            children: [
              for (var c = 0; c < columns; c++)
                c < cells[r].length
                    ? tableCell(cells[r][c], style)
                    : const SizedBox.shrink(),
            ],
          ),
      ],
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final available = constraints.hasBoundedWidth
            ? constraints.maxWidth
            : width;
        final em = MediaQuery.textScalerOf(context).scale(style.fontSize ?? 14);
        final minWidth = columns * (5 * em + 16);
        if (minWidth <= available) {
          return SizedBox(width: available, child: grid);
        }
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          primary: false,
          child: SizedBox(width: minWidth, child: grid),
        );
      },
    );
  }

  Widget tableCell(MarkdownNode cell, TextStyle style) => Padding(
    key: anchorKey(cell),
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
    child: DefaultTextStyle.merge(
      textAlign: switch (cell.attributes['align']) {
        'left' => TextAlign.left,
        'right' => TextAlign.right,
        'center' => TextAlign.center,
        _ => TextAlign.start,
      },
      child:
          flow(
            cell.children,
            style: cell.tag == 'th'
                ? style.copyWith(fontWeight: FontWeight.w600)
                : style,
            compact: true,
          ) ??
          const SizedBox.shrink(),
    ),
  );

  Widget image(MarkdownNode node, {VoidCallback? onTap}) {
    final alt = node.attributes['alt'] ?? '';
    final uri = (options.parser ?? MarkdownParser.shared).policy.resolveUrl(
      node.attributes['src'] ?? '',
      image: true,
    );
    if (uri == null) {
      return _Unavailable(
        label: alt.isEmpty ? labels.imageUnavailable : alt,
        icon: Icons.broken_image_outlined,
      );
    }
    final image = MarkdownImage(
      uri: uri,
      alt: alt,
      title: node.attributes['title'] ?? '',
    );
    final child =
        options.imageBuilder?.call(context, image) ?? _networkImage(image);
    return Semantics(
      button: true,
      label: image.alt.isEmpty ? labels.openImage : image.alt,
      child: InkWell(
        onTap: () {
          if (onTap != null) {
            onTap();
            return;
          }
          if (options.onTapImage != null) {
            options.onTapImage!(image);
            return;
          }
          showDialog<void>(
            context: context,
            builder: (dialogContext) => Dialog(
              child: Stack(
                children: [
                  Positioned.fill(
                    child: InteractiveViewer(
                      minScale: .5,
                      maxScale: 5,
                      child: Center(
                        child:
                            options.imageBuilder?.call(dialogContext, image) ??
                            _networkImage(image),
                      ),
                    ),
                  ),
                  Positioned.directional(
                    textDirection: Directionality.of(dialogContext),
                    end: 8,
                    top: 8,
                    child: IconButton(
                      tooltip: labels.close,
                      onPressed: () => Navigator.pop(dialogContext),
                      icon: const Icon(Icons.close),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
        child: ClipRRect(
          borderRadius: BorderRadius.circular(options.style.borderRadius),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: width,
              maxHeight: options.style.maxImageHeight,
            ),
            child: child,
          ),
        ),
      ),
    );
  }

  Widget _networkImage(MarkdownImage image) => Image.network(
    image.uri.toString(),
    fit: BoxFit.contain,
    semanticLabel: image.alt,
    cacheWidth: 1600,
    errorBuilder: (_, _, _) => _Unavailable(
      label: labels.imageUnavailable,
      icon: Icons.broken_image_outlined,
    ),
    loadingBuilder: (_, child, progress) => progress == null
        ? child
        : const SizedBox(
            width: 160,
            height: 90,
            child: Center(child: CircularProgressIndicator()),
          ),
  );
}

class _Paragraph extends StatefulWidget {
  const _Paragraph({
    required this.nodes,
    required this.renderer,
    required this.style,
  });
  final List<MarkdownNode> nodes;
  final _Renderer renderer;
  final TextStyle style;
  @override
  State<_Paragraph> createState() => _ParagraphState();
}

class _ParagraphState extends State<_Paragraph> {
  static final _whitespace = RegExp(r'[\t\n\f\r ]+');
  final _recognizers = <TapGestureRecognizer>[];

  void _clear() {
    for (final r in _recognizers) {
      r.dispose();
    }
    _recognizers.clear();
  }

  @override
  void dispose() {
    _clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      _clear();
      final r = widget.renderer.withWidth(
        constraints.hasBoundedWidth
            ? constraints.maxWidth
            : widget.renderer.width,
      );
      return Text.rich(
        TextSpan(children: _spans(r, widget.nodes, widget.style)),
        style: widget.style,
      );
    },
  );

  List<InlineSpan> _spans(
    _Renderer r,
    List<MarkdownNode> nodes,
    TextStyle base, [
    TapGestureRecognizer? inheritedLink,
  ]) {
    final result = <InlineSpan>[];
    TextSpan? pendingSpace;
    var atLineStart = true;

    void write(InlineSpan span) {
      if (pendingSpace != null) result.add(pendingSpace!);
      pendingSpace = null;
      result.add(span);
      atLineStart = false;
    }

    void visit(MarkdownNode n, TextStyle style, TapGestureRecognizer? tap) {
      TextSpan text(String value) => TextSpan(
        text: value,
        style: style,
        recognizer: tap,
        mouseCursor: tap == null ? null : SystemMouseCursors.click,
      );
      if (n.isText) {
        // Defer a collapsible space until the next visible inline. This also
        // collapses whitespace across markup while retaining its link/style.
        final value = n.text.replaceAll(_whitespace, ' ');
        final leading = value.startsWith(' ');
        final trailing = value.endsWith(' ');
        if (leading && !atLineStart) pendingSpace ??= text(' ');
        final start = leading ? 1 : 0;
        final end = value.length - (trailing ? 1 : 0);
        if (start < end) write(text(value.substring(start, end)));
        if (trailing && !atLineStart) pendingSpace ??= text(' ');
        return;
      }
      final anchor = n.tag == 'input' ? null : r.anchorKey(n);
      if (anchor != null) {
        result.add(WidgetSpan(child: SizedBox.shrink(key: anchor)));
      }
      switch (n.tag) {
        case 'br':
          pendingSpace = null;
          atLineStart = true;
          result.add(const TextSpan(text: '\n'));
          return;
        case 'img':
          write(
            WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: r.image(n, onTap: tap?.onTap),
            ),
          );
          return;
        case 'input':
          write(
            WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: r.checkbox(n, (style.fontSize ?? 14) * 1.2),
            ),
          );
          return;
        case 'b':
        case 'strong':
          style = style.copyWith(fontWeight: FontWeight.w700);
        case 'i':
        case 'em':
          style = style.copyWith(fontStyle: FontStyle.italic);
        case 's':
        case 'del':
        case 'u':
          style = style.copyWith(
            decoration: TextDecoration.combine([
              if (style.decoration != null) style.decoration!,
              n.tag == 'u'
                  ? TextDecoration.underline
                  : TextDecoration.lineThrough,
            ]),
          );
        case 'mark':
          style = style.copyWith(
            backgroundColor: r.theme.colorScheme.secondaryContainer,
          );
        case 'code':
        case 'kbd':
        case 'samp':
          style = style.copyWith(
            fontFamily: 'monospace',
            backgroundColor: r.theme.colorScheme.surfaceContainerHighest,
          );
          final value = n.textContent;
          if (value.isNotEmpty) write(text(value));
          return;
        case 'sub':
        case 'sup':
          final scriptStyle = style.copyWith(
            fontSize: (style.fontSize ?? 14) * .75,
          );
          write(
            WidgetSpan(
              alignment: n.tag == 'sup'
                  ? PlaceholderAlignment.top
                  : PlaceholderAlignment.bottom,
              child: Text.rich(
                TextSpan(children: _spans(r, n.children, scriptStyle, tap)),
                style: scriptStyle,
              ),
            ),
          );
          return;
        case 'a':
          final uri = (r.options.parser ?? MarkdownParser.shared).policy
              .resolveUrl(n.attributes['href'] ?? '');
          if (uri != null) {
            tap = TapGestureRecognizer()..onTap = () => r.link(uri);
            _recognizers.add(tap);
            style = style.copyWith(
              color: r.options.style.linkColor ?? r.theme.colorScheme.primary,
              decoration: TextDecoration.combine([
                if (style.decoration != null) style.decoration!,
                TextDecoration.underline,
              ]),
            );
          }
      }
      for (final child in n.children) {
        visit(child, style, tap);
      }
    }

    for (final node in nodes) {
      visit(node, base, inheritedLink);
    }
    return result;
  }
}

class _CodeBlock extends StatefulWidget {
  const _CodeBlock({
    required this.code,
    required this.language,
    required this.style,
    required this.labels,
    required this.highlighter,
    this.onError,
  });
  final String code, language;
  final MarkdownStyle style;
  final MarkdownLabels labels;
  final MarkdownCodeHighlighter highlighter;
  final void Function(Object, StackTrace)? onError;
  @override
  State<_CodeBlock> createState() => _CodeBlockState();
}

class _CodeBlockState extends State<_CodeBlock> {
  final _scrollController = ScrollController(keepScrollOffset: false);
  bool _copied = false;
  Timer? _timer;
  Object? _highlightKey;
  TextSpan? _highlight;
  int? _visibleLines;
  // With wrapping disabled only mandatory line breaks create display lines.
  static final _lineBreak = RegExp(r'\r\n|[\n\r\x0b\f\u0085\u2028\u2029]');
  @override
  void dispose() {
    _timer?.cancel();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(_CodeBlock oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.code != widget.code) {
      _copied = false;
      _timer?.cancel();
    }
  }

  Future<void> _copy() async {
    final code = widget.code;
    try {
      await Clipboard.setData(ClipboardData(text: code));
      if (!mounted || widget.code != code) return;
      setState(() => _copied = true);
      _timer?.cancel();
      _timer = Timer(const Duration(seconds: 2), () {
        if (mounted) setState(() => _copied = false);
      });
    } catch (error, stack) {
      if (!mounted || widget.code != code) return;
      widget.onError?.call(error, stack);
      if (mounted) {
        ScaffoldMessenger.maybeOf(
          context,
        )?.showSnackBar(SnackBar(content: Text(widget.labels.copyFailed)));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = (theme.textTheme.bodyMedium ?? const TextStyle())
        .copyWith(fontFamily: 'monospace', height: 1.5)
        .merge(widget.style.codeStyle);
    final key = (
      widget.code,
      widget.language,
      style,
      theme.brightness,
      widget.highlighter,
    );
    if (key != _highlightKey) {
      _highlightKey = key;
      // A final newline terminates the last source line. Keep it in the span
      // and clipboard while omitting only the extra line Flutter lays out.
      _visibleLines = widget.code.endsWith('\n')
          ? _lineBreak.allMatches(widget.code).length
          : null;
      _highlight = widget.highlighter(
        widget.code,
        widget.language,
        style,
        theme.brightness,
      );
    }
    final copy = SizedBox.square(
      dimension: kMinInteractiveDimension,
      child: IconButton(
        tooltip: _copied ? widget.labels.copied : widget.labels.copy,
        onPressed: _copy,
        icon: Icon(_copied ? Icons.check : Icons.copy_outlined, size: 18),
      ),
    );
    final content = Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(12, 8, 4, 4),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.language.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: Text(
                widget.language,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          Directionality(
            textDirection: TextDirection.ltr,
            child: RawScrollbar(
              controller: _scrollController,
              thumbVisibility: true,
              thickness: 2.5,
              radius: const Radius.circular(2),
              thumbColor: theme.colorScheme.onSurfaceVariant.withValues(
                alpha: .48,
              ),
              padding: EdgeInsets.zero,
              child: ScrollConfiguration(
                behavior: ScrollConfiguration.of(
                  context,
                ).copyWith(scrollbars: false),
                child: SingleChildScrollView(
                  key: ValueKey(widget.code),
                  controller: _scrollController,
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.only(right: 4, bottom: 4),
                  child: Text.rich(
                    _highlight!,
                    softWrap: false,
                    maxLines: _visibleLines,
                    overflow: TextOverflow.clip,
                    style: style,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        color:
            widget.style.codeBackground ??
            theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(widget.style.borderRadius),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          // In a very narrow table cell, give the code the whole cell width.
          if (constraints.maxWidth < 100) {
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                content,
                Align(alignment: AlignmentDirectional.centerEnd, child: copy),
              ],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minHeight: kMinInteractiveDimension,
                  ),
                  child: content,
                ),
              ),
              copy,
            ],
          );
        },
      ),
    );
  }
}

class _Unavailable extends StatelessWidget {
  const _Unavailable({required this.label, required this.icon});
  final String label;
  final IconData icon;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(12),
    child: Wrap(
      spacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [Icon(icon, size: 20), Text(label)],
    ),
  );
}
