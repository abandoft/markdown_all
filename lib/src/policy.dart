/// The same URL policy is applied before images load and before links reach
/// application callbacks. No native file, asset, script or data URLs are allowed.
class MarkdownPolicy {
  const MarkdownPolicy({
    this.baseUri,
    this.allowImages = true,
    this.allowMailto = true,
    this.maxSourceLength = 1000000,
    this.maxNodes = 30000,
    this.maxDepth = 64,
  });

  /// Origin and path used to resolve relative links and images.
  final Uri? baseUri;
  final bool allowImages;
  final bool allowMailto;

  /// Maximum input length in UTF-16 code units.
  final int maxSourceLength;
  final int maxNodes;
  final int maxDepth;

  /// Returns the resolved URI, or null when this policy rejects [value].
  Uri? resolveUrl(String value, {bool image = false}) {
    if (image && !allowImages) return null;
    final input = value.trim();
    if (input.isEmpty || RegExp(r'[\x00-\x20\x7f\\]').hasMatch(input)) {
      return null;
    }
    var uri = Uri.tryParse(input);
    if (uri == null) return null;
    if (!image && input.startsWith('#')) return uri;
    if (!image && allowMailto && uri.scheme == 'mailto') {
      return uri.path.contains('@') ? uri : null;
    }
    if (!uri.hasScheme) {
      if (baseUri == null) return null;
      uri = baseUri!.resolveUri(uri);
    }
    if (!{'https', 'http'}.contains(uri.scheme) || uri.userInfo.isNotEmpty) {
      return null;
    }
    final host = uri.host
        .toLowerCase()
        .replaceAll(RegExp(r'[\[\]]'), '')
        .replaceFirst(RegExp(r'\.$'), '');
    if (host.contains(':')) {
      final network = int.tryParse(host.split(':').first, radix: 16);
      if (network == null || network < 0x2000 || network > 0x3fff) return null;
    }
    if (host.isEmpty ||
        host == 'localhost' ||
        host.endsWith('.localhost') ||
        host.endsWith('.local') ||
        RegExp(r'^(0x[0-9a-f]+|[0-9]+)$').hasMatch(host)) {
      return null;
    }
    final parts = host.split('.');
    if (parts.every((p) => RegExp(r'^(0x[0-9a-f]+|[0-9]+)$').hasMatch(p))) {
      if (parts.any((p) => p.startsWith('0x'))) return null;
      if (parts.length != 4) return null;
      final ip = parts.map((p) => int.tryParse(p) ?? -1).toList();
      if (ip.any((n) => n < 0 || n > 255) ||
          parts.any((p) => p.length > 1 && p.startsWith('0')) ||
          ip[0] == 0 ||
          ip[0] == 10 ||
          ip[0] == 127 ||
          ip[0] >= 224 ||
          (ip[0] == 169 && ip[1] == 254) ||
          (ip[0] == 172 && ip[1] >= 16 && ip[1] <= 31) ||
          (ip[0] == 192 && ip[1] == 168)) {
        return null;
      }
    }
    return uri;
  }
}
