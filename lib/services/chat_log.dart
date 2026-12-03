import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../irc/format.dart';
import '../models.dart';

/// One search hit from the saved logs.
class LogHit {
  final String network;
  final String chat;
  final String day; // yyyy-mm-dd
  final String line;
  LogHit(this.network, this.chat, this.day, this.line);
}

/// Saves every chat to plain text files, one file per chat per day:
///   <app data>/logs/<network>/<chat>/2026-12-03.log
/// On Linux that is ~/.local/share/org.irczone.irczone/logs/.
class ChatLog {
  static bool enabled = false;
  static Directory? _root;
  static final Map<String, IOSink> _open = {};
  static final Map<String, String> _openDay = {};

  static Future<Directory> root() async {
    if (_root != null) return _root!;
    final base = await getApplicationSupportDirectory();
    _root = Directory('${base.path}${Platform.pathSeparator}logs');
    await _root!.create(recursive: true);
    return _root!;
  }

  static String _safe(String s) =>
      s.replaceAll(RegExp(r'[^A-Za-z0-9#&._\-]'), '_').toLowerCase();

  static String _two(int n) => n.toString().padLeft(2, '0');
  static String _day(DateTime t) => '${t.year}-${_two(t.month)}-${_two(t.day)}';

  static String _render(ChatLine l) {
    final t = l.time;
    final ts = '${_two(t.hour)}:${_two(t.minute)}:${_two(t.second)}';
    final text = stripFormatting(l.text);
    switch (l.kind) {
      case LineKind.message:
        return '[$ts] <${l.from}> $text';
      case LineKind.action:
        return '[$ts] * ${l.from} $text';
      case LineKind.notice:
        return '[$ts] -${l.from}- $text';
      case LineKind.error:
        return '[$ts] ! $text';
      default:
        return '[$ts] * $text';
    }
  }

  /// Call once at start-up so writing can be synchronous.
  static Future<void> init() async {
    try {
      await root();
    } catch (_) {}
  }

  /// Appends one line. Never throws: a full disk must not break chatting.
  static void write(String network, String chat, ChatLine l) {
    final r = _root;
    if (!enabled || r == null) return;
    try {
      final day = _day(l.time);
      final key = '${_safe(network)}/${_safe(chat == '*' ? 'server' : chat)}';
      var sink = _open[key];
      if (sink == null || _openDay[key] != day) {
        sink?.close();
        final dir = Directory('${r.path}/$key');
        dir.createSync(recursive: true);
        sink = File('${dir.path}/$day.log')
            .openWrite(mode: FileMode.append, encoding: utf8);
        _open[key] = sink;
        _openDay[key] = day;
      }
      sink.writeln(_render(l));
    } catch (_) {}
  }

  static Future<void> flushAll() async {
    for (final s in _open.values) {
      try {
        await s.flush();
      } catch (_) {}
    }
  }

  /// Searches all saved logs (newest days first). Case-insensitive.
  static Future<List<LogHit>> search(String query, {int limit = 300}) async {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return [];
    await flushAll();
    final r = await root();
    final files = <File>[];
    await for (final e in r.list(recursive: true, followLinks: false)) {
      if (e is File && e.path.endsWith('.log')) files.add(e);
    }
    files.sort((a, b) => b.path.split('/').last.compareTo(a.path.split('/').last));
    final hits = <LogHit>[];
    for (final f in files) {
      final parts = f.path.substring(r.path.length + 1).split('/');
      if (parts.length < 3) continue;
      final day = parts[2].replaceAll('.log', '');
      try {
        final lines = await f.readAsLines(encoding: utf8);
        for (final line in lines.reversed) {
          if (line.toLowerCase().contains(q)) {
            hits.add(LogHit(parts[0], parts[1], day, line));
            if (hits.length >= limit) return hits;
          }
        }
      } catch (_) {}
    }
    return hits;
  }

  static Future<String> folderPath() async => (await root()).path;
}
