part of 'markdown_all.dart';

/// A controller for the anchors of one mounted [Markdown] view.
class MarkdownController {
  _MarkdownState? _view;

  void _attach(_MarkdownState view) {
    if (_view != null && _view != view) {
      throw StateError(
        'A MarkdownController can only be attached to one Markdown.',
      );
    }
    _view = view;
  }

  void _detach(_MarkdownState view) {
    if (_view == view) _view = null;
  }

  /// Scroll to a heading or explicit HTML ID, expanding enclosing details.
  /// Pass the ID itself (for example, [MarkdownHeading.id]). Returns false
  /// when the document is unavailable or the target cannot be displayed.
  /// A lazy reader lays out the full document when the target is offscreen
  /// and has not been built, so variable-height blocks are measured correctly.
  Future<bool> scrollToAnchor(String id) async =>
      await _view?._scrollToAnchor(id) ?? false;
}

class _DocumentAnchors {
  final keys = <String, GlobalKey>{};
  final _details = <MarkdownNode, _DetailsState>{};

  _DetailsState detailsFor(MarkdownNode node) => _details.putIfAbsent(
    node,
    () => _DetailsState(node.attributes.containsKey('open')),
  );

  List<MarkdownNode>? enclosingDetails(List<MarkdownNode> nodes, String id) {
    final path = <MarkdownNode>[];
    bool visit(MarkdownNode node) {
      if (node.attributes['id'] == id) return true;
      for (final child in node.children) {
        final folded = node.tag == 'details' && child.tag != 'summary';
        if (folded) path.add(node);
        if (visit(child)) return true;
        if (folded) path.removeLast();
      }
      return false;
    }

    return nodes.any(visit) ? path : null;
  }

  void clear() {
    keys.clear();
    _details.clear();
  }
}

class _DetailsState {
  _DetailsState(this.expanded);
  bool expanded;
  LocalKey key = PageStorageKey(Object());

  void reveal() {
    if (expanded) return;
    expanded = true;
    // Mount the closed subtree at its final height. A scroll offset measured
    // during ExpansionTile's opening animation can stop above the target.
    key = PageStorageKey(Object());
  }
}
