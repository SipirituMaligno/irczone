import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../models.dart';
import '../platform.dart';
import 'dcc.dart';
import 'irc_message.dart';

enum ConnStatus { disconnected, connecting, connected }

typedef MentionCallback = void Function(
    IrcConnection conn, Buffer buffer, ChatLine line);

class IrcConnection extends ChangeNotifier {
  final NetworkConfig config;
  String nick;
  final String realName;
  final MentionCallback? onMention;
  final String? nickPassword;

  /// Server password (PASS), e.g. "user/network:password" for ZNC.
  final String? serverPass;

  /// SASL PLAIN password (account name is config.saslUser).
  final String? saslPass;

  /// Nicks you have chosen to ignore (shared by all networks, saved).
  final Set<String> ignored;
  final VoidCallback? onIgnoreChanged;

  /// Called when the connection is lost by itself (not when the user
  /// disconnects). If set, the connection does not retry on its own.
  final void Function(String reason)? onLost;

  ConnStatus status = ConnStatus.disconnected;
  final Map<String, Buffer> buffers = {};
  String? activeKey;

  Socket? _sock;
  StreamSubscription<String>? _sub;
  Timer? _retry;
  Timer? _watchdog;
  DateTime _lastRx = DateTime.now();
  int _attempt = 0;
  bool _want = false;
  bool _registered = false;

  String _wantedNick = '';
  String? _openOnJoin;

  IrcConnection(this.config, this.nick, this.realName,
      {this.onMention,
      this.nickPassword,
      this.onLost,
      this.serverPass,
      this.saslPass,
      Set<String>? ignored,
      this.onIgnoreChanged})
      : ignored = ignored ?? <String>{} {
    _wantedNick = nick;
    _buffer('*');
  }

  String _key(String n) => n.toLowerCase();

  Buffer _buffer(String name) =>
      buffers.putIfAbsent(_key(name), () => Buffer(name, network: config.name));

  Buffer get server => buffers['*']!;

  Buffer? get active => activeKey == null ? null : buffers[activeKey];

  void setActive(String key) {
    // Remember where you stopped reading the chat you are leaving.
    final old = activeKey == null ? null : buffers[activeKey];
    if (old != null && old.lines.isNotEmpty && activeKey != key) {
      old.lastSeen = old.lines.last;
    }
    activeKey = key;
    final b = buffers[key];
    if (b != null) {
      b.unread = 0;
      b.mentioned = false;
    }
    notifyListeners();
  }

  // ---------------------------------------------------------------- connect

  Future<void> connect() async {
    _want = true;
    _retry?.cancel();
    if (status != ConnStatus.disconnected) return;
    status = ConnStatus.connecting;
    _registered = false;
    _log(server, 'Connecting to ${config.host}:${config.port}…');
    notifyListeners();
    try {
      // Certificate validation stays ON (default behaviour).
      final s = config.tls
          ? await SecureSocket.connect(config.host, config.port,
              timeout: const Duration(seconds: 15),
              // Only for self-signed bouncers, and only if the user asked.
              onBadCertificate: config.allowBadCert ? (_) => true : null)
          : await Socket.connect(config.host, config.port,
              timeout: const Duration(seconds: 15));
      _sock = s;
      _lastRx = DateTime.now();
      _sub = s
          .cast<List<int>>()
          .transform(const Utf8Decoder(allowMalformed: true))
          .transform(const LineSplitter())
          .listen(_onLine, onError: (e) => _dropped('$e'), onDone: () {
        _dropped('Connection closed');
      });
      _caps.clear();
      _sasl = config.saslUser.isNotEmpty && (saslPass ?? '').isNotEmpty;
      if (_sasl) _send('CAP LS 302');
      final sp = serverPass;
      if (sp != null && sp.isNotEmpty) _send('PASS $sp');
      _send('NICK $nick');
      _send('USER ${_safeUser(nick)} 0 * :$realName');
      _watchdog?.cancel();
      _watchdog = Timer.periodic(const Duration(seconds: 60), (_) {
        if (status != ConnStatus.connected) return;
        if (DateTime.now().difference(_lastRx).inSeconds > 200) {
          _dropped('Ping timeout');
        } else {
          _send('PING :keepalive');
        }
      });
    } catch (e) {
      _dropped('Could not connect: $e');
    }
  }

