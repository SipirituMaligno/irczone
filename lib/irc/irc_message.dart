/// Minimal RFC 1459 / IRCv3-tolerant line parser.
class IrcMessage {
  final String? prefix;
  final String command;
  final List<String> params;
  IrcMessage(this.prefix, this.command, this.params);

  String get nick {
    final p = prefix ?? '';
    final i = p.indexOf('!');
    return i > 0 ? p.substring(0, i) : p;
  }

  String get last => params.isEmpty ? '' : params.last;

  static IrcMessage? parse(String line) {
    var s = line.trimRight();
    if (s.isEmpty) return null;
    if (s.startsWith('@')) {
      final i = s.indexOf(' ');
      if (i < 0) return null;
      s = s.substring(i + 1).trimLeft();
    }
    String? prefix;
    if (s.startsWith(':')) {
      final i = s.indexOf(' ');
      if (i < 0) return null;
      prefix = s.substring(1, i);
      s = s.substring(i + 1).trimLeft();
    }
    String? trailing;
    final t = s.indexOf(' :');
    if (t >= 0) {
      trailing = s.substring(t + 2);
      s = s.substring(0, t);
    }
    final parts = s.split(' ').where((e) => e.isNotEmpty).toList();
    if (parts.isEmpty) return null;
    final cmd = parts.removeAt(0).toUpperCase();
    if (trailing != null) parts.add(trailing);
    return IrcMessage(prefix, cmd, parts);
  }
}
