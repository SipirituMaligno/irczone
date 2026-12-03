import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../irc/dcc.dart';
import '../irc/format.dart';
import '../irc/irc_connection.dart';
import '../models.dart';
import '../nav.dart';
import '../platform.dart';
import '../state/app_state.dart';
import '../services/previews.dart';
import '../theme.dart';
import 'desktop_screens.dart';
import 'emoji.dart';
import 'settings_screens.dart';
import 'upgrade_sheet.dart';

/// Colours from the IRCzone logo.
const kLogoNavy = Color(0xFF020181);
const kLogoBlue = Color(0xFF0000FD);

/// Width of the channels column and the users column (the same on purpose).
const double kSideColumn = 260;

/// The blue separator lines, same colour as the message box border:
/// thick, with rounded ends and a soft glow.
Widget _blueLine({bool vertical = false}) => Container(
      width: vertical ? 12 : null,
      height: vertical ? null : 12,
      alignment: Alignment.center,
      child: Container(
        width: vertical ? 5 : null,
        height: vertical ? null : 5,
        margin: vertical
            ? const EdgeInsets.symmetric(vertical: 10)
            : const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: AppColors.accent,
          borderRadius: BorderRadius.circular(5),
          boxShadow: [
            BoxShadow(color: AppColors.accent.withAlpha(90), blurRadius: 6),
          ],
        ),
      ),
    );

/// One entry of a right-click / press-and-hold menu.
class _Item {
  final String label;
  final IconData icon;
  final VoidCallback run;
  _Item(this.label, this.icon, this.run);
}

/// Shows a menu next to the pointer (right-click on desktop, press and hold
/// on iPhone and iPad).
Future<void> _showMenu(BuildContext context, Offset at, List<_Item?> items) async {
  final box = Overlay.of(context).context.findRenderObject() as RenderBox;
  final i = await showMenu<int>(
    context: context,
    color: AppColors.panel,
    position: RelativeRect.fromRect(
        Rect.fromLTWH(at.dx, at.dy, 1, 1), Offset.zero & box.size),
    items: [
      for (var n = 0; n < items.length; n++)
        if (items[n] == null)
          const PopupMenuDivider(height: 1)
        else
          PopupMenuItem<int>(
            value: n,
            height: 40,
            child: Row(children: [
              Icon(items[n]!.icon, size: 18, color: AppColors.brandLight),
              const SizedBox(width: 12),
              Text(items[n]!.label),
            ]),
          ),
    ],
  );
  if (i != null) items[i]!.run();
}

