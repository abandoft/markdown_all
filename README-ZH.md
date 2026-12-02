# Markdown All

[English](https://github.com/abandoft/markdown_all) · 中文文档

在 Flutter 中显示 Markdown 和过滤后的 HTML 标签，支持 GFM 表格、任务列表和脚注。代码块可以按语言高亮、长行横向滚动、一键复制。

## 显示 Markdown

将以下代码放入 `lib/main.dart` 即可运行。

```dart
import 'package:flutter/material.dart';
import 'package:markdown_all/markdown_all.dart';

void main() => runApp(
  const MaterialApp(
    home: Scaffold(
      body: SafeArea(
        child: Markdown(
          data: '# 运行示例\n\n```bash\nflutter run\n```',
          scrollable: true,
          padding: EdgeInsets.all(16),
        ),
      ),
    ),
  ),
);
```

页面已有 `ListView` 或 `SingleChildScrollView` 时，直接用 `Markdown(data: source)`，由外层负责滚动。

## 链接和相对路径

- 用 `onTapLink` 打开外部链接。
- 文内链接会跳到对应标题，并自动展开所在的折叠区。
- 将原文的 URL 传给 `baseUri` 即可解析相对链接和图片。

```dart
final guideParser = MarkdownParser(
  policy: MarkdownPolicy(
    baseUri: Uri.parse('https://example.org/docs/README.md'),
  ),
);

Widget guide(MarkdownLinkCallback openLink) => Markdown(
  data: '[安装指南](install.md)',
  parser: guideParser,
  onTapLink: openLink,
);
```

## 常用配置

| 用途 | 设置 |
| --- | --- |
| 显示 HTML | `format: MarkdownFormat.html` |
| 调整段落间距 | `style: MarkdownStyle(blockSpacing: 8)` |
| 关闭文本选择 | `selectable: false` |
| 自定义图片 | `imageBuilder` 控制图片的显示方式，`onTapImage` 可替换默认的缩放预览。 |
| 生成目录 | 在 `onDocument` 中读取 `document.headings`，用传给 `controller` 的 `MarkdownController` 调用 `scrollToAnchor(heading.id)`。 |
| 显示长篇只读正文 | 在高度受限的页面设置 `scrollable: true, selectable: false`，滚动时按需构建内容。 |
| 实时预览 | `previewDebounce: Duration(milliseconds: 150)` 合并连续输入，等待时保留上一版正文。 |
| 嵌入播放器或附件 | 在正文中插入 `<div data-media-id="audio-001"></div>`，用 `mediaBuilder` 按 ID 返回用户可访问的媒体组件。 |
