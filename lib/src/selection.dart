part of 'markdown_all.dart';

/// A paragraph can register multiple selectables (for example a footnote).
/// Group those fragments before inserting separators between document blocks.
class _SelectionGroup extends StatefulWidget {
  const _SelectionGroup(
    this.child, {
    this.separator = '',
    this.cell,
    this.gridSize,
  });
  final Widget child;
  final String separator;
  final (int, int)? cell, gridSize;

  @override
  State<_SelectionGroup> createState() => _SelectionGroupState();
}

class _SelectionGroupState extends State<_SelectionGroup> {
  final _delegate = _DocumentSelectionDelegate();

  @override
  Widget build(BuildContext context) {
    _delegate
      ..separator = widget.separator
      ..cell = widget.cell
      ..gridSize = widget.gridSize;
    return SelectionContainer(delegate: _delegate, child: widget.child);
  }

  @override
  void dispose() {
    _delegate.dispose();
    super.dispose();
  }
}

class _CellSelection extends SelectedContent {
  const _CellSelection({required super.plainText, required this.position});
  final (int, int) position;
}

class _DocumentSelectionDelegate extends StaticSelectionContainerDelegate {
  String separator = '';
  (int, int)? cell, gridSize;

  @override
  void add(Selectable selectable) {
    super.add(selectable);
    // A nested cell can register during a microtask after layout. The SDK
    // enqueues a post-frame update, which needs a frame even on a static page.
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  @override
  SelectedContent? getSelectedContent() {
    final parts = <SelectedContent>[];
    for (final item in selectables) {
      final content = item.getSelectedContent();
      if (content != null && content.plainText.isNotEmpty) parts.add(content);
    }
    if (parts.isEmpty) return null;
    final size = gridSize;
    if (size != null) {
      return SelectedContent(
        plainText: _selectedCells(parts.cast<_CellSelection>(), size),
      );
    }
    final output = StringBuffer();
    String? previous;
    for (final part in parts) {
      if (previous != null && !(separator == '\n' && previous.endsWith('\n'))) {
        output.write(separator);
      }
      output.write(part.plainText);
      previous = part.plainText;
    }
    final position = cell;
    return position == null
        ? SelectedContent(plainText: output.toString())
        : _CellSelection(plainText: output.toString(), position: position);
  }

  String _selectedCells(List<_CellSelection> cells, (int, int) size) {
    final (rows, columns) = size;
    final values = {
      for (final cell in cells)
        cell.position.$1 * columns + cell.position.$2: cell.plainText,
    };
    final range = getSelection();
    final whole =
        range != null &&
        (range.endOffset - range.startOffset).abs() == contentLength;
    final first = whole ? 0 : values.keys.reduce(math.min);
    final last = whole ? rows * columns - 1 : values.keys.reduce(math.max);
    final output = StringBuffer();
    for (var i = first; i <= last; i++) {
      if (i != first) output.write(i % columns == 0 ? '\n' : '\t');
      output.write(values[i] ?? '');
    }
    return output.toString();
  }
}