Future<void> openLink(String url) async {
  final uri = Uri.tryParse(url);
  if (uri == null) return;
  try {
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (_) {}
}

/// Asks for a file and offers it to [nick] over DCC (Linux).
Future<void> sendFileTo(BuildContext context, IrcConnection c, String nick) async {
  final f = await openFile();
  if (f == null) return;
  await c.sendFile(nick, f.path);
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  final _scaffold = GlobalKey<ScaffoldState>();
  final _focus = FocusNode();
  final _find = TextEditingController();
  bool _finding = false;
  String? _lastChat;
  int _lastLineCount = 0;

  // Input history (Up / Down) and Tab completion.
  final List<String> _history = [];
  int _histPos = -1;
  String _tabPrefix = '';
  int _tabStart = 0;
  int _tabEnd = 0;
  List<String> _tabMatches = [];
  int _tabIndex = 0;

  // "Jump to the newest message" button.
  bool _wasBottom = true;
  int _newBelow = 0;

  @override
  void initState() {
    super.initState();
    _focus.onKeyEvent = _onKey;
    _scroll.addListener(_onScroll);
  }

  void _onScroll() {
    final bottom = _atBottom;
    if (bottom != _wasBottom) {
      setState(() {
        _wasBottom = bottom;
        if (bottom) _newBelow = 0;
      });
    }
  }

  void _jumpToBottom() {
    if (!_scroll.hasClients) return;
    _scroll.animateTo(_scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
    setState(() => _newBelow = 0);
  }

  /// Puts text into the message box at the cursor.
  void _insert(String t, {bool replace = false}) {
    if (replace) {
      _setInput(t);
    } else {
      final v = _input.value;
      final sel = v.selection.isValid ? v.selection : TextSelection.collapsed(offset: v.text.length);
      final text = v.text.replaceRange(sel.start, sel.end, t);
      _input.value = TextEditingValue(
          text: text, selection: TextSelection.collapsed(offset: sel.start + t.length));
    }
    _focus.requestFocus();
  }

  void _reply(String nick) {
    final t = _input.text;
    if (!t.startsWith('$nick: ')) _insert('$nick: ${t.trimLeft()}', replace: true);
    _focus.requestFocus();
  }

  void _quote(ChatLine l) {
    final q = '<${l.from}> ${stripFormatting(l.text)}';
    _insert(_input.text.isEmpty ? '"$q" ' : ' "$q" ');
  }

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    _focus.dispose();
    _find.dispose();
    super.dispose();
  }

  bool get _atBottom =>
      !_scroll.hasClients ||
      _scroll.position.pixels >= _scroll.position.maxScrollExtent - 40;

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.tab) {
      _complete();
      return KeyEventResult.handled;
    }
    _tabMatches = [];
    final hw = HardwareKeyboard.instance;
    if (hw.isAltPressed || hw.isControlPressed) return KeyEventResult.ignored;
    if (k == LogicalKeyboardKey.arrowUp && _history.isNotEmpty) {
      _histPos = (_histPos < 0 ? _history.length : _histPos) - 1;
      if (_histPos < 0) _histPos = 0;
      _setInput(_history[_histPos]);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.arrowDown && _histPos >= 0) {
      _histPos++;
      if (_histPos >= _history.length) {
        _histPos = -1;
        _setInput('');
      } else {
        _setInput(_history[_histPos]);
      }
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _setInput(String t) {
    _input.value = TextEditingValue(
        text: t, selection: TextSelection.collapsed(offset: t.length));
  }

  /// Tab: completes the nick (or channel) you started typing. Press Tab
  /// again to cycle through the other matches.
  void _complete() {
    final s = context.read<AppState>();
    final c = s.active;
    final b = c?.active;
    if (c == null || b == null) return;
    final text = _input.text;
    final sel = _input.selection.baseOffset;
    final cursor = (sel < 0 || sel > text.length) ? text.length : sel;
    if (_tabMatches.isEmpty) {
      final before = text.substring(0, cursor);
      _tabStart = before.lastIndexOf(' ') + 1;
      _tabPrefix = before.substring(_tabStart).toLowerCase();
      if (_tabPrefix.isEmpty) return;
      // Nicks in this chat first; in a private chat (or Server) the other
      // person plus everyone from your channels on this network.
      final pool = <String>{
        if (!b.isChannel && !b.isServer) b.name,
        ...b.users.keys,
        if (!b.isChannel)
          for (final x in c.buffers.values.where((x) => x.isChannel)) ...x.users.keys,
        ...c.buffers.values
            .where((x) => !x.isServer && !x.isChannel)
            .map((x) => x.name),
        ...c.buffers.values.where((x) => x.isChannel).map((x) => x.name),
      };
      _tabMatches = pool
          .where((n) => n.toLowerCase().startsWith(_tabPrefix))
          .toList()
        ..sort((x, y) => x.toLowerCase().compareTo(y.toLowerCase()));
      _tabIndex = 0;
      _tabEnd = cursor;
      if (_tabMatches.isEmpty) return;
    } else {
      _tabIndex = (_tabIndex + 1) % _tabMatches.length;
    }
    final word = _tabMatches[_tabIndex];
    final suffix = (_tabStart == 0 && !word.startsWith('#')) ? ': ' : ' ';
    if (_tabStart > text.length) _tabStart = text.length;
    if (_tabEnd > text.length || _tabEnd < _tabStart) _tabEnd = text.length;
    final head = text.substring(0, _tabStart);
    final tail = text.substring(_tabEnd);
    final newText = '$head$word$suffix$tail';
    _tabEnd = head.length + word.length + suffix.length;
    _input.value = TextEditingValue(
        text: newText, selection: TextSelection.collapsed(offset: _tabEnd));
  }

  /// Shows the whole topic (long topics are cut to two lines in the box).
  void _showTopic(String chan, String topic) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Topic of $chan'),
        content: SizedBox(
          width: 520,
          child: SelectableText.rich(TextSpan(
              children: formatIrc(topic, TextStyle(fontSize: Ui.fontSize, color: AppColors.text),
                  linkColor: AppColors.link, onLink: openLink))),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
        ],
      ),
    );
  }

  void _nextChat(AppState s, int step) {
    final all = <MapEntry<String, String>>[];
    for (final n in s.networks) {
      final c = s.connections[n.id];
      if (c == null) continue;
      final keys = c.buffers.keys.toList()
        ..sort((a, b) => a == '*' ? -1 : b == '*' ? 1 : a.compareTo(b));
      for (final k in keys) {
        all.add(MapEntry(n.id, k));
      }
    }
    if (all.isEmpty) return;
    var i = all.indexWhere(
        (e) => e.key == s.activeNetworkId && e.value == s.active?.activeKey);
    i = (i + step) % all.length;
    if (i < 0) i += all.length;
    s.selectNetwork(all[i].key);
    s.connections[all[i].key]?.setActive(all[i].value);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();

    if (s.upgradeRequested) {
      s.clearUpgradeRequest();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) showUpgradeSheet(context);
      });
    }

    final conn = s.active;
    final buf = conn?.active ?? conn?.server;
    final canShowUsers = buf != null && buf.isChannel;
    // iPad, Mac and Linux windows: lists beside the chat instead of drawers.
    final wide = MediaQuery.of(context).size.width >= 900;

    final chatKey = '${s.activeNetworkId}/${conn?.activeKey}';
    final switched = chatKey != _lastChat;
    final count = buf?.lines.length ?? 0;
    // Follow new messages only if you are already at the bottom, so you can
    // scroll up and read without being pulled down.
    final follow = switched || _atBottom;
    final grew = count != _lastLineCount;
    if (switched) {
      _newBelow = 0;
      _wasBottom = true;
    } else if (!follow && count > _lastLineCount) {
      _newBelow += count - _lastLineCount;
    }
    _lastLineCount = count;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients && follow && (switched || grew)) {
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
      }
    });

    // Put the cursor back in the message box when you switch chat.
    if ((wide || Plat.desktop) && switched) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focus.requestFocus();
      });
    }
    _lastChat = chatKey;

    final q = _find.text.trim().toLowerCase();
    final lines = buf == null
        ? <ChatLine>[]
        : buf.lines.where((l) {
            if (!Ui.showJoinsParts &&
                (l.kind == LineKind.join || l.kind == LineKind.part)) {
              return false;
            }
            if (_finding && q.isNotEmpty) {
              return stripFormatting(l.text).toLowerCase().contains(q) ||
                  l.from.toLowerCase().contains(q);
            }
            return true;
          }).toList();

    final chat = Column(children: [
      if (buf != null && buf.topic.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
          child: Material(
            color: AppColors.panel,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(22),
              side: BorderSide(color: AppColors.accent, width: 2.5),
            ),
            child: InkWell(
              borderRadius: BorderRadius.circular(22),
              onTap: () => _showTopic(buf.name, buf.topic),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 1),
                    child: Icon(Icons.campaign_outlined,
                        size: 20, color: AppColors.brandLight),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                          children: formatIrc(
                              buf.topic,
                              TextStyle(
                                  fontSize: Ui.fontSize - 1,
                                  color: AppColors.text,
                                  fontFamily: Ui.fontFamily),
                              linkColor: AppColors.link,
                              onLink: openLink)),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ]),
              ),
            ),
          ),
        ),
      if (_finding)
        Container(
          color: AppColors.panel,
          padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
          child: Row(children: [
            Expanded(
              child: TextField(
                controller: _find,
                autofocus: true,
                decoration: const InputDecoration(
                    isDense: true,
                    prefixIcon: Icon(Icons.search),
                    hintText: 'Find in this chat'),
                onChanged: (_) => setState(() {}),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Text('${lines.length} found',
                  style: TextStyle(color: AppColors.muted)),
            ),
            IconButton(
                tooltip: 'Close (Esc)',
                icon: const Icon(Icons.close),
                onPressed: () => setState(() {
                      _finding = false;
                      _find.clear();
                      _focus.requestFocus();
                    })),
          ]),
        ),
      Expanded(
        child: buf == null
            ? const SizedBox()
            : Stack(children: [
                SelectionArea(
                  child: ListView.builder(
                    controller: _scroll,
                    padding: EdgeInsets.fromLTRB(
                        12, 8, 16, 12),
                    itemCount: lines.length,
                    itemBuilder: (_, i) => _LineView(
                      line: lines[i],
                      prev: i > 0 ? lines[i - 1] : null,
                      newMarker: i > 0 &&
                          !_finding &&
                          identical(lines[i - 1], buf.lastSeen),
                      onReply: _reply,
                      onQuote: _quote,
                    ),
                  ),
                ),
                if (!_wasBottom)
                  Positioned(
                    right: 18,
                    bottom: 14,
                    child: Material(
                      color: AppColors.accent,
                      elevation: 4,
                      shape: const StadiumBorder(),
                      child: InkWell(
                        customBorder: const StadiumBorder(),
                        onTap: _jumpToBottom,
                        child: Padding(
                          padding: EdgeInsets.symmetric(
                              horizontal: _newBelow > 0 ? 14 : 10, vertical: 8),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            const Icon(Icons.arrow_downward_rounded,
                                size: 18, color: Colors.white),
                            if (_newBelow > 0) ...[
                              const SizedBox(width: 6),
                              Text('$_newBelow new',
                                  style: const TextStyle(
                                      color: Colors.white, fontWeight: FontWeight.w600)),
                            ],
                          ]),
                        ),
                      ),
                    ),
                  ),
              ]),
      ),
      SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 6, 14, 14),
          child: Row(children: [
            Expanded(
              child: TextField(
                controller: _input,
                focusNode: _focus,
                autofocus: wide || Plat.desktop,
                autocorrect: false,
                style: TextStyle(fontFamily: Ui.fontFamily),
                textInputAction: TextInputAction.send,
                decoration: InputDecoration(
                    hintText: Plat.desktop
                        ? (buf == null || buf.isServer
                            ? '/command   (Tab completes nicks, ↑ history)'
                            : 'Message ${buf.name}   (Tab completes nicks, ↑ history)')
                        : 'Message or /command',
                    prefixIcon: IconButton(
                      tooltip: 'Emoji',
                      icon: Icon(Icons.emoji_emotions_outlined,
                          size: 22, color: AppColors.muted),
                      onPressed: () async {
                        final e = await pickEmoji(context);
                        if (e != null) _insert(e);
                      },
                    ),
                    border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(28),
                            borderSide: BorderSide.none),
                    focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(28),
                            borderSide:
                                BorderSide(color: AppColors.accent, width: 2.5)),
                    enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(28),
                            borderSide: BorderSide(
                                color: AppColors.accent.withAlpha(170), width: 2.5)),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                    isDense: true),
                onSubmitted: (_) => _send(s),
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filled(
                tooltip: 'Send (Enter)',
                style: IconButton.styleFrom(
                    backgroundColor: AppColors.accent,
                    foregroundColor: Colors.white,
                    fixedSize: const Size(48, 48)),
                icon: const Icon(Icons.send_rounded),
                onPressed: () => _send(s)),
          ]),
        ),
      ),
    ]);

    final scaffold = Scaffold(
      key: _scaffold,
      appBar: AppBar(
        automaticallyImplyLeading: false,
        toolbarHeight: 64,
        backgroundColor: kLogoNavy,
        // The stripe under the IRCzone logo: a white line, then bright blue.
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(6),
          child: Column(children: [
            Container(height: 2, color: Colors.white),
            Container(height: 4, color: kLogoBlue),
          ]),
        ),
        leading: wide
            ? null
            : Builder(builder: (ctx) {
                // Unread messages in the other chats.
                var unread = 0;
                var mentioned = false;
                for (final c in s.connections.values) {
                  for (final b in c.buffers.values) {
                    if (identical(c, conn) && identical(b, buf)) continue;
                    unread += b.unread;
                    if (b.mentioned) mentioned = true;
                  }
                }
                return IconButton(
                  tooltip: 'Channels',
                  icon: Badge(
                    isLabelVisible: unread > 0,
                    label: Text(unread > 99 ? '99+' : '$unread'),
                    backgroundColor: mentioned ? AppColors.accent : AppColors.badge,
                    textColor: Colors.white,
                    child: const Icon(Icons.menu),
                  ),
                  onPressed: () => _scaffold.currentState?.openDrawer(),
                );
              }),
        titleSpacing: wide ? 16 : 0,
        title: Row(children: [
          if (buf != null) ...[
            // The IRCzone logo, with a small badge for the kind of chat.
            Stack(clipBehavior: Clip.none, children: [
              Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.white, width: 1.5),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(9),
                  child: Image.asset('assets/tray_icon.png', width: 42, height: 42),
                ),
              ),
              Positioned(
                right: -6,
                bottom: -6,
                child: Container(
                  width: 20,
                  height: 20,
                  decoration: BoxDecoration(
                    color: kLogoBlue,
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 1.5),
                  ),
                  child: Icon(
                      buf.isServer
                          ? Icons.dns_rounded
                          : buf.isChannel
                              ? Icons.tag
                              : Icons.person_rounded,
                      size: 12,
                      color: Colors.white),
                ),
              ),
            ]),
            const SizedBox(width: 16),
          ],
          Expanded(
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                      buf == null || buf.isServer
                          ? (conn?.config.name ?? 'IRCzone')
                          : buf.name,
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                  if (conn != null)
                    Row(children: [
                      Icon(Icons.circle,
                          size: 8,
                          color: conn.status == ConnStatus.connected
                              ? const Color(0xFF9FA8FF)
                              : const Color(0xFF8A8AB0)),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                            buf != null && buf.isChannel
                                    ? '${_statusText(conn)}  ·  ${buf.users.length} users'
                                    : _statusText(conn),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w500,
                                color: Colors.white)),
                      ),
                    ]),
                ]),
          ),
        ]),
        actions: [
          IconButton(
            icon: const Icon(Icons.search),
            tooltip: 'Find in this chat (Ctrl+F)',
            onPressed: () => setState(() => _finding = !_finding),
          ),
          if (s.logging)
            IconButton(
              icon: const Icon(Icons.manage_search),
              tooltip: 'Search all saved logs (Ctrl+Shift+F)',
              onPressed: () => Navigator.push(context,
                  MaterialPageRoute(builder: (_) => const LogSearchScreen())),
            ),
          if (Plat.trayAndDcc)
            Consumer<Dcc>(builder: (_, d, __) {
              final active = d.transfers
                  .where((t) =>
                      t.status == DccStatus.active || t.status == DccStatus.offered)
                  .length;
              return IconButton(
                tooltip: 'File transfers',
                icon: Badge(
                    isLabelVisible: active > 0,
                    label: Text('$active'),
                    child: const Icon(Icons.swap_vert)),
                onPressed: () => Navigator.push(context,
                    MaterialPageRoute(builder: (_) => const TransfersScreen())),
              );
            }),
          IconButton(
            icon: Icon(s.anyConnected ? Icons.power_settings_new : Icons.play_circle_fill),
            tooltip: s.anyConnected ? 'Disconnect' : 'Connect',
            onPressed: s.anyConnected ? s.disconnectAll : s.startAll,
          ),
          if (canShowUsers && !wide)
            IconButton(
              icon: const Icon(Icons.people),
              tooltip: 'Users',
              onPressed: () => _scaffold.currentState?.openEndDrawer(),
            ),
          IconButton(
            icon: const Icon(Icons.settings),
            tooltip: 'Settings',
            onPressed: () => Navigator.push(context,
                MaterialPageRoute(builder: (_) => const SettingsScreen())),
          ),
          if (conn != null && buf != null)
            PopupMenuButton<String>(
              tooltip: 'More',
              color: AppColors.panel,
              onSelected: (v) {
                final k = conn.activeKey ?? '*';
                switch (v) {
                  case 'close':
                    conn.closeBuffer(buf.name);
                    break;
                  case 'clear':
                    conn.sendInput(k, '/clear');
                    break;
                  case 'list':
                    conn.sendInput(k, '/list');
                    break;
                  case 'whois':
                    conn.sendInput(k, '/whois ${buf.name}');
                    break;
                  case 'names':
                    conn.sendInput(k, '/names');
                    break;
                  case 'help':
                    conn.sendInput(k, '/help');
                    break;
                  case 'sendfile':
                    sendFileTo(context, conn, buf.name);
                    break;
                  case 'shortcuts':
                    showShortcuts(context);
                    break;
                }
              },
              itemBuilder: (_) => [
                if (!buf.isServer)
                  PopupMenuItem(
                      value: 'close',
                      child: Text(buf.isChannel ? 'Leave channel' : 'Close chat')),
                if (!buf.isServer && !buf.isChannel)
                  const PopupMenuItem(value: 'whois', child: Text('Whois')),
                if (!buf.isServer && !buf.isChannel && Plat.trayAndDcc)
                  const PopupMenuItem(value: 'sendfile', child: Text('Send file…')),
                if (buf.isChannel)
                  const PopupMenuItem(value: 'names', child: Text('Refresh users')),
                const PopupMenuItem(value: 'clear', child: Text('Clear window')),
                const PopupMenuItem(value: 'list', child: Text('List channels')),
                const PopupMenuItem(value: 'help', child: Text('All commands')),
                if (Plat.desktop)
                  const PopupMenuItem(
                      value: 'shortcuts', child: Text('Keyboard shortcuts')),
              ],
            ),
        ],
      ),
      drawer: wide ? null : _ChannelDrawer(state: s),
      endDrawer: (canShowUsers && !wide) ? _UserDrawer(buffer: buf!) : null,
      body: wide
          ? Row(children: [
              SizedBox(
                width: kSideColumn,
                child: Container(
                  color: AppColors.drawer,
                  child: SafeArea(child: _ChannelList(state: s, inDrawer: false)),
                ),
              ),
              _blueLine(vertical: true),
              Expanded(child: chat),
              // The right column is always there (same width as the left one):
              // users in a channel, network info in Server, the person in a
              // private chat.
              if (buf != null && conn != null) ...[
                _blueLine(vertical: true),
                SizedBox(
                  width: kSideColumn,
                  child: Container(
                    color: AppColors.drawer,
                    child: SafeArea(
                        child: buf.isChannel
                            ? _UserList(buffer: buf, inDrawer: false)
                            : _InfoPanel(state: s, conn: conn, buffer: buf)),
                  ),
                ),
              ],
            ])
          : chat,
    );

    if (!Plat.desktop) return scaffold;

    // Keyboard shortcuts (Linux / Mac).
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyF, control: true): () =>
            setState(() => _finding = true),
        const SingleActivator(LogicalKeyboardKey.keyF, control: true, shift: true):
            () {
          if (s.logging) {
            Navigator.push(context,
                MaterialPageRoute(builder: (_) => const LogSearchScreen()));
          }
        },
        const SingleActivator(LogicalKeyboardKey.escape): () => setState(() {
              _finding = false;
              _find.clear();
              _focus.requestFocus();
            }),
        const SingleActivator(LogicalKeyboardKey.arrowUp, alt: true): () =>
            _nextChat(s, -1),
        const SingleActivator(LogicalKeyboardKey.arrowDown, alt: true): () =>
            _nextChat(s, 1),
        const SingleActivator(LogicalKeyboardKey.pageUp, control: true): () =>
            _nextChat(s, -1),
        const SingleActivator(LogicalKeyboardKey.pageDown, control: true): () =>
            _nextChat(s, 1),
        const SingleActivator(LogicalKeyboardKey.keyW, control: true): () {
          if (buf != null && !buf.isServer) conn?.closeBuffer(buf.name);
        },
        const SingleActivator(LogicalKeyboardKey.keyL, control: true): () {
          if (conn != null) conn.sendInput(conn.activeKey ?? '*', '/clear');
        },
        const SingleActivator(LogicalKeyboardKey.comma, control: true): () =>
            Navigator.push(context,
                MaterialPageRoute(builder: (_) => const SettingsScreen())),
      },
      child: Focus(autofocus: true, child: scaffold),
    );
  }

  void _send(AppState s) {
    final t = _input.text;
    if (t.trim().isNotEmpty) {
      _input.clear();
      if (_history.isEmpty || _history.last != t) _history.add(t);
      if (_history.length > 100) _history.removeAt(0);
      _histPos = -1;
      s.handleInput(t.startsWith('/') && !t.startsWith('/me ') && !t.startsWith('/say ')
          ? t
          : applyShortcodes(t));
    }
    // Keep the cursor in the message box (Enter would otherwise leave it).
    _focus.requestFocus();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  String _statusText(IrcConnection c) {
    switch (c.status) {
      case ConnStatus.connected:
        return '${c.nick} · connected';
      case ConnStatus.connecting:
        return 'connecting…';
      case ConnStatus.disconnected:
        return 'disconnected';
    }
  }
}

