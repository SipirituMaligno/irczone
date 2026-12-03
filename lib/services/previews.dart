import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// What a link preview card shows.
class LinkPreview {
  final String url;
  final String? title;
  final String? description;
  final String? image; // picture URL
  final String site;
  final bool isImage; // the link itself is a picture
  LinkPreview(this.url,
      {this.title, this.description, this.image, required this.site, this.isImage = false});
}

/// Fetches previews for links posted in chat (title, description, picture),
/// with a cache. Only public http(s) pages; at most 256 KB is read.
class Previews {
  static bool enabled = true;
  static final Map<String, Future<LinkPreview?>> _cache = {};

  static final _imageExt = RegExp(r'\.(png|jpe?g|gif|webp)(\?.*)?$', caseSensitive: false);
  static final _yt = RegExp(
      r'(?:youtube\.com/(?:watch\?(?:.*&)?v=|shorts/)|youtu\.be/)([A-Za-z0-9_-]{11})');

  /// The links in a message (max 2 previews per message).
  static List<String> linksIn(String text) {
    final out = <String>[];
    for (final m in RegExp(r'''https?://[^\s<>"']+''', caseSensitive: false)
        .allMatches(text)) {
      var u = m.group(0)!;
      while (u.isNotEmpty && '.,;:!?)]}'.contains(u[u.length - 1])) {
        u = u.substring(0, u.length - 1);
      }
      if (!out.contains(u)) out.add(u);
      if (out.length == 2) break;
    }
    return out;
  }

  static bool _privateHost(String h) {
    final x = h.toLowerCase();
    return x == 'localhost' ||
        x.endsWith('.local') ||
        x.startsWith('127.') ||
        x.startsWith('10.') ||
        x.startsWith('192.168.') ||
        RegExp(r'^172\.(1[6-9]|2\d|3[01])\.').hasMatch(x) ||
        x == '[::1]';
  }

  static Future<LinkPreview?> get(String url) {
    return _cache.putIfAbsent(url, () => _load(url));
  }

  static Future<LinkPreview?> _load(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null || !(uri.scheme == 'http' || uri.scheme == 'https')) return null;
    if (_privateHost(uri.host)) return null;
    final site = uri.host.replaceFirst(RegExp(r'^www\.'), '');

    if (_imageExt.hasMatch(uri.path)) {
      return LinkPreview(url, image: url, site: site, isImage: true);
    }
    final yt = _yt.firstMatch(url);
    if (yt != null) {
      final id = yt.group(1)!;
      final page = await _fetchMeta(url);
      return LinkPreview(url,
          title: page?.title ?? 'YouTube video',
          image: 'https://i.ytimg.com/vi/$id/hqdefault.jpg',
          site: 'YouTube');
    }
    return _fetchMeta(url);
  }

  static String? _meta(String html, String prop) {
    final a = RegExp(
            '<meta[^>]+(?:property|name)=["\']$prop["\'][^>]*content=["\']([^"\']*)["\']',
            caseSensitive: false)
        .firstMatch(html);
    if (a != null) return _unescape(a.group(1)!);
    final b = RegExp(
            '<meta[^>]+content=["\']([^"\']*)["\'][^>]*(?:property|name)=["\']$prop["\']',
            caseSensitive: false)
        .firstMatch(html);
    return b == null ? null : _unescape(b.group(1)!);
  }

  static String _unescape(String s) => s
      .replaceAll('&amp;', '&')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&#x27;', "'")
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .trim();

  static Future<LinkPreview?> _fetchMeta(String url) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 6)
      ..userAgent = 'Mozilla/5.0 (X11; Linux x86_64) IRCzone/1.1 (link preview)';
    try {
      final req = await client.getUrl(Uri.parse(url)).timeout(const Duration(seconds: 6));
      req.followRedirects = true;
      req.maxRedirects = 4;
      final res = await req.close().timeout(const Duration(seconds: 8));
      final type = res.headers.contentType;
      final host = res.redirects.isNotEmpty
          ? res.redirects.last.location.host
          : Uri.parse(url).host;
      final site = host.replaceFirst(RegExp(r'^www\.'), '');
      if (type != null && type.primaryType == 'image') {
        await res.drain<void>();
        return LinkPreview(url, image: url, site: site, isImage: true);
      }
      if (type != null && type.subType != 'html') {
        await res.drain<void>();
        return null;
      }
      final bytes = <int>[];
      await for (final chunk in res.timeout(const Duration(seconds: 8))) {
        bytes.addAll(chunk);
        if (bytes.length > 256 * 1024) break;
      }
      final html = utf8.decode(bytes, allowMalformed: true);
      final title = _meta(html, 'og:title') ??
          _meta(html, 'twitter:title') ??
          RegExp(r'<title[^>]*>([^<]*)</title>', caseSensitive: false)
              .firstMatch(html)
              ?.group(1)
              ?.trim();
      final desc = _meta(html, 'og:description') ?? _meta(html, 'description');
      var image = _meta(html, 'og:image') ?? _meta(html, 'twitter:image');
      if (image != null && image.startsWith('/')) {
        image = Uri.parse(url).resolve(image).toString();
      }
      if ((title == null || title.isEmpty) && image == null) return null;
      return LinkPreview(url,
          title: title == null ? null : _unescape(title),
          description: desc,
          image: image,
          site: site);
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }
}
