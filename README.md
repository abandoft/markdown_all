# markdown_all

English · [中文文档](https://github.com/abandoft/markdown_all/blob/main/README-ZH.md)

Render Markdown and a filtered set of HTML tags in Flutter, with support for GFM tables, task lists, and footnotes. Code blocks offer language-specific syntax highlighting, horizontal scrolling for long lines, and one-click copying.

## Display Markdown

Use this example as your app’s `lib/main.dart`.

```dart
import 'package:flutter/material.dart';
import 'package:markdown_all/markdown_all.dart';

void main() => runApp(
  const MaterialApp(
    home: Scaffold(
      body: SafeArea(
        child: Markdown(
          data: '# Run the example\n\n```bash\nflutter run\n```',
          scrollable: true,
          padding: EdgeInsets.all(16),
        ),
      ),
    ),
  ),
);
```

Inside a `ListView` or `SingleChildScrollView`, use `Markdown(data: source)` to let the parent handle scrolling.

## Links and relative paths

- Use `onTapLink` to open external links.
- Heading links scroll to their targets and expand any enclosing details.
- Set `baseUri` to the source document’s URL to resolve relative links and images.

```dart
final guideParser = MarkdownParser(
  policy: MarkdownPolicy(
    baseUri: Uri.parse('https://example.org/docs/README.md'),
  ),
);

Widget guide(MarkdownLinkCallback openLink) => Markdown(
  data: '[Installation guide](install.md)',
  parser: guideParser,
  onTapLink: openLink,
);
```

## Common options

| Task | Setting |
| --- | --- |
| Display HTML | `format: MarkdownFormat.html` |
| Adjust paragraph spacing | `style: MarkdownStyle(blockSpacing: 8)` |
| Disable text selection | `selectable: false` |
| Customize images | Use `imageBuilder` to render images and `onTapImage` to replace the default zoomable preview. |
| Build a table of contents | Read `document.headings` in `onDocument` and call `scrollToAnchor(heading.id)` on the `MarkdownController` passed to `controller`. |
| Display a long read-only page | Set `scrollable: true, selectable: false` in a bounded-height view to build content as you scroll. |
| Preview edits | Set `previewDebounce: Duration(milliseconds: 150)` to combine successive edits and keep the previous preview visible while waiting. |
| Embed a player or attachment | Insert `<div data-media-id="audio-001"></div>` and use `mediaBuilder` to return a widget for media the user can access. |