void showShortcuts(BuildContext context) {
  const rows = [
    ['Enter', 'Send'],
    ['Tab', 'Complete a nick or channel'],
    ['↑ / ↓', 'Previous / next thing you typed'],
    ['Alt+↑ / Alt+↓', 'Previous / next chat'],
    ['Ctrl+PgUp / Ctrl+PgDn', 'Previous / next chat'],
    ['Ctrl+F', 'Find in this chat'],
    ['Ctrl+Shift+F', 'Search all saved logs'],
    ['Ctrl+W', 'Close chat / leave channel'],
    ['Ctrl+L', 'Clear window'],
    ['Ctrl+,', 'Settings'],
    ['Esc', 'Close the find bar'],
  ];
  showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Keyboard shortcuts'),
      content: SizedBox(
        width: 420,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          for (final r in rows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(children: [
                SizedBox(
                    width: 170,
                    child: Text(r[0],
                        style: const TextStyle(fontWeight: FontWeight.bold))),
                Expanded(child: Text(r[1])),
              ]),
            ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK')),
      ],
    ),
  );
}

class _LineView extends StatefulWidget {
  final ChatLine line;
  final ChatLine? prev;
  final bool newMarker;
  final void Function(String nick) onReply;
  final void Function(ChatLine line) onQuote;
  const _LineView(
      {required this.line,
      this.prev,
      this.newMarker = false,
      required this.onReply,
      required this.onQuote});