  bool _sasl = false;
  final Set<String> _caps = {};

  String _safeUser(String n) => n.replaceAll(RegExp(r'[^A-Za-z0-9_\-]'), '');

  void disconnect({String reason = 'Leaving'}) {
    _want = false;
    _retry?.cancel();
    if (_sock != null) {
      _send('QUIT :$reason');
    }
    _teardown();
    status = ConnStatus.disconnected;
    _log(server, 'Disconnected.');
    notifyListeners();
  }

  void _teardown() {
    _watchdog?.cancel();
    _sub?.cancel();
    _sub = null;
    _sock?.destroy();
    _sock = null;
  }

  void _dropped(String why) {
    _teardown();
    status = ConnStatus.disconnected;
    _log(server, why, kind: LineKind.error);
    notifyListeners();
    if (_want && onLost != null) {
      _want = false;
      onLost!(why);
      return;
    }
    if (_want) {
      _attempt++;
      final secs = (2 << (_attempt.clamp(1, 6))).clamp(4, 120);
      _log(server, 'Reconnecting in ${secs}s…');
      _retry = Timer(Duration(seconds: secs), connect);
    }
  }

  /// Call when the OS gives the network back / app resumes.
  void nudge() {
    if (_want && status == ConnStatus.disconnected) {
      _retry?.cancel();
      connect();
    }
  }

  // ------------------------------------------------------------------- send

  void _send(String line) {
    // Strip CR/LF so user text can never inject extra IRC commands.
    final clean = line.replaceAll(RegExp(r'[\r\n]'), ' ');
    _sock?.add(utf8.encode('$clean\r\n'));
  }

