import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../irc/dcc.dart';
import '../irc/format.dart';
import '../irc/irc_connection.dart';
import '../models.dart';
import '../nav.dart';
import '../platform.dart';
import '../services/background.dart';
import '../services/chat_log.dart';
import '../services/desktop.dart';
import '../services/notifier.dart';
import '../services/previews.dart';
import '../services/purchase_service.dart';
import '../theme.dart';

class AppState extends ChangeNotifier with WidgetsBindingObserver {
  final PurchaseService purchases;
  AppState(this.purchases) {
    purchases.addListener(_onPurchaseChange);
    WidgetsBinding.instance.addObserver(this);
  }

  late SharedPreferences _prefs;
  static const _secure = FlutterSecureStorage();
  bool ready = false;
  bool inForeground = true;

  String nick = '';
  String nickPassword = '';
  List<String> channels = ['#IRCzone'];
  bool keepConnected = true;
  bool autoConnect = true;
  List<NetworkConfig> networks = [irczoneNetwork];
  final Map<String, IrcConnection> connections = {};
  String activeNetworkId = irczoneNetwork.id;

  // ---- desktop settings (all platforms can use them; defaults suit each)
  String themeId = 'dark';
  bool closeToTray = true;
  bool logging = false;
  bool notifications = true;
  bool rememberPassword = false;
  bool previews = true;

  /// Your own commands: /hi -> "/me waves hello to $1". $1 $2 … $* $me $chan.
  Map<String, String> aliases = {};

  /// Ignored nicks, shared by all networks and saved.
  final Set<String> ignored = {};

  /// Set when a free user tries to reach another network; the UI shows the
  /// upgrade sheet when this is true.
  bool upgradeRequested = false;

  bool get premium => purchases.unlocked;
  bool loggedIn = false;

  /// Message shown on the first page, e.g. after the connection was lost.
  String? loginNotice;

  void _connectionLost(String reason) {
    if (!loggedIn) return;
    final r = reason.toLowerCase();
    final phoneClosed = r.contains('bad file descriptor') ||
        r.contains('software caused connection abort') ||
        r.contains('connection closed') ||
        r.contains('connection reset') ||
        r.contains('broken pipe') ||
        r.contains('ping timeout');
    loginNotice = phoneClosed
        ? 'You were disconnected from IRCzone. The phone closes connections '
            'when an app is in the background, or the network dropped. '
            'Please log in again.'
        : 'Could not connect: $reason. Please log in again.';
    signOut();
  }

  bool get hasNick => loggedIn;
  IrcConnection? get active => connections[activeNetworkId];

  Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
    nick = _prefs.getString('nick') ?? '';
    channels = _prefs.getStringList('channels') ?? ['#IRCzone'];
    keepConnected = _prefs.getBool('keepConnected') ?? true;
    autoConnect = _prefs.getBool('autoConnect') ?? true;

    // Appearance and desktop options.
    themeId = _prefs.getString('theme') ?? 'dark';
    Ui.p = paletteById(themeId);
    Ui.fontSize = _prefs.getDouble('fontSize') ?? 15;
    Ui.mono = _prefs.getBool('mono') ?? false;
    Ui.timestamps = _prefs.getBool('timestamps') ?? true;
    Ui.timeBeforeNick = _prefs.getBool('timeBeforeNick') ?? false;
    Ui.showJoinsParts = _prefs.getBool('showJoinsParts') ?? true;
    closeToTray = _prefs.getBool('closeToTray') ?? true;
    logging = _prefs.getBool('logging') ?? Plat.linux;
    notifications = _prefs.getBool('notifications') ?? true;
    rememberPassword = _prefs.getBool('rememberPassword') ?? false;
    previews = _prefs.getBool('previews') ?? true;
    Previews.enabled = previews;
    Dcc.instance.publicIp = _prefs.getString('dccPublicIp') ?? '';
    final a = _prefs.getString('aliases');
    if (a != null) {
      aliases = Map<String, String>.from(jsonDecode(a) as Map);
    }
    ignored.addAll(_prefs.getStringList('ignored') ?? const []);

    ChatLog.enabled = logging;
    await ChatLog.init();
    Buffer.onAdd = (b, l) => ChatLog.write(b.network, b.name, l);
    Notifier.enabled = notifications;
    Notifier.onOpen = _openFromNotification;
    Desktop.instance.closeToTray = closeToTray;
    Desktop.instance.onQuit = () async {
      for (final c in connections.values) {
        c.disconnect(reason: 'IRCzone for Linux – irczone.org');
      }
      await ChatLog.flushAll();
      await Future<void>.delayed(const Duration(milliseconds: 300));
    };

