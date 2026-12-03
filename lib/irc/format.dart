import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

/// The 16 standard mIRC colours (plus 99 = default).
const _mirc = <Color>[
  Color(0xFFFFFFFF), Color(0xFF000000), Color(0xFF00007F), Color(0xFF009300),
  Color(0xFFFF0000), Color(0xFF7F0000), Color(0xFF9C009C), Color(0xFFFC7F00),
  Color(0xFFFFFF00), Color(0xFF00FC00), Color(0xFF009393), Color(0xFF00FFFF),
  Color(0xFF0000FC), Color(0xFFFF00FF), Color(0xFF7F7F7F), Color(0xFFD2D2D2),
];

final _url = RegExp(r'''((https?://|www\.)[^\s<>"']+)''', caseSensitive: false);

/// Removes mIRC formatting codes (bold, colours, italics…), e.g. for
/// notifications and logs.
String stripFormatting(String s) => s
    .replaceAll(RegExp(r'\x03(\d{1,2}(,\d{1,2})?)?'), '')
    .replaceAll(RegExp(r'[\x02\x0F\x16\x1D\x1E\x1F\x11]'), '');

class _St {
  bool bold = false, italic = false, underline = false, strike = false;
  int? fg, bg;
  void reset() {
    bold = italic = underline = strike = false;
    fg = bg = null;
  }
}

/// Font with colour emoji and flags (fonts-noto-color-emoji on Linux).
const kEmojiFont = 'Noto Color Emoji';

final _flags = RegExp(r'(?:[\u{1F1E6}-\u{1F1FF}]{2})+', unicode: true);

/// Adds text, drawing flag emoji with the colour emoji font (otherwise some
/// Linux fonts show them as two boxed letters).
void _addText(List<InlineSpan> spans, String text, TextStyle s) {
  var last = 0;
  for (final m in _flags.allMatches(text)) {
    if (m.start > last) spans.add(TextSpan(text: text.substring(last, m.start), style: s));
    spans.add(TextSpan(text: m.group(0), style: s.copyWith(fontFamily: kEmojiFont)));
    last = m.end;
  }
  if (last < text.length) spans.add(TextSpan(text: text.substring(last), style: s));
}

/// Turns one IRC message into styled text: mIRC bold/colour/italic/underline
/// codes and clickable links.
List<InlineSpan> formatIrc(String text, TextStyle base,
    {required Color linkColor, required void Function(String url) onLink}) {
  final spans = <InlineSpan>[];
  final st = _St();
  final buf = StringBuffer();

  TextStyle style() {
    var s = base;
    if (st.bold) s = s.copyWith(fontWeight: FontWeight.bold);
    if (st.italic) s = s.copyWith(fontStyle: FontStyle.italic);
    final deco = <TextDecoration>[
      if (st.underline) TextDecoration.underline,
      if (st.strike) TextDecoration.lineThrough,
    ];
    if (deco.isNotEmpty) s = s.copyWith(decoration: TextDecoration.combine(deco));
    if (st.fg != null && st.fg! < 16) s = s.copyWith(color: _mirc[st.fg!]);
    if (st.bg != null && st.bg! < 16) {
      s = s.copyWith(backgroundColor: _mirc[st.bg!]);
    }
    return s;
  }

  void flush() {
    if (buf.isEmpty) return;
    final chunk = buf.toString();
    buf.clear();
    final s = style();
    var last = 0;
    for (final m in _url.allMatches(chunk)) {
      if (m.start > last) {
        _addText(spans, chunk.substring(last, m.start), s);
      }
      var url = m.group(0)!;
      // Leave trailing punctuation outside the link.
      var tail = '';
      while (url.isNotEmpty && '.,;:!?)]}'.contains(url[url.length - 1])) {
        tail = url[url.length - 1] + tail;
        url = url.substring(0, url.length - 1);
      }
      final target = url.toLowerCase().startsWith('www.') ? 'https://$url' : url;
      spans.add(TextSpan(
        text: url,
        style: s.copyWith(
            color: linkColor, decoration: TextDecoration.underline),
        recognizer: TapGestureRecognizer()..onTap = () => onLink(target),
      ));
      if (tail.isNotEmpty) spans.add(TextSpan(text: tail, style: s));
      last = m.end;
    }
    if (last < chunk.length) {
      _addText(spans, chunk.substring(last), s);
    }
  }

  var i = 0;
  while (i < text.length) {
    final c = text.codeUnitAt(i);
    switch (c) {
      case 0x02:
        flush();
        st.bold = !st.bold;
        i++;
        break;
      case 0x1D:
        flush();
        st.italic = !st.italic;
        i++;
        break;
      case 0x1F:
        flush();
        st.underline = !st.underline;
        i++;
        break;
      case 0x1E:
        flush();
        st.strike = !st.strike;
        i++;
        break;
      case 0x0F:
        flush();
        st.reset();
        i++;
        break;
      case 0x16: // reverse: swap colours
        flush();
        final f = st.fg;
        st.fg = st.bg ?? 1;
        st.bg = f ?? 0;
        i++;
        break;
      case 0x11: // monospace: ignore
        i++;
        break;
      case 0x03:
        flush();
        i++;
        final m = RegExp(r'^(\d{1,2})(,(\d{1,2}))?').firstMatch(text.substring(i));
        if (m == null) {
          st.fg = null;
          st.bg = null;
        } else {
          st.fg = int.parse(m.group(1)!);
          if (m.group(3) != null) st.bg = int.parse(m.group(3)!);
          i += m.group(0)!.length;
        }
        break;
      default:
        buf.writeCharCode(c);
        i++;
    }
  }
  flush();
  return spans;
}