  /// Handles normal text and slash commands for the given buffer.
  void sendInput(String bufferKey, String text) {
    final t = text.trim();
    if (t.isEmpty) return;
    final b = buffers[bufferKey] ?? server;
    if (!t.startsWith('/') || t.startsWith('//')) {
      final msg = t.startsWith('//') ? t.substring(1) : t;
      if (b.isServer) {
        _log(b, 'Join a channel or open a query first (/join #channel).',
            kind: LineKind.error);
      } else {
        _send('PRIVMSG ${b.name} :$msg');
        b.add(ChatLine(nick, msg));
      }
      notifyListeners();
      return;
    }
    final sp = t.indexOf(' ');
    final cmd = (sp < 0 ? t.substring(1) : t.substring(1, sp)).toLowerCase();
    final arg = sp < 0 ? '' : t.substring(sp + 1).trim();
    switch (cmd) {
      case 'join':
      case 'j':
        if (arg.isNotEmpty) join(arg);
        break;
      case 'part':
      case 'leave':
        {
          var chan = b.name;
          var why = arg;
          if (arg.startsWith('#') || arg.startsWith('&')) {
            final i = arg.indexOf(' ');
            chan = i < 0 ? arg : arg.substring(0, i);
            why = i < 0 ? '' : arg.substring(i + 1);
          }
          part(chan, why);
        }
        break;
      case 'close':
        closeBuffer(arg.isEmpty ? b.name : arg);
        break;
      case 'cycle':
      case 'hop':
        if (b.isChannel) {
          _send('PART ${b.name}');
          _send('JOIN ${b.name}');
        }
        break;
      case 'clear':
        b.lines.clear();
        break;
      case 'help':
      case 'commands':
        for (final l in _helpText) {
          _log(b, l);
        }
        break;
      case 'op':
      case 'deop':
      case 'voice':
      case 'devoice':
      case 'halfop':
      case 'dehalfop':
        _modeNicks(b, cmd, arg);
        break;
      case 'ban':
      case 'unban':
        if (b.isChannel && arg.isNotEmpty) {
          for (final w in arg.split(RegExp(r'\s+'))) {
            _send('MODE ${b.name} ${cmd == 'ban' ? '+b' : '-b'} ${_mask(w)}');
          }
        } else if (b.isChannel) {
          _send('MODE ${b.name} +b');
        }
        break;
      case 'kickban':
      case 'kb':
        if (b.isChannel && arg.isNotEmpty) {
          final ki = arg.indexOf(' ');
          final who = ki < 0 ? arg : arg.substring(0, ki);
          final why = ki < 0 ? '' : arg.substring(ki + 1);
          _send('MODE ${b.name} +b ${_mask(who)}');
          _send(why.isEmpty ? 'KICK ${b.name} $who' : 'KICK ${b.name} $who :$why');
        }
        break;
      case 'invite':
        if (arg.isNotEmpty) {
          final w = arg.split(RegExp(r'\s+'));
          final chan = w.length > 1 ? w[1] : (b.isChannel ? b.name : '');
          if (chan.isNotEmpty) _send('INVITE ${w[0]} $chan');
        }
        break;
      case 'names':
        _send(arg.isNotEmpty ? 'NAMES $arg' : (b.isChannel ? 'NAMES ${b.name}' : 'NAMES'));
        break;
      case 'who':
        _send(arg.isNotEmpty ? 'WHO $arg' : (b.isChannel ? 'WHO ${b.name}' : 'WHO'));
        break;
      case 'ctcp':
        {
          final w = arg.split(RegExp(r'\s+'));
          if (w.length >= 2) {
            final what = w.sublist(1).join(' ').toUpperCase();
            _send('PRIVMSG ${w[0]} :\u0001$what\u0001');
            _log(active ?? server, 'CTCP $what sent to ${w[0]}');
          }
        }
        break;
      case 'ping':
      case 'version':
      case 'time':
      case 'finger':
        if (arg.isNotEmpty && !arg.startsWith('#')) {
          final who = arg.split(' ').first;
          final extra = cmd == 'ping'
              ? ' ${DateTime.now().millisecondsSinceEpoch}'
              : '';
          _send('PRIVMSG $who :\u0001${cmd.toUpperCase()}$extra\u0001');
          _log(active ?? server, 'CTCP ${cmd.toUpperCase()} sent to $who');
        } else if (cmd != 'ping') {
          _send(cmd.toUpperCase()); // server version / time
        }
        break;
      case 'slap':
        if (!b.isServer && arg.isNotEmpty) {
          final t2 = 'slaps $arg around a bit with a large trout';
          _send('PRIVMSG ${b.name} :\u0001ACTION $t2\u0001');
          b.add(ChatLine(nick, t2, kind: LineKind.action));
        }
        break;
      case 'ignore':
        if (arg.isEmpty) {
          _log(b, ignored.isEmpty
              ? 'You are not ignoring anyone.'
              : 'Ignoring: ${ignored.join(', ')}');
        } else {
          ignored.add(_key(arg.split(' ').first));
          onIgnoreChanged?.call();
          _log(b, 'Ignoring ${arg.split(' ').first}. Use /unignore to undo.');
        }
        break;
      case 'unignore':
        ignored.remove(_key(arg.split(' ').first));
        onIgnoreChanged?.call();
        _log(b, 'No longer ignoring ${arg.split(' ').first}.');
        break;
      case 'dcc':
        {
          final w = arg.split(' ');
          if (!Plat.trayAndDcc) {
            _log(b, 'File transfers (DCC) are available in the Linux version.',
                kind: LineKind.error);
          } else if (w.length >= 3 && w[0].toLowerCase() == 'send') {
            sendFile(w[1], w.sublist(2).join(' '));
          } else {
            _log(b, 'Usage: /dcc send nick /path/to/file  (or right-click a nick > Send file)');
          }
        }
        break;
      case 'back':
        _send('AWAY');
        break;
      case 'say':
        if (!b.isServer && arg.isNotEmpty) {
          _send('PRIVMSG ${b.name} :$arg');
          b.add(ChatLine(nick, arg));
        }
        break;
      case 'msg':
      case 'query':
        final i = arg.indexOf(' ');
        if (i > 0) {
          final to = arg.substring(0, i);
          final m = arg.substring(i + 1);
          _send('PRIVMSG $to :$m');
          final q = _buffer(to);
          q.add(ChatLine(nick, m));
        } else if (arg.isNotEmpty) {
          _buffer(arg);
          setActive(_key(arg));
        }
        break;
      case 'me':
        if (!b.isServer) {
          _send('PRIVMSG ${b.name} :\u0001ACTION $arg\u0001');
          b.add(ChatLine(nick, arg, kind: LineKind.action));
        } else {
          _log(b, 'Open a channel or a private chat first, then use /me.',
              kind: LineKind.error);
        }
        break;
      case 'nick':
        if (arg.isNotEmpty) {
          _wantedNick = arg.split(' ').first;
          _send('NICK $_wantedNick');
        }
        break;
      case 'topic':
        if (b.isChannel) _send(arg.isEmpty ? 'TOPIC ${b.name}' : 'TOPIC ${b.name} :$arg');
        break;
      case 'whois':
        if (arg.isNotEmpty) _send('WHOIS $arg');
        break;
      case 'quote':
      case 'raw':
        if (arg.isNotEmpty) _send(arg);
        break;
      case 'ame':
        if (arg.isNotEmpty) {
          for (final ch in buffers.values.where((x) => x.isChannel).toList()) {
            _send('PRIVMSG ${ch.name} :\u0001ACTION $arg\u0001');
            ch.add(ChatLine(nick, arg, kind: LineKind.action));
          }
        }
        break;
      case 'amsg':
        if (arg.isNotEmpty) {
          for (final ch in buffers.values.where((x) => x.isChannel).toList()) {
            _send('PRIVMSG ${ch.name} :$arg');
            ch.add(ChatLine(nick, arg));
          }
        }
        break;
      case 'ns':
      case 'nickserv':
        _send('PRIVMSG NickServ :$arg');
        break;
      case 'cs':
      case 'chanserv':
        _send('PRIVMSG ChanServ :$arg');
        break;
      case 'ms':
      case 'memoserv':
        _send('PRIVMSG MemoServ :$arg');
        break;
      case 'os':
      case 'operserv':
        _send('PRIVMSG OperServ :$arg');
        break;
      case 'identify':
        _send('PRIVMSG NickServ :IDENTIFY $arg');
        break;
      case 'notice':
        final ni = arg.indexOf(' ');
        if (ni > 0) {
          _send('NOTICE ${arg.substring(0, ni)} :${arg.substring(ni + 1)}');
        }
        break;
      case 'away':
        _send(arg.isEmpty ? 'AWAY' : 'AWAY :$arg');
        break;
      case 'quit':
        disconnect(reason: arg.isEmpty ? 'Leaving' : arg);
        break;
      case 'mode':
        if (arg.isEmpty) {
          if (b.isChannel) _send('MODE ${b.name}');
        } else if (arg.startsWith('+') || arg.startsWith('-')) {
          if (b.isChannel) _send('MODE ${b.name} $arg');
        } else if (arg.isNotEmpty) {
          _send('MODE $arg');
        }
        break;
      case 'kick':
        if (b.isChannel && arg.isNotEmpty) {
          final ki = arg.indexOf(' ');
          final who = ki < 0 ? arg : arg.substring(0, ki);
          final why = ki < 0 ? '' : arg.substring(ki + 1);
          _send(why.isEmpty ? 'KICK ${b.name} $who' : 'KICK ${b.name} $who :$why');
        }
        break;
      default:
        // Any other command (/list, /names, /who, /invite, /ctcp …) is sent
        // to the server as it is; the reply shows in this window.
        _send(arg.isEmpty ? cmd.toUpperCase() : '${cmd.toUpperCase()} $arg');
    }
    notifyListeners();
  }