    // Only restore extra networks if the purchase is verified (always on Linux).
    await purchases.init();
    final raw = _prefs.getString('networks');
    final savedIrczone = _prefs.getString('irczoneNetwork');
    var base = irczoneNetwork;
    if (savedIrczone != null) {
      try {
        final j = NetworkConfig.fromJson(
            jsonDecode(savedIrczone) as Map<String, dynamic>);
        base = irczoneNetwork.copyWith(
            nick: j.nick,
            saslUser: j.saslUser,
            hasServerPass: j.hasServerPass,
            perform: j.perform);
      } catch (_) {}
    }
    networks = [base.copyWith(autoJoin: channels.isEmpty ? ['#IRCzone'] : channels)];
    if (raw != null) {
      final saved = (jsonDecode(raw) as List)
          .map((e) => NetworkConfig.fromJson(e as Map<String, dynamic>))
          .where((n) => n.id != irczoneNetwork.id);
      if (premium) networks.addAll(saved);
    }

    if (rememberPassword) {
      nickPassword = await _readSecret('nickPassword') ?? '';
    }
    ready = true;
    notifyListeners();

    // Desktop: if you were signed in last time, connect straight away.
    if (Plat.linux &&
        autoConnect &&
        nick.isNotEmpty &&
        (_prefs.getBool('signedIn') ?? false)) {
      await login(nick, channels, nickPassword, remember: rememberPassword);
    }
  }

  void _onPurchaseChange() => notifyListeners();

  // ------------------------------------------------------- secure storage

  Future<String?> _readSecret(String key) async {
    try {
      return await _secure.read(key: key);
    } catch (_) {
      return null; // no keyring available
    }
  }

  Future<bool> _writeSecret(String key, String? value) async {
    try {
      if (value == null || value.isEmpty) {
        await _secure.delete(key: key);
      } else {
        await _secure.write(key: key, value: value);
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  // ------------------------------------------------------- login / logout

  /// Called by the Start button on the first screen.
  Future<void> login(String n, List<String> chans, String password,
      {bool remember = false}) async {
    nick = n.trim();
    channels = chans.isEmpty ? ['#IRCzone'] : chans;
    nickPassword = password;
    loginNotice = null;
    loggedIn = true;
    await _prefs.setString('nick', nick);
    await _prefs.setStringList('channels', channels);
    await _prefs.setBool('signedIn', true);
    // Mobile: the password is kept in memory only. Desktop: optionally saved
    // in the system keyring (GNOME Keyring / KWallet), never in a plain file.
    if (Plat.linux) {
      rememberPassword = remember && password.isNotEmpty;
      await _prefs.setBool('rememberPassword', rememberPassword);
      await _writeSecret('nickPassword', rememberPassword ? password : null);
    }
    networks[0] = networks[0].copyWith(autoJoin: channels);
    for (final c in connections.values) {
      c.dispose();
    }
    connections.clear();
    activeNetworkId = irczoneNetwork.id;
    for (final net in networks) {
      await _ensureConnection(net);
    }
    notifyListeners();
    await startAll();
  }

  /// Disconnects everything and returns to the first screen so the user can
  /// pick another nick. Channels stay pre-filled; nick and password are cleared.
  Future<void> signOut() async {
    for (final c in connections.values) {
      c.disconnect(reason: 'Signed out');
      c.dispose();
    }
    connections.clear();
    loggedIn = false;
    nickPassword = '';
    await _prefs.setBool('signedIn', false);
    navKey.currentState?.popUntil((r) => r.isFirst);
    notifyListeners();
    await BackgroundService.stop();
  }

  Future<void> setAutoConnect(bool v) async {
    autoConnect = v;
    await _prefs.setBool('autoConnect', v);
    notifyListeners();
  }

  bool get anyConnected =>
      connections.values.any((c) => c.status != ConnStatus.disconnected);

  Future<void> disconnectAll() async {
    for (final c in connections.values) {
      c.disconnect();
    }
    await BackgroundService.stop();
    notifyListeners();
  }

  Future<void> setKeepConnected(bool v) async {
    keepConnected = v;
    await _prefs.setBool('keepConnected', v);
    if (v && connections.isNotEmpty) {
      await BackgroundService.start();
    } else if (!v) {
      await BackgroundService.stop();
    }
    notifyListeners();
  }

  Future<void> startAll() async {
    for (final n in networks) {
      (await _ensureConnection(n)).connect();
    }
    if (keepConnected) await BackgroundService.start();
    notifyListeners();
  }

  Future<IrcConnection> _ensureConnection(NetworkConfig n) async {
    final existing = connections[n.id];
    if (existing != null) return existing;
    final isIrczone = n.id == irczoneNetwork.id;
    final saslPass =
        n.saslUser.isNotEmpty ? await _readSecret('sasl:${n.id}') : null;
    final serverPass = n.hasServerPass ? await _readSecret('pass:${n.id}') : null;
    final c = IrcConnection(n, n.nick.isNotEmpty ? n.nick : nick, 'IRCzone user',
        onMention: _mention,
        // Phones: a dropped IRCzone connection returns to the first screen.
        // Desktop: it simply reconnects by itself.
        onLost: isIrczone && Plat.mobile ? _connectionLost : null,
        // The nick password is only ever sent to the built-in IRCzone network.
        nickPassword: isIrczone && n.saslUser.isEmpty ? nickPassword : null,
        saslPass: saslPass,
        serverPass: serverPass,
        ignored: ignored,
        onIgnoreChanged: _saveIgnored);
    c.activeKey = '*';
    c.addListener(_onConnChange);
    connections[n.id] = c;
    return c;
  }

  void _onConnChange() {
    notifyListeners();
    if (Plat.trayAndDcc) {
      var unread = 0;
      for (final c in connections.values) {
        for (final b in c.buffers.values) {
          if (b.mentioned) unread += b.unread;
        }
      }
      Desktop.instance.setUnread(unread);
    }
  }

  Future<void> _saveIgnored() =>
      _prefs.setStringList('ignored', ignored.toList()..sort());

  /// Visible alert inside the app when someone writes to you in a chat
  /// other than the one you are looking at.
  void _showBanner(IrcConnection c, Buffer b, ChatLine line) {
    if (Plat.mobile) HapticFeedback.mediumImpact();
    final where = b.isChannel ? ' in ${b.name}' : ' (private)';
    messengerKey.currentState
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        behavior: SnackBarBehavior.floating,
        backgroundColor: AppColors.navy,
        duration: const Duration(seconds: 8),
        content: Text('${line.from}$where: ${stripFormatting(line.text)}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white)),
        action: SnackBarAction(
          label: 'OPEN',
          textColor: Colors.white,
          onPressed: () => openChat(c.config.id, b.name),
        ),
      ));
  }

  void openChat(String networkId, String chat) {
    final c = connections[networkId];
    if (c == null) return;
    selectNetwork(networkId);
    c.setActive(chat.toLowerCase());
  }

  void _openFromNotification(String payload) {
    final i = payload.indexOf('\n');
    if (i < 0) return;
    openChat(payload.substring(0, i), payload.substring(i + 1));
    Desktop.instance.showWindow();
  }

  void _mention(IrcConnection c, Buffer b, ChatLine line) {
    final viewing = inForeground &&
        activeNetworkId == c.config.id &&
        c.activeKey == b.name.toLowerCase();
    if (viewing) return;
    if (inForeground) _showBanner(c, b, line);
    Notifier.mention(c.config.name, b.name, line.from, line.text,
        isPrivate: !b.isChannel, payload: '${c.config.id}\n${b.name}');
  }

  // ------------------------------------------------------------- settings

  Future<void> setTheme(String id) async {
    themeId = id;
    Ui.p = paletteById(id);
    await _prefs.setString('theme', id);
    notifyListeners();
  }

  Future<void> setFontSize(double v) async {
    Ui.fontSize = v;
    await _prefs.setDouble('fontSize', v);
    notifyListeners();
  }

  Future<void> setMono(bool v) async {
    Ui.mono = v;
    await _prefs.setBool('mono', v);
    notifyListeners();
  }

  Future<void> setTimestamps(bool v) async {
    Ui.timestamps = v;
    await _prefs.setBool('timestamps', v);
    notifyListeners();
  }

  Future<void> setTimeBeforeNick(bool v) async {
    Ui.timeBeforeNick = v;
    await _prefs.setBool('timeBeforeNick', v);
    notifyListeners();
  }

  Future<void> setShowJoinsParts(bool v) async {
    Ui.showJoinsParts = v;
    await _prefs.setBool('showJoinsParts', v);
    notifyListeners();
  }

  Future<void> setPreviews(bool v) async {
    previews = v;
    Previews.enabled = v;
    await _prefs.setBool('previews', v);
    notifyListeners();
  }

  Future<void> setCloseToTray(bool v) async {
    closeToTray = v;
    Desktop.instance.closeToTray = v;
    await _prefs.setBool('closeToTray', v);
    notifyListeners();
  }

  Future<void> setLogging(bool v) async {
    logging = v;
    ChatLog.enabled = v;
    await _prefs.setBool('logging', v);
    notifyListeners();
  }

  Future<void> setNotifications(bool v) async {
    notifications = v;
    Notifier.enabled = v;
    await _prefs.setBool('notifications', v);
    notifyListeners();
  }

  Future<void> setDccPublicIp(String v) async {
    Dcc.instance.publicIp = v.trim();
    await _prefs.setString('dccPublicIp', v.trim());
    notifyListeners();
  }

  Future<void> setAlias(String name, String expansion) async {
    final n = name.toLowerCase().replaceAll('/', '').trim();
    if (n.isEmpty) return;
    if (expansion.trim().isEmpty) {
      aliases.remove(n);
    } else {
      aliases[n] = expansion.trim();
    }
    await _prefs.setString('aliases', jsonEncode(aliases));
    notifyListeners();
  }

  Future<void> unignore(String who) async {
    ignored.remove(who.toLowerCase());
    await _saveIgnored();
    notifyListeners();
  }

  // ------------------------------------------------------------- networks

  /// Returns false (and asks the UI to show the upgrade sheet) for free users.
  bool requestAddNetwork() {
    if (premium) return true;
    upgradeRequested = true;
    notifyListeners();
    return false;
  }

  void clearUpgradeRequest() {
    upgradeRequested = false;
  }

  Future<bool> addNetwork(String name, String host, int port, bool tls,
      List<String> autoJoin,
      {String nick = '',
      String saslUser = '',
      String saslPass = '',
      String serverPass = '',
      List<String> perform = const [],
      bool allowBadCert = false}) async {
    if (!requestAddNetwork()) return false;
    final id = '${host.toLowerCase()}:$port';
    if (networks.any((n) => n.id == id)) {
      selectNetwork(id);
      return true;
    }
    await _writeSecret('sasl:$id', saslUser.isEmpty ? null : saslPass);
    await _writeSecret('pass:$id', serverPass.isEmpty ? null : serverPass);
    final cfg = NetworkConfig(
        id: id,
        name: name,
        host: host,
        port: port,
        tls: tls,
        autoJoin: autoJoin,
        nick: nick,
        saslUser: saslUser,
        hasServerPass: serverPass.isNotEmpty,
        perform: perform,
        allowBadCert: allowBadCert);
    networks.add(cfg);
    await _saveNetworks();
    if (loggedIn) (await _ensureConnection(cfg)).connect();
    activeNetworkId = id;
    notifyListeners();
    return true;
  }

  /// Saves changes to a network and reconnects it. Passwords: null = keep,
  /// empty = remove.
  Future<void> updateNetwork(NetworkConfig cfg,
      {String? saslPass, String? serverPass}) async {
    if (saslPass != null) {
      await _writeSecret('sasl:${cfg.id}', saslPass.isEmpty ? null : saslPass);
    }
    var updated = cfg;
    if (serverPass != null) {
      await _writeSecret('pass:${cfg.id}', serverPass.isEmpty ? null : serverPass);
      updated = cfg.copyWith(hasServerPass: serverPass.isNotEmpty);
    }
    final i = networks.indexWhere((n) => n.id == cfg.id);
    if (i < 0) return;
    networks[i] = updated;
    if (updated.id == irczoneNetwork.id) {
      channels = updated.autoJoin;
      await _prefs.setStringList('channels', channels);
      await _prefs.setString('irczoneNetwork', jsonEncode(updated.toJson()));
    }
    await _saveNetworks();
    final old = connections.remove(cfg.id);
    if (old != null) {
      old.disconnect(reason: 'Reconnecting');
      old.dispose();
      if (loggedIn) (await _ensureConnection(updated)).connect();
    }
    notifyListeners();
  }

  /// Disconnects one network but keeps it in the list.
  void disconnectNetwork(String id) {
    connections[id]?.disconnect();
    notifyListeners();
  }

  /// Connects (or reconnects) one network.
  Future<void> connectNetwork(String id) async {
    final i = networks.indexWhere((n) => n.id == id);
    if (i < 0) return;
    (await _ensureConnection(networks[i])).connect();
    notifyListeners();
  }

  Future<void> removeNetwork(String id) async {
    if (id == irczoneNetwork.id) return;
    final c = connections.remove(id);
    c?.disconnect();
    c?.dispose();
    networks.removeWhere((n) => n.id == id);
    if (activeNetworkId == id) activeNetworkId = irczoneNetwork.id;
    await _writeSecret('sasl:$id', null);
    await _writeSecret('pass:$id', null);
    await _saveNetworks();
    notifyListeners();
  }

  Future<void> _saveNetworks() => _prefs.setString(
      'networks',
      jsonEncode(networks
          .where((n) => !n.locked)
          .map((n) => n.toJson())
          .toList()));

  void selectNetwork(String id) {
    activeNetworkId = id;
    notifyListeners();
  }

  // ----------------------------------------------------------------- input

  /// Replaces $1 $2 … $* $me $chan in an alias.
  String _expandAlias(String body, List<String> args, IrcConnection c) {
    var out = body
        .replaceAll(r'$me', c.nick)
        .replaceAll(r'$chan', c.active?.name ?? '')
        .replaceAll(r'$*', args.join(' '));
    for (var i = 9; i >= 1; i--) {
      out = out.replaceAll('\$$i', i <= args.length ? args[i - 1] : '');
    }
    return out;
  }

  /// Handle user input: aliases, /alias, /server, then the connection.
  void handleInput(String text) {
    final c = active;
    if (c == null) return;
    var t = text.trim();
    if (t.isEmpty) return;
    final lower = t.toLowerCase();

    if (lower == '/alias' || lower.startsWith('/alias ')) {
      final rest = t.length > 6 ? t.substring(7).trim() : '';
      if (rest.isEmpty) {
        c.info(aliases.isEmpty
            ? 'No aliases yet. Example: /alias hi /me waves hello to \$1'
            : 'Aliases: ${aliases.entries.map((e) => '/${e.key} = ${e.value}').join('   ')}');
      } else {
        final sp = rest.indexOf(' ');
        final name = sp < 0 ? rest : rest.substring(0, sp);
        final body = sp < 0 ? '' : rest.substring(sp + 1);
        setAlias(name, body);
        c.info(body.isEmpty
            ? 'Alias /${name.replaceAll('/', '')} removed.'
            : 'Alias /${name.replaceAll('/', '')} saved.');
      }
      return;
    }

    if (lower.startsWith('/server') || lower.startsWith('/connect')) {
      if (!requestAddNetwork()) return;
      final w = t.split(RegExp(r'\s+'));
      if (w.length >= 2) {
        var host = w[1];
        var port = 6697;
        var tls = true;
        if (w.length >= 3) {
          final pRaw = w[2];
          tls = pRaw.startsWith('+') || pRaw == '6697';
          port = int.tryParse(pRaw.replaceAll('+', '')) ?? 6697;
          if (!pRaw.startsWith('+') && port != 6697) tls = false;
        }
        if (host.contains(':')) {
          final parts = host.split(':');
          host = parts[0];
          port = int.tryParse(parts[1].replaceAll('+', '')) ?? port;
        }
        addNetwork(host, host, port, tls, const []);
      } else {
        c.info('Usage: /server irc.example.org [+6697]   or use Networks → Add network.');
      }
      return;
    }

    // Aliases: /name args…
    if (t.startsWith('/') && !t.startsWith('//')) {
      final sp = t.indexOf(' ');
      final name = (sp < 0 ? t.substring(1) : t.substring(1, sp)).toLowerCase();
      final body = aliases[name];
      if (body != null) {
        final args = sp < 0
            ? <String>[]
            : t.substring(sp + 1).trim().split(RegExp(r'\s+'));
        for (final part in _expandAlias(body, args, c).split('|')) {
          final cmd = part.trim();
          if (cmd.isNotEmpty) c.sendInput(c.activeKey ?? '*', cmd);
        }
        return;
      }
    }
    c.sendInput(c.activeKey ?? '*', t);
  }

  // --------------------------------------------------------- app lifecycle

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    inForeground = state == AppLifecycleState.resumed;
    if (inForeground) {
      for (final c in connections.values) {
        c.nudge();
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    purchases.removeListener(_onPurchaseChange);
    for (final c in connections.values) {
      c.dispose();
    }
    super.dispose();
  }
}
