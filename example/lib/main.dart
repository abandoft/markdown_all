// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:markdown_all/markdown_all.dart';

void main() => runApp(const Showcase());

class Showcase extends StatefulWidget {
  const Showcase({super.key});
  @override
  State<Showcase> createState() => _ShowcaseState();
}

class _ShowcaseState extends State<Showcase> {
  bool _dark = false;
  bool _preview = true;
  final _editor = TextEditingController(text: sample);
  @override
  void dispose() {
    _editor.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      colorSchemeSeed: const Color(0xff70624c),
      brightness: _dark ? Brightness.dark : Brightness.light,
    ),
    home: Scaffold(
      appBar: AppBar(
        title: const Text('markdown_all'),
        actions: [
          IconButton(
            tooltip: _preview ? 'Edit' : 'Preview',
            onPressed: () => setState(() => _preview = !_preview),
            icon: Icon(
              _preview ? Icons.edit_outlined : Icons.visibility_outlined,
            ),
          ),
          IconButton(
            tooltip: 'Theme',
            onPressed: () => setState(() => _dark = !_dark),
            icon: Icon(
              _dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
            ),
          ),
        ],
      ),
      body: Builder(
        builder: (context) => Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 900),
            child: _preview
                ? MarkdownAll(
                    data: _editor.text,
                    scrollable: true,
                    padding: const EdgeInsets.all(24),
                    onTapLink: (uri) => ScaffoldMessenger.of(
                      context,
                    ).showSnackBar(SnackBar(content: Text('$uri'))),
                    mediaBuilder: (_, id) => id == 'demo-media-001'
                        ? const Card(
                            child: Padding(
                              padding: EdgeInsets.all(20),
                              child: Row(
                                children: [
                                  Icon(Icons.play_circle_outline),
                                  SizedBox(width: 12),
                                  Text('Application-owned media widget'),
                                ],
                              ),
                            ),
                          )
                        : null,
                  )
                : Padding(
                    padding: const EdgeInsets.all(24),
                    child: TextField(
                      controller: _editor,
                      expands: true,
                      maxLines: null,
                      textAlignVertical: TextAlignVertical.top,
                      decoration: const InputDecoration(
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
          ),
        ),
      ),
    ),
  );
}

const sample = '''# Markdown preview

Edit this document to try a table, a code block or an image.

[Features](#features) · [Code](#code) · [Flutter](https://flutter.dev)

## Features

- [x] **GFM** tables, task lists and ~~strikethrough~~
- [x] Selection, copy, links and local preview
- [x] Links to headings within this document

| Content | Rendering |
| :--- | :--- |
| Markdown | GFM with safe inline HTML |
| Server HTML | Explicit HTML mode, never parsed twice |
| Media | Authorized application widgets |

## Code

```
godot --editor
```

```gdscript
extends Node

@export var message: String = "Hello, world"

func _ready() -> void:
    print(message) # Preserve source and whitespace
```

<details><summary>Keyboard shortcuts</summary><p>Use <kbd>Ctrl</kbd> + <kbd>C</kbd> to copy selected text.</p></details>

<div data-media-id="demo-media-001"></div>
''';