  @override
  State<_LineView> createState() => _LineViewState();
}

class _LineViewState extends State<_LineView> {
  bool _hover = false;

  ChatLine get line => widget.line;
  bool get _isChat => line.kind == LineKind.message || line.kind == LineKind.action;

  void _copy() {
    Clipboard.setData(ClipboardData(text: stripFormatting(line.text)));
    messengerKeyShow('Copied');
  }

  Future<void> _menu(Offset at) => _showMenu(context, at, [
        _Item('Reply to ${line.from}', Icons.reply, () => widget.onReply(line.from)),
        _Item('Quote', Icons.format_quote, () => widget.onQuote(line)),
        _Item('Copy text', Icons.copy, _copy),
      ]);

  @override
  Widget build(BuildContext context) {
    Widget content = _LineBody(line: line, prev: widget.prev);

    // Previews of links and pictures in the message.
    if (_isChat && Previews.enabled) {
      final links = Previews.linksIn(line.text);
      if (links.isNotEmpty) {
        content = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          content,
          for (final u in links)
            Padding(
              padding: EdgeInsets.only(left: 58, top: 4, bottom: 4),
              child: _PreviewCard(url: u),
            ),
        ]);
      }
    }

    // Hover toolbar (desktop) and press-and-hold menu (phones).
    if (_isChat) {
      content = MouseRegion(
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          onLongPressStart: Plat.mobile ? (d) => _menu(d.globalPosition) : null,
          child: Stack(clipBehavior: Clip.none, children: [
            Container(
              decoration: BoxDecoration(
                color: _hover ? AppColors.text.withAlpha(10) : null,
                borderRadius: BorderRadius.circular(8),
              ),
              child: content,
            ),
            if (_hover && Plat.desktop)
              Positioned(
                right: 6,
                top: -6,
                child: Material(
                  color: AppColors.panel,
                  elevation: 3,
                  borderRadius: BorderRadius.circular(10),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    _ToolBtn(Icons.reply, 'Reply to ${line.from}',
                        () => widget.onReply(line.from)),
                    _ToolBtn(Icons.format_quote, 'Quote', () => widget.onQuote(line)),
                    _ToolBtn(Icons.copy, 'Copy text', _copy),
                  ]),
                ),
              ),
          ]),
        ),
      );
    }

    if (!widget.newMarker) return content;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(children: [
          Expanded(child: Divider(color: AppColors.red.withAlpha(160), thickness: 1)),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Text('NEW MESSAGES',
                style: TextStyle(
                    fontSize: 11,
                    letterSpacing: 1,
                    fontWeight: FontWeight.w700,
                    color: AppColors.red)),
          ),
          Expanded(child: Divider(color: AppColors.red.withAlpha(160), thickness: 1)),
        ]),
      ),
      content,
    ]);
  }
}

class _ToolBtn extends StatelessWidget {
  final IconData icon;
  final String tip;
  final VoidCallback onTap;
  const _ToolBtn(this.icon, this.tip, this.onTap);

  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: tip,
        visualDensity: VisualDensity.compact,
        iconSize: 18,
        icon: Icon(icon, color: AppColors.muted),
        onPressed: onTap,
      );
}

/// Small card under a message: picture, or page title / description / image.
class _PreviewCard extends StatelessWidget {
  final String url;
  const _PreviewCard({required this.url});

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<LinkPreview?>(
      future: Previews.get(url),
      builder: (_, snap) {
        final p = snap.data;
        if (p == null) return const SizedBox.shrink();
        final img = p.image;
        if (p.isImage && img != null) {
          return InkWell(
            onTap: () => openLink(url),
            borderRadius: BorderRadius.circular(10),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 360, maxHeight: 260),
                child: Image.network(img,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => const SizedBox.shrink()),
              ),
            ),
          );
        }
        return InkWell(
          onTap: () => openLink(url),
          borderRadius: BorderRadius.circular(10),
          child: Container(
            constraints: const BoxConstraints(maxWidth: 460),
            decoration: BoxDecoration(
              color: AppColors.panel,
              borderRadius: BorderRadius.circular(10),
              border: Border(left: BorderSide(color: AppColors.accent, width: 4)),
            ),
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(p.site,
                  style: TextStyle(fontSize: 11, color: AppColors.muted)),
              if (p.title != null) ...[
                const SizedBox(height: 4),
                Text(p.title!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontWeight: FontWeight.w700, color: AppColors.link)),
              ],
              if (p.description != null && p.description!.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(p.description!,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, color: AppColors.text.withAlpha(200))),
              ],
              if (img != null) ...[
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 200),
                    child: Image.network(img,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => const SizedBox.shrink()),
                  ),
                ),
              ],
            ]),
          ),
        );
      },
    );
  }
}

