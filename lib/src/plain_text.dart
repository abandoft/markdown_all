part of 'document.dart';

class _DocumentText {
  final _buffer = StringBuffer();
  bool _newBlock = false;
  bool _space = false;
  bool _lineStart = true;

  static final _whitespace = RegExp(r'[\t\n\f\r ]+');
  static const _blocks = {
    'p',
    'div',
    'section',
    'blockquote',
    'pre',
    'ul',
    'ol',
    'li',
    'hr',
    'h1',
    'h2',
    'h3',
    'h4',
    'h5',
    'h6',
    'dl',
    'dt',
    'dd',
    'details',
    'summary',
    'table',
    'caption',
    'tr',
  };

  static String read(Iterable<MarkdownNode> nodes) {
    final writer = _DocumentText();
    for (final node in nodes) {
      writer._visit(node);
    }
    return writer._buffer.toString();
  }

  void _boundary() {
    _newBlock = true;
    _space = false;
  }

  void _write(String value) {
    if (value.isEmpty) return;
    if (!_lineStart) {
      if (_newBlock) {
        _buffer.write('\n');
      } else if (_space) {
        _buffer.write(' ');
      }
    }
    _buffer.write(value);
    _newBlock = false;
    _space = false;
    _lineStart = value.endsWith('\n');
  }

  void _text(String text) {
    final value = text.replaceAll(_whitespace, ' ');
    if (value.startsWith(' ')) _space = true;
    final start = value.startsWith(' ') ? 1 : 0;
    final end = value.length - (value.endsWith(' ') ? 1 : 0);
    if (end > start) _write(value.substring(start, end));
    if (value.endsWith(' ')) _space = true;
  }

  void _visit(MarkdownNode node) {
    final block = _blocks.contains(node.tag);
    if (block) _boundary();
    switch (node.tag) {
      case '#text':
        _text(node.text);
      case 'br':
        _space = false;
        _write('\n');
      case 'pre':
      case 'code':
      case 'kbd':
      case 'samp':
        _write(node.textContent);
      case 'img':
        _text(node.attributes['alt'] ?? '');
      case 'input':
        _write(node.attributes.containsKey('checked') ? '[x]' : '[ ]');
        _space = true;
      case 'tr':
        _write(
          node.children
              .where((n) => n.tag == 'td' || n.tag == 'th')
              .map((cell) => read(cell.children))
              .join('\t'),
        );
      default:
        for (final child in node.children) {
          _visit(child);
        }
    }
    if (block) _boundary();
  }
}
