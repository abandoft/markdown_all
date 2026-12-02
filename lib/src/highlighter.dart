import 'dart:ui' show Brightness;

import 'package:flutter/painting.dart';
import 'package:re_highlight/re_highlight.dart';
import 'package:re_highlight/languages/bash.dart';
import 'package:re_highlight/languages/cpp.dart';
import 'package:re_highlight/languages/csharp.dart';
import 'package:re_highlight/languages/css.dart';
import 'package:re_highlight/languages/dart.dart';
import 'package:re_highlight/languages/glsl.dart';
import 'package:re_highlight/languages/javascript.dart';
import 'package:re_highlight/languages/json.dart';
import 'package:re_highlight/languages/python.dart';
import 'package:re_highlight/languages/sql.dart';
import 'package:re_highlight/languages/typescript.dart';
import 'package:re_highlight/languages/xml.dart';
import 'package:re_highlight/languages/yaml.dart';
import 'package:re_highlight/styles/github.dart';
import 'package:re_highlight/styles/github-dark.dart';

typedef MarkdownCodeHighlighter =
    TextSpan Function(
      String code,
      String language,
      TextStyle style,
      Brightness brightness,
    );

/// Explicit languages only: unlabelled/unknown/very large code stays plain text.
/// No expensive guessing across hundreds of grammars on every widget build.
class MarkdownHighlighter {
  MarkdownHighlighter._();
  static final _engine = Highlight()
    ..registerLanguages({
      'gdscript': Mode(
        aliases: ['gd'],
        keywords: {
          'keyword':
              'extends class class_name var const func signal enum static '
              'if elif else for while match break continue return pass await yield '
              'assert preload load self super and or not in is as tool onready export '
              'setget set get breakpoint',
          'literal': 'true false null PI TAU INF NAN',
          'built_in':
              'print push_error push_warning str int float bool String '
              'Vector2 Vector3 Vector4 Color Array Dictionary Node Node2D Node3D '
              'Callable StringName Transform2D Transform3D PackedScene',
        },
        contains: [
          Mode(className: 'comment', begin: '#', end: r'$'),
          Mode(
            className: 'string',
            begin: '"""',
            end: '"""',
            contains: [BACKSLASH_ESCAPE],
          ),
          Mode(
            className: 'string',
            begin: "'''",
            end: "'''",
            contains: [BACKSLASH_ESCAPE],
          ),
          QUOTE_STRING_MODE,
          APOS_STRING_MODE,
          C_NUMBER_MODE,
          Mode(className: 'meta', begin: r'@[A-Za-z_][A-Za-z0-9_]*'),
        ],
      ),
      'glsl': langGlsl,
      'csharp': langCsharp,
      'cpp': langCpp,
      'dart': langDart,
      'javascript': langJavascript,
      'typescript': langTypescript,
      'json': langJson,
      'python': langPython,
      'bash': langBash,
      'xml': langXml,
      'css': langCss,
      'yaml': langYaml,
      'sql': langSql,
    });

  static TextSpan highlight(
    String code,
    String language,
    TextStyle style,
    Brightness brightness,
  ) {
    final normalized = language.trim().toLowerCase();
    final name =
        const {
          'gd': 'gdscript',
          'gdshader': 'glsl',
          'shader': 'glsl',
          'cs': 'csharp',
          'c#': 'csharp',
          'c++': 'cpp',
          'c': 'cpp',
          'js': 'javascript',
          'ts': 'typescript',
          'py': 'python',
          'sh': 'bash',
          'shell': 'bash',
          'html': 'xml',
          'yml': 'yaml',
        }[normalized] ??
        normalized;
    if (code.length > 24000 ||
        name.isEmpty ||
        _engine.getLanguage(name) == null) {
      return TextSpan(text: code, style: style);
    }
    try {
      final result = _engine.highlight(
        code: code,
        language: name,
        ignoreIllegals: true,
      );
      final renderer = TextSpanRenderer(
        style,
        brightness == Brightness.dark ? githubDarkTheme : githubTheme,
      );
      result.render(renderer);
      final span = renderer.span;
      if (span != null && span.toPlainText() == code) return span;
    } catch (_) {
      // Highlighting must never prevent reading/copying the original code.
    }
    return TextSpan(text: code, style: style);
  }
}