/// Short message at the bottom of the window.
void messengerKeyShow(String text) {
  messengerKey.currentState
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
        content: Text(text),
        duration: const Duration(seconds: 1),
        behavior: SnackBarBehavior.floating));
}

class _LineBody extends StatelessWidget {
  final ChatLine line;
  final ChatLine? prev;
  const _LineBody({required this.line, this.prev});

  static String _two(int n) => n.toString().padLeft(2, '0');

  static bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  static String _dayLabel(DateTime t) {
    final now = DateTime.now();
    if (_sameDay(t, now)) return 'Today';
    if (_sameDay(t, now.subtract(const Duration(days: 1)))) return 'Yesterday';
    const months = ['January', 'February', 'March', 'April', 'May', 'June', 'July',
        'August', 'September', 'October', 'November', 'December'];
    return '${t.day} ${months[t.month - 1]} ${t.year}';
  }

  bool get _isChat => line.kind == LineKind.message || line.kind == LineKind.action;

  /// Same person, same day, within 5 minutes: no new header.
  bool get _grouped {
    final p = prev;
    if (p == null || !_isChat) return false;
    if (p.kind != LineKind.message && p.kind != LineKind.action) return false;
    return p.from == line.from &&
        _sameDay(p.time, line.time) &&
        line.time.difference(p.time).inMinutes < 5;
  }

  @override
  Widget build(BuildContext context) {
    final base = TextStyle(
        fontSize: Ui.fontSize,
        height: 1.4,
        color: AppColors.text,
        fontWeight: Ui.weight,
        fontFamily: Ui.fontFamily);
    if (line.joinChannel != null) return _listRow(context, base);

    final row = _modern(base);
    final withOffer = line.dccOffer == null
        ? row
        : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            row,
            Padding(
              padding: EdgeInsets.only(left: 52),
              child: _offer(line.dccOffer!),
            ),
          ]);
    final p = prev;
    if (p != null && _sameDay(p.time, line.time)) return withOffer;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _daySeparator(line.time),
      withOffer,
    ]);
  }

  Widget _daySeparator(DateTime t) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Row(children: [
          Expanded(child: Divider(color: AppColors.muted.withAlpha(60))),
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 12),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            decoration: BoxDecoration(
              color: AppColors.panel,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: AppColors.muted.withAlpha(50)),
            ),
            child: Text(_dayLabel(t),
                style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.muted)),
          ),
          Expanded(child: Divider(color: AppColors.muted.withAlpha(60))),
        ]),
      );

  Widget _listRow(BuildContext context, TextStyle base) => InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => context.read<AppState>().active?.joinAndOpen(line.joinChannel!),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
          child: Text.rich(
            TextSpan(children: [
              TextSpan(
                  text: line.joinChannel,
                  style: TextStyle(color: AppColors.link, fontWeight: FontWeight.bold)),
              TextSpan(
                  text: '  ${stripFormatting(line.text)}',
                  style: TextStyle(color: AppColors.muted)),
            ]),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: base,
          ),
        ),
      );

  List<InlineSpan> _fmt(String text, TextStyle st) =>
      formatIrc(text, st, linkColor: AppColors.link, onLink: openLink);

  String get _ts => '${_two(line.time.hour)}:${_two(line.time.minute)}';

  // ------------------------------------------------------------ modern
  Widget _modern(TextStyle base) {
    if (!_isChat) return _modernEvent(base);
    final color = nickColor(line.from);
    final action = line.kind == LineKind.action;
    final grouped = _grouped;
    final bodyStyle = action ? base.copyWith(fontStyle: FontStyle.italic) : base;
    final body = Text.rich(TextSpan(style: bodyStyle, children: [
      if (action)
        TextSpan(
            text: '${line.from} ',
            style: bodyStyle.copyWith(color: color, fontWeight: FontWeight.w600)),
      ..._fmt(line.text, bodyStyle),
    ]));
    return Container(
      margin: EdgeInsets.only(top: grouped ? 1 : 10),
      padding: const EdgeInsets.fromLTRB(6, 3, 10, 3),
      decoration: line.mention
          ? BoxDecoration(
              color: AppColors.mentionTint,
              border: Border(left: BorderSide(color: AppColors.brandLight, width: 3)),
              borderRadius: BorderRadius.circular(8))
          : null,
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(
          width: 40,
          child: grouped
              ? (Ui.timestamps
                  ? Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(_ts,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              fontSize: 10, color: AppColors.muted.withAlpha(200))),
                    )
                  : null)
              : _Avatar(nick: line.from, size: 38),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (!grouped)
              Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: Row(children: [
                  if (Ui.timestamps && Ui.timeBeforeNick) ...[
                    Text(_ts,
                        style: TextStyle(fontSize: 11, color: AppColors.muted)),
                    const SizedBox(width: 8),
                  ],
                  Flexible(
                    child: Text(line.from,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            color: color,
                            fontWeight: FontWeight.w700,
                            fontSize: Ui.fontSize - 0.5)),
                  ),
                  if (Ui.timestamps && !Ui.timeBeforeNick) ...[
                    const SizedBox(width: 8),
                    Text(_ts,
                        style: TextStyle(fontSize: 11, color: AppColors.muted)),
                  ],
                ]),
              ),
            body,
          ]),
        ),
      ]),
    );
  }

  Widget _modernEvent(TextStyle base) {
    IconData icon;
    Color tint = AppColors.muted;
    switch (line.kind) {
      case LineKind.join:
        icon = Icons.arrow_forward_rounded;
        break;
      case LineKind.part:
        icon = Icons.arrow_back_rounded;
        break;
      case LineKind.notice:
        icon = Icons.campaign_outlined;
        tint = AppColors.notice;
        break;
      case LineKind.error:
        icon = Icons.error_outline_rounded;
        tint = AppColors.red;
        break;
      default:
        icon = Icons.info_outline_rounded;
    }
    final small = base.copyWith(fontSize: Ui.fontSize - 1.5, color: tint);
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 2),
      padding: const EdgeInsets.fromLTRB(6, 3, 10, 3),
      decoration: line.mention
          ? BoxDecoration(
              color: AppColors.mentionTint,
              border: Border(left: BorderSide(color: AppColors.brandLight, width: 3)),
              borderRadius: BorderRadius.circular(8))
          : null,
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(
            width: 40,
            child: Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Icon(icon, size: 16, color: tint.withAlpha(200)),
            )),
        const SizedBox(width: 12),
        Expanded(
          child: Text.rich(TextSpan(style: small, children: [
            if (line.kind == LineKind.notice)
              TextSpan(
                  text: '${line.from}  ',
                  style: small.copyWith(fontWeight: FontWeight.w700)),
            ..._fmt(line.text, small),
            if (Ui.timestamps)
              TextSpan(
                  text: '   $_ts',
                  style: TextStyle(fontSize: 10, color: AppColors.muted.withAlpha(200))),
          ])),
        ),
      ]),
    );
  }

  Widget _offer(int offer) => Consumer<Dcc>(builder: (_, d, __) {
        final tr = d.byId(offer);
        if (tr == null) return const SizedBox();
        if (tr.status != DccStatus.offered) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(12, 2, 0, 6),
            child: Text(
                tr.status == DccStatus.done
                    ? 'Saved to ${tr.path}'
                    : tr.status == DccStatus.active
                        ? 'Receiving… ${(tr.progress * 100).toStringAsFixed(0)}%'
                        : tr.status == DccStatus.cancelled
                            ? 'Declined.'
                            : 'Failed: ${tr.error ?? ''}',
                style: TextStyle(color: AppColors.muted)),
          );
        }
        return Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 0, 8),
          child: Row(children: [
            FilledButton.icon(
                icon: const Icon(Icons.download, size: 18),
                label: const Text('Accept'),
                onPressed: () => d.accept(offer)),
            const SizedBox(width: 8),
            OutlinedButton(
                onPressed: () => d.cancel(offer), child: const Text('Decline')),
            const SizedBox(width: 12),
            Expanded(
              child: Text('Only accept files from people you trust.',
                  style: TextStyle(color: AppColors.muted, fontSize: 12)),
            ),
          ]),
        );
      });
}