  /// Offers a file to [to] over DCC (Linux version).
  Future<void> sendFile(String to, String path) async {
    final b = buffers[_key(to)] ?? active ?? server;
    final ctcp = await Dcc.instance.offer(config.name, to, path);
    if (ctcp == null) {
      _log(b, 'File not found: $path', kind: LineKind.error);
    } else {
      _send('PRIVMSG $to :\u0001$ctcp\u0001');
      _log(b, 'Offering ${path.split('/').last} to $to… (see Transfers)');
    }
    notifyListeners();
  }

  static const _helpText = [
    'Commands (type them in the message box):',
    '/join #chan [key]   /part [#chan] [reason]   /cycle   /close',
    '/msg nick text   /query nick   /me action   /say text',
    '/nick newnick   /away [reason]   /back   /quit [reason]',
    '/whois nick   /whowas nick   /who [mask]   /names [#chan]   /list [filter]',
    '/topic [new topic]   /mode [#chan] [+modes]   /invite nick [#chan]',
    '/op /deop /voice /devoice /halfop /dehalfop nick [nick…]',
    '/kick nick [reason]   /ban nick   /unban mask   /kickban nick [reason]',
    '/ctcp nick VERSION   /ping nick   /version nick   /time nick   /finger nick',
    '/ignore nick   /unignore nick   /slap nick   /ame text   /amsg text',
    '/ns /cs /ms /os …  talk to NickServ, ChanServ, MemoServ, OperServ',
    '/identify password   /notice target text   /clear',
    '/motd /lusers /stats /links /admin /info /time /version   server information',
    '/oper name password   /kill nick reason   /wallops text   /rehash   (IRC operators)',
    '/raw LINE   send a raw IRC line.  Any other /command goes to the server as it is.',
    '/dcc send nick /path/file   send a file (Linux)   /alias name text   your own commands',
    'Tip: right-click (Mac) or press and hold (phone) a nick or a chat for a menu.',
  ];

