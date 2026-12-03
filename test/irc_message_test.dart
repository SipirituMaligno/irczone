import 'package:flutter_test/flutter_test.dart';
import 'package:irczone/irc/irc_message.dart';

void main() {
  test('parses prefix, command, params and trailing', () {
    final m = IrcMessage.parse(':bob!u@h PRIVMSG #irczone :hello there world')!;
    expect(m.nick, 'bob');
    expect(m.command, 'PRIVMSG');
    expect(m.params, ['#irczone', 'hello there world']);
  });

  test('parses PING without prefix', () {
    final m = IrcMessage.parse('PING :irc.irczone.org')!;
    expect(m.command, 'PING');
    expect(m.last, 'irc.irczone.org');
  });

  test('skips IRCv3 tags', () {
    final m = IrcMessage.parse('@time=2026-01-01T00:00:00Z :a!b@c JOIN #x')!;
    expect(m.command, 'JOIN');
    expect(m.params, ['#x']);
  });

  test('parses 353 names', () {
    final m = IrcMessage.parse(':s 353 me = #c :@op +voice plain')!;
    expect(m.params[3], '@op +voice plain');
  });
}
