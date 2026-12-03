import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:irczone/irc/dcc.dart';
import 'package:irczone/irc/format.dart';
import 'package:irczone/services/previews.dart';
import 'package:irczone/ui/emoji.dart';

void main() {
  test('strips mIRC formatting', () {
    expect(stripFormatting('\x02bold\x02 \x0304,01red\x03 \x1Fu\x1F\x0F'), 'bold red u');
  });

  test('turns links into separate spans', () {
    final spans = formatIrc('see https://irczone.org.', const TextStyle(),
        linkColor: const Color(0xFF0000FF), onLink: (_) {});
    final texts = spans.map((s) => (s as TextSpan).text).toList();
    expect(texts, ['see ', 'https://irczone.org', '.']);
  });

  test('parses a DCC SEND offer', () {
    final t = Dcc.instance.parseOffer('IRCzone', 'bob', 'DCC SEND "my file.txt" 3232235777 5000 1234')!;
    expect(t.fileName, 'my file.txt');
    expect(t.address!.address, '192.168.1.1');
    expect(t.port, 5000);
    expect(t.size, 1234);
    expect(t.status, DccStatus.offered);
  });

  test('refuses unsafe DCC file names', () {
    final t = Dcc.instance.parseOffer('IRCzone', 'eve', 'DCC SEND ../../.bashrc 3232235777 5000 10')!;
    expect(t.fileName.contains('/'), isFalse);
    expect(t.fileName.startsWith('.'), isFalse);
  });

  test('emoji shortcodes', () {
    expect(applyShortcodes('hi :wave: :nope:'), 'hi 👋 :nope:');
  });

  test('finds links for previews', () {
    expect(Previews.linksIn('look https://a.org/x, and http://b.com/y.png!'),
        ['https://a.org/x', 'http://b.com/y.png']);
  });
}