  String _mask(String w) =>
      (w.contains('!') || w.contains('@') || w.contains('*')) ? w : '$w!*@*';

  void _modeNicks(Buffer b, String cmd, String arg) {
    if (!b.isChannel || arg.isEmpty) return;
    const letters = {
      'op': '+o',
      'deop': '-o',
      'voice': '+v',
      'devoice': '-v',
      'halfop': '+h',
      'dehalfop': '-h',
    };
    final sign = letters[cmd]![0];
    final l = letters[cmd]![1];
    final nicks = arg.split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList();
    for (var i = 0; i < nicks.length; i += 4) {
      final part = nicks.sublist(i, i + 4 > nicks.length ? nicks.length : i + 4);
      _send('MODE ${b.name} $sign${l * part.length} ${part.join(' ')}');
    }
  }

  void join(String chan) {
    final c = chan.startsWith('#') || chan.startsWith('&') ? chan : '#$chan';
    _send('JOIN $c');
  }

  /// Joins a channel and switches to it (used by the tappable /list rows).
  void joinAndOpen(String chan) {
    final k = _key(chan);
    final existing = buffers[k];
    if (existing != null && existing.isChannel) {
      setActive(k);
      return;
    }
    _openOnJoin = k;
    join(chan);
  }

  void part(String chan, [String reason = '']) {
    _send(reason.isEmpty ? 'PART $chan' : 'PART $chan :$reason');
    if (_key(chan) != '*') {
      buffers.remove(_key(chan));
      if (activeKey == _key(chan)) activeKey = '*';
      notifyListeners();
    }
  }

  void closeBuffer(String name) {
    final b = buffers[_key(name)];
    if (b == null || b.isServer) return;
    if (b.isChannel) _send('PART ${b.name}');
    buffers.remove(_key(name));
    if (activeKey == _key(name)) activeKey = '*';
    notifyListeners();
  }

  void _identify() {
    final pw = nickPassword;
    if (pw == null || pw.isEmpty) return;
    _send('PRIVMSG NickServ :IDENTIFY $pw'); // never shown on screen
    _log(server, 'Identifying with NickServ…');
  }

  void info(String text) {
    _log(server, text);
    notifyListeners();
  }

  // --------------------------------------------------------------- receive

  void _log(Buffer b, String text, {LineKind kind = LineKind.info}) {
    b.add(ChatLine('*', text, kind: kind));
  }

  bool _mentions(String text) {
    final re = RegExp('(^|[^A-Za-z0-9_\\[\\]\\\\`^{}|-])${RegExp.escape(nick)}(\$|[^A-Za-z0-9_\\[\\]\\\\`^{}|-])',
        caseSensitive: false);
    return re.hasMatch(text);
  }