/// Round picture with the nick's first letter, in the nick's colour.
class _Avatar extends StatelessWidget {
  final String nick;
  final double size;
  const _Avatar({required this.nick, this.size = 36});

  @override
  Widget build(BuildContext context) {
    final c = nickColor(nick);
    final letter = nick.isEmpty
        ? '?'
        : nick.replaceAll(RegExp(r'^[^A-Za-z0-9]+'), '').isEmpty
            ? nick[0]
            : nick.replaceAll(RegExp(r'^[^A-Za-z0-9]+'), '')[0].toUpperCase();
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [c.withAlpha(90), AppColors.navy.withAlpha(200)],
        ),
        border: Border.all(color: c.withAlpha(140), width: 1.2),
      ),
      child: Text(letter,
          style: TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w700,
              fontSize: size * 0.42)),
    );
  }
}

class _ChannelDrawer extends StatelessWidget {
  final AppState state;
  const _ChannelDrawer({required this.state});

  @override
  Widget build(BuildContext context) {
    return Drawer(
      child: SafeArea(child: _ChannelList(state: state, inDrawer: true)),
    );
  }
}

class _ChannelList extends StatelessWidget {
  final AppState state;
  final bool inDrawer;
  const _ChannelList({required this.state, required this.inDrawer});

  void _close(BuildContext context) {
    if (inDrawer) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return ListView(padding: EdgeInsets.zero, children: [
      Container(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
          margin: const EdgeInsets.only(bottom: 6),

          child: Row(children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Image.asset('assets/tray_icon.png', width: 40, height: 40),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('IRCzone',
                    style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.3,
                        color: AppColors.text)),
                Text(state.active?.nick ?? state.nick,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: AppColors.muted)),
              ]),
            ),
          ]),
        ),
      _blueLine(),
      for (final n in state.networks) ..._network(context, n),
      _blueLine(),
      ListTile(
        leading: const Icon(Icons.add),
        title: const Text('Add network'),
        subtitle: state.premium ? null : const Text('£5.00, one time'),
        trailing: state.premium
            ? null
            : Icon(Icons.lock, size: 18, color: AppColors.muted),
        onTap: () {
          _close(context);
          if (!state.requestAddNetwork()) return;
          Navigator.push(context,
              MaterialPageRoute(builder: (_) => const AddNetworkScreen()));
        },
      ),
      ListTile(
        leading: const Icon(Icons.settings),
        title: const Text('Settings'),
        onTap: () {
          _close(context);
          Navigator.push(context,
              MaterialPageRoute(builder: (_) => const SettingsScreen()));
        },
      ),
      ListTile(
        leading: const Icon(Icons.logout),
        title: const Text('Sign out'),
        onTap: () {
          _close(context);
          state.signOut();
        },
      ),
    ]);
  }

  void _chatMenu(BuildContext context, Offset at, NetworkConfig n,
      IrcConnection c, String k) {
    final b = c.buffers[k]!;
    void cmd(String t) {
      state.selectNetwork(n.id);
      c.setActive(k);
      c.sendInput(k, t);
    }

    _showMenu(context, at, [
      _Item('Open', Icons.chat_bubble_outline, () {
        state.selectNetwork(n.id);
        c.setActive(k);
        _close(context);
      }),
      if (!b.isServer) null,
      if (b.isChannel) ...[
        _Item('Show topic', Icons.info_outline, () => cmd('/topic')),
        _Item('Refresh users', Icons.people_outline, () => cmd('/names')),
        _Item('Who is here', Icons.groups_outlined, () => cmd('/who')),
        _Item('Rejoin', Icons.refresh, () => cmd('/cycle')),
      ],
      if (!b.isServer && !b.isChannel)
        _Item('Whois', Icons.person_search, () => cmd('/whois ${b.name}')),
      if (!b.isServer && !b.isChannel && Plat.trayAndDcc)
        _Item('Send file…', Icons.upload_file, () => sendFileTo(context, c, b.name)),
      if (!b.isServer)
        _Item('Clear window', Icons.cleaning_services_outlined, () => cmd('/clear')),
      if (b.isServer) _Item('List channels', Icons.list, () => cmd('/list')),
      if (b.isServer) _Item('All commands', Icons.help_outline, () => cmd('/help')),
      if (b.isServer && state.premium)
        _Item('Edit network…', Icons.edit, () {
          Navigator.push(
              context,
              MaterialPageRoute(
                  builder: (_) => AddNetworkScreen(existing: n)));
        }),
      if (!b.isServer) null,
      if (!b.isServer)
        _Item(b.isChannel ? 'Leave channel' : 'Close chat', Icons.close,
            () => c.closeBuffer(b.name)),
    ]);
  }

  /// Right-click / press-and-hold on a network name.
  void _networkMenu(BuildContext context, Offset at, NetworkConfig n) {
    final c = state.connections[n.id];
    final online = c != null && c.status != ConnStatus.disconnected;
    _showMenu(context, at, [
      online
          ? _Item('Disconnect', Icons.power_settings_new,
              () => state.disconnectNetwork(n.id))
          : _Item('Connect', Icons.play_circle_outline,
              () => state.connectNetwork(n.id)),
      if (state.premium)
        _Item('Edit network…', Icons.edit, () {
          Navigator.push(context,
              MaterialPageRoute(builder: (_) => AddNetworkScreen(existing: n)));
        }),
      if (!n.locked) null,
      if (!n.locked)
        _Item('Remove network…', Icons.delete_outline,
            () => _closeNetwork(context, n)),
    ]);
  }

  /// The X next to an added network: disconnect it, or remove it for good.
  Future<void> _closeNetwork(BuildContext context, NetworkConfig n) async {
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Close ${n.name}?'),
        content: Text(
            'Disconnect keeps ${n.name} in your list so you can connect again later.\n\n'
            'Remove deletes it and its saved passwords from this device.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          OutlinedButton(
              onPressed: () => Navigator.pop(ctx, 'disconnect'),
              child: const Text('Disconnect')),
          FilledButton(
              style: FilledButton.styleFrom(backgroundColor: AppColors.red),
              onPressed: () => Navigator.pop(ctx, 'remove'),
              child: const Text('Remove')),
        ],
      ),
    );
    if (choice == 'disconnect') state.disconnectNetwork(n.id);
    if (choice == 'remove') await state.removeNetwork(n.id);
  }

  List<Widget> _network(BuildContext context, NetworkConfig n) {
    final c = state.connections[n.id];
    final keys = c?.buffers.keys.toList() ?? [];
    keys.sort((a, b) {
      if (a == '*') return -1;
      if (b == '*') return 1;
      return a.compareTo(b);
    });
    final online = c != null && c.status != ConnStatus.disconnected;
    return [
      GestureDetector(
        onSecondaryTapDown: (d) => _networkMenu(context, d.globalPosition, n),
        onLongPressStart: (d) => _networkMenu(context, d.globalPosition, n),
        child: ListTile(
          dense: true,
          contentPadding: const EdgeInsets.only(left: 16, right: 8),
          title: Text(n.name.toUpperCase(),
              style: TextStyle(
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.2,
                  fontSize: 12,
                  color: AppColors.brandLight)),
          subtitle: Text(n.host,
              style: TextStyle(fontSize: 11, color: AppColors.muted)),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            Tooltip(
              message: c?.status == ConnStatus.connected
                  ? 'Connected'
                  : online
                      ? 'Connecting…'
                      : 'Disconnected',
              child: Icon(Icons.circle,
                  size: 12,
                  color: c?.status == ConnStatus.connected
                      ? AppColors.brandLight
                      : AppColors.muted),
            ),
            // Added networks: a visible X to disconnect or remove them.
            if (!n.locked)
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: 'Close or remove ${n.name}',
                icon: const Icon(Icons.close, size: 18),
                onPressed: () => _closeNetwork(context, n),
              ),
          ]),
          onTap: () {
            if (c != null) {
              state.selectNetwork(n.id);
              c.setActive('*');
              _close(context);
            }
          },
        ),
      ),
      for (final k in keys)
        GestureDetector(
            onSecondaryTapDown: (d) =>
                _chatMenu(context, d.globalPosition, n, c!, k),
            onLongPressStart: (d) =>
                _chatMenu(context, d.globalPosition, n, c!, k),
            child: Padding(
             padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
             child: ListTile(
              dense: true,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              contentPadding: EdgeInsets.only(left: 8, right: 8),
              minLeadingWidth: 40,
              selected: state.activeNetworkId == n.id && c!.activeKey == k,
              selectedTileColor: AppColors.accent.withAlpha(Ui.p.brightness == Brightness.dark ? 70 : 40),
              selectedColor: Ui.p.brightness == Brightness.dark
                  ? Colors.white
                  : AppColors.navy,
              // Blue dot in front of a chat where someone has written.
              leading: Row(mainAxisSize: MainAxisSize.min, children: [
                SizedBox(
                  width: 16,
                  child: c!.buffers[k]!.unread > 0
                      ? Icon(Icons.circle, size: 10, color: AppColors.brandLight)
                      : null,
                ),
                const SizedBox(width: 4),
                Icon(c.buffers[k]!.isServer
                    ? Icons.terminal
                    : c.buffers[k]!.isChannel
                        ? Icons.tag
                        : Icons.person),
              ]),
              title: Text(c.buffers[k]!.isServer ? 'Server' : c.buffers[k]!.name,
                  style: TextStyle(
                      // The name changes colour while there is new activity.
                      color: c.buffers[k]!.unread > 0 ? AppColors.brandLight : null,
                      fontWeight:
                          c.buffers[k]!.unread > 0 ? FontWeight.bold : null)),
              // A number in a blue badge = someone mentioned you or sent you a
              // private message.
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                if (c.buffers[k]!.mentioned)
                  Badge(
                      label: Text('${c.buffers[k]!.unread}'),
                      backgroundColor: AppColors.accent,
                      textColor: Colors.white),
                // A visible X to close a private chat or leave a channel.
                if (!c.buffers[k]!.isServer)
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: c.buffers[k]!.isChannel ? 'Leave channel' : 'Close chat',
                    icon: const Icon(Icons.close, size: 18),
                    onPressed: () => c.closeBuffer(c.buffers[k]!.name),
                  ),
              ]),
              onTap: () {
                state.selectNetwork(n.id);
                c.setActive(k);
                _close(context);
              },
            ))),
      const SizedBox(height: 8),
    ];
  }
}

