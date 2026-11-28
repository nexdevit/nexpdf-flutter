import 'dart:convert';

import 'package:flutter/material.dart';

/// A button the host app adds to the reader.
class NexPdfCustomItem {
  /// Returned in the `customItemTapped` event.
  final String id;
  final String title;

  /// send, check, info, help, star, share, download, bookmark, settings, link, mail.
  final String? icon;

  /// top (header), toolbar (the mode's tool row) or more (the More menu, the default).
  final String location;

  /// toolbar location: only in these modes (null = every mode).
  final List<String>? modes;

  const NexPdfCustomItem({required this.id, required this.title, this.icon, this.location = 'more', this.modes});

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        if (icon != null) 'icon': icon,
        'location': location,
        if (modes != null) 'modes': modes,
      };
}

/// The NexPDF UI configuration: the same JSON on Web, iOS, Android, Flutter and React Native
/// (sdks/ui-config/schema.json). Every key is optional; unknown keys and ids are ignored.
///
/// Build it from JSON ([NexPdfUIConfig.fromJson] / [NexPdfUIConfig.parse]) or in code:
///
/// ```dart
/// final config = NexPdfUIConfig.fromJson({
///   'modeConfig': {'availableModes': ['viewer', 'annotations']},
///   'toolbarConfig': {'customItems': [{'id': 'send', 'title': 'Send', 'icon': 'send', 'location': 'top'}]},
///   'globalConfig': {'accentColor': '#0F766E', 'themeMode': 'dark'},
/// });
/// ```
class NexPdfUIConfig {
  /// The raw JSON, passed as is to the native readers.
  final Map<String, dynamic> json;

  const NexPdfUIConfig([this.json = const {}]);

  factory NexPdfUIConfig.fromJson(Map<String, dynamic> json) => NexPdfUIConfig(json);

  /// Parses configuration JSON; invalid JSON gives the defaults.
  factory NexPdfUIConfig.parse(String source) {
    try {
      final v = jsonDecode(source);
      return NexPdfUIConfig(v is Map<String, dynamic> ? v : const {});
    } on FormatException {
      return const NexPdfUIConfig();
    }
  }

  String toJsonString() => jsonEncode(json);

  Map<String, dynamic> _section(String k) => json[k] is Map<String, dynamic> ? json[k] as Map<String, dynamic> : const {};
  List<String>? _list(Map<String, dynamic> o, String k) => o[k] is List ? (o[k] as List).whereType<String>().toList() : null;
  String? _str(Map<String, dynamic> o, String k) => o[k] is String && (o[k] as String).isNotEmpty ? o[k] as String : null;

  // ── modeConfig ──
  bool get readOnly => _section('modeConfig')['readOnly'] == true;
  String? get initialMode => _str(_section('modeConfig'), 'initialMode');
  List<String>? get availableModes => _list(_section('modeConfig'), 'availableModes');

  bool modeAllowed(String mode) {
    if (readOnly) return mode == 'viewer';
    final m = availableModes;
    return m == null || m.isEmpty || m.contains(mode);
  }

  // ── toolbarConfig ──
  Set<String> get hiddenItems => (_list(_section('toolbarConfig'), 'hiddenItems') ?? const []).toSet();

  /// A built-in item (toolbar id or `menu.<id>`) is hidden.
  bool hidden(String id) {
    if (hiddenItems.contains(id)) return true;
    return readOnly && const {'undo', 'redo', 'open', 'menu.open', 'pages', 'menu.pageEditor'}.contains(id);
  }

  List<NexPdfCustomItem> get customItems {
    final raw = _section('toolbarConfig')['customItems'];
    if (raw is! List) return const [];
    return [
      for (final it in raw.whereType<Map<String, dynamic>>())
        if (_str(it, 'id') != null && _str(it, 'title') != null)
          NexPdfCustomItem(
            id: it['id'] as String,
            title: it['title'] as String,
            icon: _str(it, 'icon'),
            location: _str(it, 'location') ?? 'more',
            modes: _list(it, 'modes'),
          ),
    ];
  }

  List<NexPdfCustomItem> customItemsAt(String location, {String? mode}) => customItems
      .where((c) => c.location == location && (mode == null || c.modes == null || c.modes!.contains(mode)))
      .toList();

  // ── annotationsConfig / formsConfig ──
  List<String>? get annotationTools => _list(_section('annotationsConfig'), 'availableTools');
  List<String>? get formTools => _list(_section('formsConfig'), 'availableTools');
  bool annotationToolAllowed(String id) => annotationTools == null || annotationTools!.contains(id);
  bool formToolAllowed(String id) => formTools == null || formTools!.contains(id);
  Color? get defaultColor => parseColor(_str(_section('annotationsConfig'), 'defaultColor'));
  List<Color> get colorPalette =>
      (_list(_section('annotationsConfig'), 'colorPalette') ?? const []).map(parseColor).whereType<Color>().toList();
  List<String> get stamps => (_list(_section('annotationsConfig'), 'stamps') ?? const [])
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty)
      .map((s) => s.length > 40 ? s.substring(0, 40) : s)
      .toList();

  // ── globalConfig ──
  ThemeMode get themeMode => switch (_str(_section('globalConfig'), 'themeMode')) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        _ => ThemeMode.system,
      };
  Color? get accentColor => parseColor(_str(_section('globalConfig'), 'accentColor'));

  /// null: the device language.
  String? get language {
    final l = _str(_section('globalConfig'), 'language');
    return l == 'system' ? null : l;
  }

  /// A string override for [key] in [language], from `strings` or an extra `languages` entry.
  String? string(String key, String language) {
    final g = _section('globalConfig');
    final over = g['strings'] is Map ? (g['strings'] as Map)[language] : null;
    if (over is Map && over[key] is String) return over[key] as String;
    final langs = g['languages'] is Map ? (g['languages'] as Map)[language] : null;
    final s = langs is Map ? langs['strings'] : null;
    return s is Map && s[key] is String ? s[key] as String : null;
  }

  /// `#RRGGBB` or `#RRGGBBAA` (CSS order).
  static Color? parseColor(String? hex) {
    if (hex == null || !RegExp(r'^#([0-9a-fA-F]{6}|[0-9a-fA-F]{8})$').hasMatch(hex)) return null;
    final rgb = int.parse(hex.substring(1, 7), radix: 16);
    final a = hex.length == 9 ? int.parse(hex.substring(7), radix: 16) : 0xFF;
    return Color((a << 24) | rgb);
  }

  /// Material icon for a custom item's icon name.
  static IconData icon(String? name) => switch (name) {
        'send' => Icons.send_outlined,
        'share' => Icons.share_outlined,
        'upload' => Icons.upload_outlined,
        'check' => Icons.check_circle_outline,
        'info' => Icons.info_outline,
        'help' => Icons.help_outline,
        'star' => Icons.star_outline,
        'flag' => Icons.flag_outlined,
        'bookmark' => Icons.bookmark_outline,
        'download' => Icons.download_outlined,
        'mail' => Icons.mail_outline,
        'settings' => Icons.settings_outlined,
        'link' => Icons.link,
        _ => Icons.add_circle_outline,
      };
}