  void _onLine(String raw) {
    _lastRx = DateTime.now();
    final m = IrcMessage.parse(raw);
    if (m == null) return;
    final p = m.params;
    switch (m.command) {
      case 'PING':
        _send('PONG :${m.last}');
        return;
      case '001':
        _registered = true;
        _attempt = 0;
        status = ConnStatus.connected;
        if (p.isNotEmpty) nick = p.first;
        _log(server, m.last);
        final pw = nickPassword;
        if (pw != null && pw.isNotEmpty) {
          if (_key(nick) != _key(_wantedNick)) {
            // Our nick is still held by the old (dropped) connection.
            _send('PRIVMSG NickServ :GHOST $_wantedNick $pw');
            _log(server, 'Nick was in use – asking NickServ to free it…');
            Timer(const Duration(seconds: 2), () {
              if (status == ConnStatus.connected) _send('NICK $_wantedNick');
            });
          } else {
            _identify();
          }
        }
        for (final c in config.perform) {
          final cmd = c.replaceAll(r'$me', nick).trim();
          if (cmd.isEmpty) continue;
          if (cmd.startsWith('/')) {
            sendInput('*', cmd);
          } else {
            _send(cmd);
          }
        }
        for (final c in config.autoJoin) {
          join(c);
        }
        break;
      case 'CAP':
        _onCap(p);
        break;
      case 'AUTHENTICATE':
        if (m.last == '+') {
          final user = config.saslUser;
          final blob = base64.encode(utf8.encode('$user\u0000$user\u0000${saslPass ?? ''}'));
          for (var i = 0; i < blob.length; i += 400) {
            _send('AUTHENTICATE ${blob.substring(i, i + 400 > blob.length ? blob.length : i + 400)}');
          }
          if (blob.length % 400 == 0) _send('AUTHENTICATE +');
        }
        break;
      case '900':
      case '903':
        if (m.command == '903') {
          _log(server, 'Logged in to your account (SASL).');
          _send('CAP END');
        }
        break;
      case '902':
      case '904':
      case '905':
      case '906':
        _log(server, 'SASL login failed: ${m.last}', kind: LineKind.error);
        _send('CAP END');
        break;
      case '433': // nick in use
        if (!_registered) {
          nick = '${nick}_';
          _send('NICK $nick');
        }
        _log(server, m.last, kind: LineKind.error);
        break;
      case '332': // topic
        if (p.length >= 3) _buffer(p[1]).topic = p[2];
        break;
      case '353': // names
        if (p.length >= 4 && !buffers.containsKey(_key(p[2]))) {
          _log(active ?? server, 'Users in ${p[2]}: ${p[3]}');
        } else if (p.length >= 4) {
          final b = _buffer(p[2]);
          for (final n in p[3].split(' ')) {
            if (n.isEmpty) continue;
            var i = 0;
            while (i < n.length && '~&@%+'.contains(n[i])) {
              i++;
            }
            b.users[n.substring(i)] = n.substring(0, i);
          }
        }
        break;
      case 'JOIN':
        final chan = m.last;
        final b = _buffer(chan);
        if (_key(m.nick) == _key(nick)) {
          b.users.clear();
          b.add(ChatLine('*', 'You joined $chan', kind: LineKind.join));
          activeKey ??= _key(chan);
          if (activeKey == '*') activeKey = _key(chan);
          if (_openOnJoin == _key(chan)) {
            activeKey = _key(chan);
            _openOnJoin = null;
          }
        } else {
          b.users[m.nick] = '';
          b.add(ChatLine('*', '${m.nick} joined', kind: LineKind.join));
        }
        break;
      case 'PART':
        final b = buffers[_key(p.first)];
        if (b != null) {
          b.users.remove(m.nick);
          b.add(ChatLine('*', '${m.nick} left', kind: LineKind.part));
        }
        break;
      case 'KICK':
        if (p.length >= 2) {
          final b = buffers[_key(p[0])];
          b?.users.remove(p[1]);
          final why = p.length > 2 ? ' (${p[2]})' : '';
          b?.add(ChatLine(
              '*',
              _key(p[1]) == _key(nick)
                  ? 'You were kicked from ${p[0]} by ${m.nick}$why. Type /join ${p[0]} to go back.'
                  : '${p[1]} was kicked by ${m.nick}$why',
              kind: _key(p[1]) == _key(nick) ? LineKind.error : LineKind.part));
        }
        break;
      case 'QUIT':
        for (final b in buffers.values) {
          if (b.users.remove(m.nick) != null) {
            b.add(ChatLine('*', '${m.nick} quit', kind: LineKind.part));
          }
        }
        break;
      case 'NICK':
        final newNick = m.last;
        for (final b in buffers.values) {
          final pre = b.users.remove(m.nick);
          if (pre != null) {
            b.users[newNick] = pre;
            b.add(ChatLine('*', '${m.nick} is now $newNick', kind: LineKind.info));
          }
        }
        if (_key(m.nick) == _key(nick)) {
          nick = newNick;
          if (_key(newNick) == _key(_wantedNick)) _identify();
        }
        break;
      case 'PRIVMSG':
      case 'NOTICE':
        _onChat(m);
        break;
      case 'TOPIC':
        if (p.length >= 2) {
          final tb = _buffer(p[0]);
          tb.topic = p[1];
          tb.add(ChatLine('*', '${m.nick} changed the topic to: ${p[1]}',
              kind: LineKind.info));
        }
        break;
      case 'INVITE':
        if (p.length >= 2) {
          _log(active ?? server,
              '${m.nick} invites you to ${p[1]}  (type /join ${p[1]})');
        }
        break;
      case 'WALLOPS':
        _log(server, 'Wallops from ${m.nick}: ${m.last}');
        break;
      case 'KILL':
        _log(server, 'You were killed: ${m.last}', kind: LineKind.error);
        break;
      case 'ERROR':
        _log(server, m.last, kind: LineKind.error);
        break;
      case 'MODE':
        if (p.isNotEmpty) {
          final target = buffers[_key(p.first)];
          if (target != null) {
            target.add(ChatLine('*', '${m.nick} sets mode ${p.sublist(1).join(' ')}',
                kind: LineKind.info));
            // Refresh the user list so @ and + marks stay correct.
            if (target.isChannel && p.length > 2) _send('NAMES ${target.name}');
          }
        }
        break;
      default:
        if (RegExp(r'^\d{3}$').hasMatch(m.command) && p.length > 1) {
          final code = int.parse(m.command);
          if (code == 329 || code == 333 || code == 366 || code == 321) break;
          if (code == 322 && p.length >= 3) {
            // One row of /list: shown as a tappable line.
            final users = p[2];
            final topic = p.length > 3 ? p[3] : '';
            (active ?? server).add(ChatLine('*', '($users)  $topic', joinChannel: p[1]));
            break;
          }
          if (code == 323) {
            (active ?? server).add(ChatLine(
                '*', 'End of list. Tap a channel to join it.',
                kind: LineKind.info));
            break;
          }
          // Replies to /whois, /list, /who … appear in the window you are in;
          // start-up chatter stays in the Server window.
          const quiet = {2, 3, 4, 5, 250, 251, 252, 253, 254, 255, 265, 266, 372, 375, 376};
          final dest = quiet.contains(code) ? server : (active ?? server);
          _log(dest, p.sublist(1).join(' '),
              kind: code >= 400 ? LineKind.error : LineKind.info);
        }
    }
    notifyListeners();
  }