class _UserDrawer extends StatelessWidget {
  final Buffer buffer;
  const _UserDrawer({required this.buffer});

  @override
  Widget build(BuildContext context) {
    return Drawer(
      child: SafeArea(child: _UserList(buffer: buffer, inDrawer: true)),
    );
  }
}

class _UserList extends StatelessWidget {
  final Buffer buffer;
  final bool inDrawer;
  const _UserList({required this.buffer, required this.inDrawer});

  void _userMenu(BuildContext context, Offset at, String who) {
    final st = context.read<AppState>();
    final c = st.active;
    if (c == null) return;
    final chan = buffer.name.toLowerCase();
    final myPrefix = buffer.users[c.nick] ?? '';
    final iAmOp = myPrefix.isNotEmpty && '~&@%'.contains(myPrefix[0]);
    final isMe = who.toLowerCase() == c.nick.toLowerCase();

    void run(String t, {String? key}) => c.sendInput(key ?? chan, t);

    _showMenu(context, at, [
      if (!isMe)
        _Item('Private chat', Icons.chat_bubble_outline, () {
          c.sendInput('*', '/query $who');
          if (inDrawer) Navigator.pop(context);
        }),
      _Item('Whois', Icons.person_search, () {
        run('/whois $who');
        if (inDrawer) Navigator.pop(context);
      }),
      if (!isMe) ...[
        if (Plat.trayAndDcc)
          _Item('Send file…', Icons.upload_file, () => sendFileTo(context, c, who)),
        _Item('Ping', Icons.speed, () => run('/ping $who')),
        _Item('Version', Icons.info_outline, () => run('/version $who')),
        _Item('Time', Icons.schedule, () => run('/time $who')),
        _Item('Slap', Icons.waves, () => run('/slap $who')),
        _Item(c.ignored.contains(who.toLowerCase()) ? 'Stop ignoring' : 'Ignore',
            Icons.volume_off, () {
          run(c.ignored.contains(who.toLowerCase())
              ? '/unignore $who'
              : '/ignore $who');
        }),
        _Item('Report to IRCzone staff…', Icons.flag_outlined,
            () => reportUser(context, c, who, buffer.name)),
        _Item('Invite to a channel…', Icons.person_add_alt, () async {
          final ch = await askText(context, 'Invite $who to which channel?', '#');
          if (ch != null && ch.isNotEmpty) run('/invite $who $ch');
        }),
      ],
      if (iAmOp) null,
      if (iAmOp) _Item('Give operator (op)', Icons.shield, () => run('/op $who')),
      if (iAmOp)
        _Item('Take operator (deop)', Icons.shield_outlined, () => run('/deop $who')),
      if (iAmOp) _Item('Give voice', Icons.record_voice_over, () => run('/voice $who')),
      if (iAmOp) _Item('Take voice', Icons.voice_over_off, () => run('/devoice $who')),
      if (iAmOp && !isMe) _Item('Kick', Icons.logout, () => run('/kick $who')),
      if (iAmOp && !isMe) _Item('Ban', Icons.block, () => run('/ban $who')),
      if (iAmOp && !isMe) _Item('Kick and ban', Icons.gavel, () => run('/kickban $who')),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final users = buffer.sortedUsers();
    bool isOp(String p) => p.isNotEmpty && '~&@%'.contains(p[0]);
    bool isVoice(String p) => p.isNotEmpty && p[0] == '+';
    final ops = users.where((e) => isOp(e.value)).toList();
    final voiced = users.where((e) => isVoice(e.value)).toList();
    final others = users.where((e) => !isOp(e.value) && !isVoice(e.value)).toList();
    final me = context.read<AppState>().active?.nick ?? '';
    final rows = <Widget>[];

    void group(String title, List<MapEntry<String, String>> list, Color mark) {
      if (list.isEmpty) return;
      rows.add(Padding(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 4),
        child: Text('$title — ${list.length}',
            style: TextStyle(fontSize: 12, letterSpacing: 0.8, color: AppColors.muted)),
      ));
      for (final e in list) {
        final isMe = e.key.toLowerCase() == me.toLowerCase();
        rows.add(GestureDetector(
            onSecondaryTapDown: (d) => _userMenu(context, d.globalPosition, e.key),
            onLongPressStart: (d) => _userMenu(context, d.globalPosition, e.key),
            child: ListTile(
              dense: true,
              visualDensity: VisualDensity.compact,
              leading: Stack(clipBehavior: Clip.none, children: [
                      _Avatar(nick: e.key, size: 30),
                      if (e.value.isNotEmpty)
                        Positioned(
                          right: -4,
                          bottom: -4,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            decoration: BoxDecoration(
                              color: AppColors.drawer,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: mark.withAlpha(160)),
                            ),
                            child: Text(e.value[0],
                                style: TextStyle(
                                    color: mark,
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold)),
                          ),
                        ),
                    ]),
              title: Text(e.key,
                  style: TextStyle(
                      color: isMe ? AppColors.brandLight : null,
                      fontWeight: isMe ? FontWeight.bold : null)),
              onTap: isMe
                  ? null
                  : () {
                      final s = context.read<AppState>();
                      s.active?.sendInput('*', '/query ${e.key}');
                      s.active?.setActive(e.key.toLowerCase());
                      if (inDrawer) Navigator.pop(context);
                    },
            )));
      }
    }