  void _onChat(IrcMessage m) {
    if (m.params.length < 2) return;
    final target = m.params[0];
    var text = m.params[1];
    final isNotice = m.command == 'NOTICE';
    final toMe = _key(target) == _key(nick);
    final fromServer = !(m.prefix ?? '').contains('!');

    // CTCP
    var kind = isNotice ? LineKind.notice : LineKind.message;
    if (text.startsWith('\u0001') && text.endsWith('\u0001') && text.length > 1) {
      final inner = text.substring(1, text.length - 1);
      if (inner.startsWith('ACTION ')) {
        text = inner.substring(7);
        kind = LineKind.action;
      } else {
        if (_key(m.nick) != '' && ignored.contains(_key(m.nick))) return;
        final sp = inner.indexOf(' ');
        final type = (sp < 0 ? inner : inner.substring(0, sp)).toUpperCase();
        final rest = sp < 0 ? '' : inner.substring(sp + 1);
        if (isNotice) {
          // A reply to a CTCP we sent (/ping, /version, /time…).
          var shown = rest;
          if (type == 'PING') {
            final sent = int.tryParse(rest);
            if (sent != null) {
              final ms = DateTime.now().millisecondsSinceEpoch - sent;
              shown = '${(ms / 1000).toStringAsFixed(2)} seconds';
            }
          }
          _log(active ?? server, 'CTCP $type reply from ${m.nick}: $shown');
        } else {
          switch (type) {
            case 'VERSION':
              _send('NOTICE ${m.nick} :\u0001VERSION ${Plat.clientName} 1.1 – https://irczone.org\u0001');
              break;
            case 'PING':
              _send('NOTICE ${m.nick} :\u0001PING $rest\u0001');
              break;
            case 'TIME':
              _send('NOTICE ${m.nick} :\u0001TIME ${DateTime.now()}\u0001');
              break;
            case 'CLIENTINFO':
              _send('NOTICE ${m.nick} :\u0001CLIENTINFO ACTION PING TIME VERSION${Plat.trayAndDcc ? ' DCC' : ''}\u0001');
              break;
            case 'DCC':
              if (Plat.trayAndDcc && toMe) {
                final t = Dcc.instance.parseOffer(config.name, m.nick, inner);
                if (t != null) {
                  final qb = _buffer(m.nick);
                  final what = t.size > 0 ? ' (${humanSize(t.size)})' : '';
                  final line = ChatLine(
                      '*',
                      t.status == DccStatus.failed
                          ? '${m.nick} wants to send you ${t.fileName}$what, but: ${t.error}'
                          : '${m.nick} wants to send you ${t.fileName}$what.',
                      kind: LineKind.info,
                      mention: t.status == DccStatus.offered,
                      dccOffer: t.status == DccStatus.offered ? t.id : null);
                  qb.add(line);
                  if (activeKey != _key(qb.name)) {
                    qb.unread++;
                    qb.mentioned = true;
                  }
                  onMention?.call(this, qb, line);
                }
              }
              return;
          }
          _log(server, 'CTCP $type request from ${m.nick}');
        }
        return;
      }
    }
    if (m.nick.isNotEmpty && ignored.contains(_key(m.nick))) return;

    final Buffer b;
    if (fromServer || (isNotice && toMe && m.nick.isEmpty)) {
      b = server;
    } else if (toMe) {
      b = isNotice && !buffers.containsKey(_key(m.nick)) ? server : _buffer(m.nick);
    } else {
      b = _buffer(target);
    }

    final mention = !isNotice && m.nick.isNotEmpty && (toMe || _mentions(text));
    final line = ChatLine(m.nick.isEmpty ? m.prefix ?? '*' : m.nick, text,
        kind: kind, mention: mention);
    b.add(line);
    if (activeKey != _key(b.name)) {
      b.unread++;
      if (mention) b.mentioned = true;
    }
    if (mention) onMention?.call(this, b, line);
  }

  void _onCap(List<String> p) {
    if (p.length < 2) return;
    final sub = p[1].toUpperCase();
    switch (sub) {
      case 'LS':
        _caps.addAll(p.last.split(' ').map((c) => c.split('=').first));
        final more = p.length >= 4 && p[2] == '*';
        if (more) return;
        if (_sasl && _caps.contains('sasl')) {
          _send('CAP REQ :sasl');
        } else {
          if (_sasl) _log(server, 'This server does not support SASL.', kind: LineKind.error);
          _send('CAP END');
        }
        break;
      case 'ACK':
        if (p.last.split(' ').contains('sasl')) {
          _send('AUTHENTICATE PLAIN');
        } else {
          _send('CAP END');
        }
        break;
      case 'NAK':
        _send('CAP END');
        break;
    }
  }

  @override
  void dispose() {
    _want = false;
    _retry?.cancel();
    _teardown();
    super.dispose();
  }
}