    group('OPERATORS', ops, AppColors.opMark);
    group('VOICED', voiced, AppColors.brandLight);
    group('USERS', others, AppColors.muted);

    return Column(children: [
      ListTile(
          title: Text(buffer.name, style: const TextStyle(fontWeight: FontWeight.bold)),
          subtitle: Text('${users.length} users')),
      _blueLine(),
      Expanded(child: ListView(children: rows)),
    ]);
  }
}

/// Right column for the Server window (network info and your channels) and
/// for private chats (the other person).
class _InfoPanel extends StatelessWidget {
  final AppState state;
  final IrcConnection conn;
  final Buffer buffer;
  const _InfoPanel({required this.state, required this.conn, required this.buffer});

  Widget _label(String t) => Padding(
        padding: const EdgeInsets.fromLTRB(18, 14, 18, 6),
        child: Text(t,
            style: TextStyle(fontSize: 12, letterSpacing: 0.8, color: AppColors.muted)),
      );

  Widget _row(IconData icon, String text) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 5),
        child: Row(children: [
          Icon(icon, size: 16, color: AppColors.brandLight),
          const SizedBox(width: 10),
          Expanded(
              child: Text(text,
                  overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13))),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final cfg = conn.config;
    final status = conn.status == ConnStatus.connected
        ? 'Connected'
        : conn.status == ConnStatus.connecting
            ? 'Connecting…'
            : 'Disconnected';

    if (buffer.isServer) {
      final chans = conn.buffers.values.where((b) => b.isChannel).toList()
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ListTile(
            title: Text(cfg.name, style: const TextStyle(fontWeight: FontWeight.bold)),
            subtitle: Text(status)),
        _blueLine(),
        Expanded(
          child: ListView(children: [
            _label('NETWORK'),
            _row(Icons.dns_rounded, '${cfg.host}:${cfg.port}'),
            _row(cfg.tls ? Icons.lock_rounded : Icons.lock_open_rounded,
                cfg.tls ? 'Secure connection (TLS)' : 'Not encrypted'),
            _row(Icons.person_rounded, 'You are ${conn.nick}'),
            if (cfg.saslUser.isNotEmpty) _row(Icons.verified_user_outlined, 'SASL: ${cfg.saslUser}'),
            _label('CHANNELS — ${chans.length}'),
            for (final b in chans)
              ListTile(
                dense: true,
                visualDensity: VisualDensity.compact,
                leading: Icon(Icons.tag, size: 18, color: AppColors.brandLight),
                title: Text(b.name),
                trailing: Text('${b.users.length}',
                    style: TextStyle(color: AppColors.muted, fontSize: 12)),
                onTap: () => state.openChat(cfg.id, b.name),
              ),
            if (chans.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
                child: Text('Not in any channel yet.',
                    style: TextStyle(color: AppColors.muted, fontSize: 13)),
              ),
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Wrap(spacing: 8, runSpacing: 8, children: [
                OutlinedButton.icon(
                    icon: const Icon(Icons.list, size: 18),
                    label: const Text('List channels'),
                    onPressed: () => conn.sendInput('*', '/list')),
                conn.status == ConnStatus.disconnected
                    ? FilledButton.icon(
                        icon: const Icon(Icons.play_arrow, size: 18),
                        label: const Text('Connect'),
                        onPressed: () => state.connectNetwork(cfg.id))
                    : OutlinedButton.icon(
                        icon: const Icon(Icons.power_settings_new, size: 18),
                        label: const Text('Disconnect'),
                        onPressed: () => state.disconnectNetwork(cfg.id)),
              ]),
            ),
          ]),
        ),
      ]);
    }

    // Private chat with one person.
    final who = buffer.name;
    final ignored = conn.ignored.contains(who.toLowerCase());
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ListTile(
          title: Text(who, style: const TextStyle(fontWeight: FontWeight.bold)),
          subtitle: const Text('Private chat')),
      _blueLine(),
      Expanded(
        child: ListView(padding: const EdgeInsets.symmetric(vertical: 16), children: [
          Center(child: _Avatar(nick: who, size: 72)),
          const SizedBox(height: 10),
          Center(
              child: Text(who,
                  style: TextStyle(
                      fontSize: 18, fontWeight: FontWeight.w700, color: nickColor(who)))),
          Center(
              child: Text('on ${cfg.name}',
                  style: TextStyle(color: AppColors.muted, fontSize: 12))),
          const SizedBox(height: 14),
          ListTile(
              dense: true,
              leading: const Icon(Icons.person_search),
              title: const Text('Whois'),
              onTap: () => conn.sendInput(who.toLowerCase(), '/whois $who')),
          if (Plat.trayAndDcc)
            ListTile(
                dense: true,
                leading: const Icon(Icons.upload_file),
                title: const Text('Send file…'),
                onTap: () => sendFileTo(context, conn, who)),
          ListTile(
              dense: true,
              leading: const Icon(Icons.volume_off),
              title: Text(ignored ? 'Stop ignoring' : 'Ignore'),
              onTap: () => conn.sendInput(
                  who.toLowerCase(), ignored ? '/unignore $who' : '/ignore $who')),
          ListTile(
              dense: true,
              leading: const Icon(Icons.flag_outlined),
              title: const Text('Report to IRCzone staff…'),
              onTap: () => reportUser(context, conn, who, 'a private chat')),
          ListTile(
              dense: true,
              leading: const Icon(Icons.close),
              title: const Text('Close chat'),
              onTap: () => conn.closeBuffer(who)),
        ]),
      ),
    ]);
  }
}

/// Small dialog that asks for one line of text.
Future<String?> askText(BuildContext context, String title, String initial) {
  final ctl = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: TextField(
          controller: ctl,
          autofocus: true,
          autocorrect: false,
          onSubmitted: (v) => Navigator.pop(ctx, v.trim())),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        FilledButton(
            onPressed: () => Navigator.pop(ctx, ctl.text.trim()),
            child: const Text('OK')),
      ],
    ),
  );
}

/// Where reports go on IRCzone (a staff channel or a staff nick).
const kReportTarget = '#HelpZone';

/// Reports a user: on IRCzone it goes to the staff (OperServ/HelpZone);
/// the user is also offered to ignore them. Required by the App Store for
/// apps with user-generated chat.
Future<void> reportUser(
    BuildContext context, IrcConnection c, String who, String where) async {
  final why = await askText(context, 'Report $who – what happened?', '');
  if (why == null || why.isEmpty) return;
  final onIrczone = c.config.id == irczoneNetwork.id;
  if (onIrczone) {
    c.sendInput('*', '/msg $kReportTarget [REPORT] $who in $where: $why');
  }
  c.info(onIrczone
      ? 'Thank you. Your report about $who was sent to the IRCzone staff.'
      : 'Reports go to each network\'s own staff. Try /msg OperServ or the network\'s help channel.');
  if (!context.mounted) return;
  final ignore = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('Also ignore $who?'),
      content: const Text('You will stop seeing their messages.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('No')),
        FilledButton(
            onPressed: () => Navigator.pop(ctx, true), child: const Text('Ignore')),
      ],
    ),
  );
  if (ignore == true) c.sendInput('*', '/ignore $who');
}
