import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models.dart';
import '../platform.dart';
import '../services/chat_log.dart';
import '../state/app_state.dart';
import '../theme.dart';
import 'home_screen.dart';
import 'legal_screens.dart';
import 'upgrade_sheet.dart';

/// IRCzone rules / terms page shown on the first screen.
const kRulesUrl = 'https://irczone.org/rules';
const kPrivacyUrl = 'https://irczone.org/privacy';

class NickScreen extends StatefulWidget {
  const NickScreen({super.key});
  @override
  State<NickScreen> createState() => _NickScreenState();
}

class _NickScreenState extends State<NickScreen> {
  final _nick = TextEditingController();
  final _pass = TextEditingController();
  late final TextEditingController _chans;
  bool _hasPassword = false;
  bool _remember = false;
  String? _nickErr;
  String? _chanErr;

  static final _validNick =
      RegExp(r'^[A-Za-z\[\]\\`_^{|}][A-Za-z0-9\[\]\\`_^{|}\-]{0,29}$');
  static final _validChan = RegExp(r'^[#&][^\s,\x07]{1,49}$');

  @override
  void initState() {
    super.initState();
    final st = context.read<AppState>();
    _nick.text = st.nick;
    _chans = TextEditingController(text: st.channels.join(','));
    _remember = st.rememberPassword;
    if (st.nickPassword.isNotEmpty) {
      _hasPassword = true;
      _pass.text = st.nickPassword;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: ThemeData(
          brightness: Brightness.dark,
          useMaterial3: true,
          colorSchemeSeed: Colors.indigo),
      child: Builder(builder: (context) {
        const label = TextStyle(fontSize: 18, color: Colors.white);
        InputDecoration deco(String hint, String? err) => InputDecoration(
              hintText: hint,
              errorText: err,
              filled: true,
              fillColor: const Color(0xFF1E1E1E),
              border: const OutlineInputBorder(),
            );
        final notice = context.watch<AppState>().loginNotice;
        return Scaffold(
          backgroundColor: const Color(0xFF161616),
          body: SafeArea(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Padding(
                    padding: EdgeInsets.fromLTRB(16, 12, 16, 12),
                    child: Text('Welcome to:', style: label),
                  ),
                  Center(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                          maxWidth: Plat.desktop ? 900 : double.infinity),
                      child: Image.asset('assets/irczone_logo.jpg',
                          fit: BoxFit.fitWidth),
                    ),
                  ),
                  Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 480),
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (notice != null) ...[
                              Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                    color: const Color(0xFF020181),
                                    borderRadius: BorderRadius.circular(8)),
                                child: Text(notice,
                                    style: const TextStyle(color: Colors.white)),
                              ),
                              const SizedBox(height: 16),
                            ],
                            const Text('Nick', style: label),
                            const SizedBox(height: 8),
                            TextField(
                              controller: _nick,
                              autocorrect: false,
                              enableSuggestions: false,
                              autofocus: Plat.desktop,
                              textInputAction: TextInputAction.next,
                              decoration: deco('IRCzone1', _nickErr),
                            ),
                            const SizedBox(height: 12),
                            InkWell(
                              onTap: () =>
                                  setState(() => _hasPassword = !_hasPassword),
                              child: Row(children: [
                                Checkbox(
                                  value: _hasPassword,
                                  onChanged: (v) =>
                                      setState(() => _hasPassword = v ?? false),
                                ),
                                const Text('I have a password', style: label),
                              ]),
                            ),
                            if (_hasPassword) ...[
                              const SizedBox(height: 8),
                              TextField(
                                controller: _pass,
                                obscureText: true,
                                autocorrect: false,
                                enableSuggestions: false,
                                decoration: deco('Nick password', null),
                              ),
                              if (Plat.linux)
                                CheckboxListTile(
                                  contentPadding: EdgeInsets.zero,
                                  controlAffinity: ListTileControlAffinity.leading,
                                  value: _remember,
                                  onChanged: (v) =>
                                      setState(() => _remember = v ?? false),
                                  title: const Text(
                                      'Remember password (saved in your system keyring)'),
                                ),
                            ],
                            const SizedBox(height: 20),
                            const Text('Channel', style: label),
                            const SizedBox(height: 8),
                            TextField(
                              controller: _chans,
                              autocorrect: false,
                              enableSuggestions: false,
                              onSubmitted: (_) => _go(),
                              decoration: deco('#IRCzone,#xtremedotcom', _chanErr),
                            ),
                            const SizedBox(height: 32),
                            FilledButton(
                              style: FilledButton.styleFrom(
                                backgroundColor: Colors.black,
                                foregroundColor: Colors.white,
                                minimumSize: const Size.fromHeight(52),
                              ),
                              onPressed: _go,
                              child: const Text('Start',
                                  style: TextStyle(
                                      fontSize: 18, fontWeight: FontWeight.bold)),
                            ),
                            const SizedBox(height: 16),
                            Wrap(
                              alignment: WrapAlignment.center,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                const Text('By tapping Start you agree to the ',
                                    style: TextStyle(color: Color(0xFF9E9E9E))),
                                InkWell(
                                  onTap: () => Navigator.push(context,
                                      MaterialPageRoute(builder: (_) => const RulesScreen())),
                                  child: const Text('IRCzone rules',
                                      style: TextStyle(
                                          color: Color(0xFF6C6CFF),
                                          decoration: TextDecoration.underline)),
                                ),
                                const Text('. Abuse is not tolerated.',
                                    style: TextStyle(color: Color(0xFF9E9E9E))),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      }),
    );
  }

  void _go() {
    final n = _nick.text.trim();
    final chans = _chans.text
        .split(RegExp(r'[,\s]+'))
        .where((e) => e.isNotEmpty)
        .map((e) => e.startsWith('#') || e.startsWith('&') ? e : '#$e')
        .toList();
    setState(() {
      _nickErr = _validNick.hasMatch(n)
          ? null
          : 'Letters, numbers and []\\`_^{|}- only. Must not start with a number.';
      _chanErr = chans.every(_validChan.hasMatch)
          ? null
          : 'Channels must look like #name, separated by commas.';
    });
    if (_nickErr != null || _chanErr != null) return;
    context.read<AppState>().login(n, chans, _hasPassword ? _pass.text : '',
        remember: _hasPassword && _remember);
  }
}

Widget _header(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 6),
      child: Text(text.toUpperCase(),
          style: TextStyle(
              fontSize: 12,
              letterSpacing: 1,
              fontWeight: FontWeight.bold,
              color: AppColors.brandLight)),
    );

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: ListView(children: [
            ListTile(title: const Text('Nickname'), subtitle: Text(s.nick)),
            if (Plat.mobile)
              SwitchListTile(
                title: const Text('Stay connected in background'),
                subtitle: const Text(
                    'Keeps the connection alive and notifies you when your nick is mentioned or you get a private message.'),
                value: s.keepConnected,
                onChanged: s.setKeepConnected,
              ),
            if (Plat.linux)
              SwitchListTile(
                title: const Text('Connect automatically when IRCzone starts'),
                value: s.autoConnect,
                onChanged: s.setAutoConnect,
              ),
            ListTile(
              leading: const Icon(Icons.logout),
              title: const Text('Sign out / change nick'),
              subtitle: const Text('Disconnects and returns to the first screen.'),
              onTap: () async {
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: const Text('Sign out?'),
                    content: const Text(
                        'You will be disconnected and can choose another nick.'),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(ctx, false),
                          child: const Text('Cancel')),
                      FilledButton(
                          onPressed: () => Navigator.pop(ctx, true),
                          child: const Text('Sign out')),
                    ],
                  ),
                );
                if (ok == true && context.mounted) {
                  final nav = Navigator.of(context);
                  await context.read<AppState>().signOut();
                  nav.popUntil((r) => r.isFirst);
                }
              },
            ),

            // ------------------------------------------------ appearance
            _header('Appearance'),
            ListTile(
              title: const Text('Theme'),
              trailing: DropdownButton<String>(
                value: s.themeId,
                onChanged: (v) {
                  if (v != null) s.setTheme(v);
                },
                items: [
                  for (final p in palettes)
                    DropdownMenuItem(value: p.id, child: Text(p.name)),
                ],
              ),
            ),
            ListTile(
              title: Text('Text size: ${Ui.fontSize.toStringAsFixed(0)}'),
              subtitle: Slider(
                min: 11,
                max: 24,
                divisions: 13,
                value: Ui.fontSize,
                onChanged: s.setFontSize,
              ),
            ),
            SwitchListTile(
              title: const Text('Show link and picture previews'),
              subtitle: const Text(
                  'Loads a small preview of links and pictures posted in chat. '
                  'The websites can see that you opened them.'),
              value: s.previews,
              onChanged: s.setPreviews,
            ),
            SwitchListTile(
              title: const Text('Monospace font'),
              subtitle: const Text('Classic terminal look; lines up ASCII art.'),
              value: Ui.mono,
              onChanged: s.setMono,
            ),
            SwitchListTile(
              title: const Text('Show timestamps'),
              value: Ui.timestamps,
              onChanged: s.setTimestamps,
            ),
            if (Ui.timestamps)
              SwitchListTile(
                title: const Text('Time before the nick'),
                subtitle: const Text('[16:30] SpiritoMaligno  instead of  SpiritoMaligno 16:30'),
                value: Ui.timeBeforeNick,
                onChanged: s.setTimeBeforeNick,
              ),
            SwitchListTile(
              title: const Text('Show joins, parts and quits'),
              value: Ui.showJoinsParts,
              onChanged: s.setShowJoinsParts,
            ),

            // ------------------------------------------------ desktop
            if (Plat.desktop) ...[
              _header('Desktop'),
              SwitchListTile(
                title: const Text('Notifications'),
                subtitle: const Text(
                    'When your nick is mentioned or you get a private message.'),
                value: s.notifications,
                onChanged: s.setNotifications,
              ),
              if (Plat.trayAndDcc)
                SwitchListTile(
                  title: const Text('Closing the window keeps IRCzone in the tray'),
                  subtitle: const Text(
                      'Stay connected in the background. Quit from the tray icon.'),
                  value: s.closeToTray,
                  onChanged: s.setCloseToTray,
                ),
              SwitchListTile(
                title: const Text('Save chat logs'),
                subtitle: const Text(
                    'Every chat is saved as text, one file per day, so you can search it later.'),
                value: s.logging,
                onChanged: s.setLogging,
              ),
              if (s.logging)
                ListTile(
                  leading: const Icon(Icons.folder_open),
                  title: const Text('Logs folder'),
                  subtitle: FutureBuilder<String>(
                    future: ChatLog.folderPath(),
                    builder: (_, snap) => SelectableText(snap.data ?? '…'),
                  ),
                  onTap: () async {
                    final path = await ChatLog.folderPath();
                    await openLink(Uri.directory(path).toString());
                  },
                ),
            ],

            // ------------------------------------------------ power tools
            _header('Power tools'),
            ListTile(
              leading: const Icon(Icons.bolt),
              title: const Text('Aliases'),
              subtitle: Text(s.aliases.isEmpty
                  ? 'Your own commands, e.g. /hi = /me waves hello to \$1'
                  : '${s.aliases.length} alias${s.aliases.length == 1 ? '' : 'es'}'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(context,
                  MaterialPageRoute(builder: (_) => const AliasesScreen())),
            ),
            ListTile(
              leading: const Icon(Icons.volume_off),
              title: const Text('Ignore list'),
              subtitle: Text(s.ignored.isEmpty
                  ? 'Nobody ignored'
                  : '${s.ignored.length} ignored'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(context,
                  MaterialPageRoute(builder: (_) => const IgnoreScreen())),
            ),
            if (Plat.trayAndDcc)
              ListTile(
                leading: const Icon(Icons.swap_vert),
                title: const Text('DCC: public IP for sending files'),
                subtitle: const Text(
                    'Only needed if friends cannot receive your files (router/NAT).'),
                onTap: () async {
                  final v = await askText(context,
                      'Public IP to announce when sending files (empty = automatic)', '');
                  if (v != null) s.setDccPublicIp(v);
                },
              ),

            // ------------------------------------------------ networks
            _header('Networks'),
            if (!Plat.freeForAll) ...[
              ListTile(
                title: Text(s.premium
                    ? 'Multi-network: unlocked'
                    : 'Upgrade to Multi-network'),
                subtitle: Text(s.premium
                    ? 'Thank you for supporting IRCzone.'
                    : 'Connect to any network – ${s.purchases.priceLabel} once, for life.'),
                trailing: Icon(s.premium ? Icons.check_circle : Icons.lock_open),
                onTap: s.premium ? null : () => showUpgradeSheet(context),
              ),
              ListTile(
                title: const Text('Restore purchase'),
                onTap: s.purchases.restore,
              ),
            ],
            ListTile(
              leading: const Icon(Icons.dns),
              title: const Text('Networks'),
              subtitle: Text(Plat.freeForAll
                  ? 'All networks are free in the Linux version'
                  : '${s.networks.length} configured'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(context,
                  MaterialPageRoute(builder: (_) => const NetworksScreen())),
            ),

            // ------------------------------------------------ about
            _header('About'),
            ListTile(
              leading: const Icon(Icons.info_outline),
              title: Text(Plat.clientName),
              subtitle: const Text('Version 1.1 · © 2026 IRCzone.org'),
            ),
            ListTile(
              leading: const Icon(Icons.gavel),
              title: const Text('IRCzone rules'),
              onTap: () => Navigator.push(context,
                  MaterialPageRoute(builder: (_) => const RulesScreen())),
            ),
            ListTile(
              leading: const Icon(Icons.privacy_tip_outlined),
              title: const Text('Privacy policy'),
              onTap: () => Navigator.push(context,
                  MaterialPageRoute(builder: (_) => const PrivacyScreen())),
            ),
            const SizedBox(height: 24),
          ]),
        ),
      ),
    );
  }
}

class AliasesScreen extends StatelessWidget {
  const AliasesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final keys = s.aliases.keys.toList()..sort();
    return Scaffold(
      appBar: AppBar(title: const Text('Aliases')),
      floatingActionButton: FloatingActionButton.extended(
        icon: const Icon(Icons.add),
        label: const Text('New alias'),
        onPressed: () => _edit(context, s, '', ''),
      ),
      body: ListView(children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
              'An alias is your own /command. In the text you can use \$1 \$2 … for the words you type after it, '
              '\$* for all of them, \$me for your nick and \$chan for the current channel. '
              'Separate several commands with |.\n\n'
              'Examples:  /hi → /me waves hello to \$1     /j → /join #\$1     /ns → /msg NickServ \$*',
              style: TextStyle(color: AppColors.muted)),
        ),
        for (final k in keys)
          ListTile(
            leading: const Icon(Icons.bolt),
            title: Text('/$k'),
            subtitle: Text(s.aliases[k]!),
            onTap: () => _edit(context, s, k, s.aliases[k]!),
            trailing: IconButton(
                tooltip: 'Delete',
                icon: const Icon(Icons.delete_outline),
                onPressed: () => s.setAlias(k, '')),
          ),
      ]),
    );
  }

  Future<void> _edit(BuildContext context, AppState s, String name, String body) async {
    final n = TextEditingController(text: name);
    final b = TextEditingController(text: body);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(name.isEmpty ? 'New alias' : 'Edit /$name'),
        content: SizedBox(
          width: 460,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
                controller: n,
                autofocus: name.isEmpty,
                decoration: const InputDecoration(
                    labelText: 'Command name (without /)', hintText: 'hi')),
            const SizedBox(height: 12),
            TextField(
                controller: b,
                decoration: const InputDecoration(
                    labelText: 'What it does', hintText: r'/me waves hello to $1')),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save')),
        ],
      ),
    );
    if (ok == true) {
      if (name.isNotEmpty && name != n.text.trim().toLowerCase()) {
        await s.setAlias(name, '');
      }
      await s.setAlias(n.text, b.text);
    }
  }
}

class IgnoreScreen extends StatelessWidget {
  const IgnoreScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final list = s.ignored.toList()..sort();
    return Scaffold(
      appBar: AppBar(title: const Text('Ignore list')),
      body: list.isEmpty
          ? Center(
              child: Text(
                  'Nobody is ignored.\nRight-click a nick (or type /ignore nick) to ignore someone.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppColors.muted)))
          : ListView(children: [
              for (final n in list)
                ListTile(
                  leading: const Icon(Icons.volume_off),
                  title: Text(n),
                  trailing: TextButton(
                      onPressed: () => s.unignore(n), child: const Text('Stop ignoring')),
                ),
            ]),
    );
  }
}

class NetworksScreen extends StatelessWidget {
  const NetworksScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    return Scaffold(
      appBar: AppBar(title: const Text('Networks')),
      floatingActionButton: FloatingActionButton.extended(
        icon: const Icon(Icons.add),
        label: const Text('Add network'),
        onPressed: () {
          if (!s.requestAddNetwork()) {
            showUpgradeSheet(context);
            return;
          }
          Navigator.push(context,
              MaterialPageRoute(builder: (_) => const AddNetworkScreen()));
        },
      ),
      body: ListView(children: [
        for (final n in s.networks)
          ListTile(
            leading: Icon(n.locked ? Icons.star : Icons.dns),
            title: Text(n.name),
            subtitle: Text('${n.host}:${n.port}${n.tls ? ' (TLS)' : ''}'
                '${n.saslUser.isNotEmpty ? ' · SASL' : ''}'
                '${n.hasServerPass ? ' · password' : ''}'),
            onTap: s.premium
                ? () => Navigator.push(
                    context,
                    MaterialPageRoute(
                        builder: (_) => AddNetworkScreen(existing: n)))
                : null,
            trailing: n.locked
                ? null
                : IconButton(
                    tooltip: 'Remove',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => s.removeNetwork(n.id)),
          ),
        if (!s.premium)
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text(
                'The free version is limited to irc.irczone.org. Upgrade to add other networks.'),
          ),
      ]),
    );
  }
}

/// Add a network, or edit one when [existing] is given.
class AddNetworkScreen extends StatefulWidget {
  final NetworkConfig? existing;
  const AddNetworkScreen({super.key, this.existing});
  @override
  State<AddNetworkScreen> createState() => _AddNetworkScreenState();
}

class _AddNetworkScreenState extends State<AddNetworkScreen> {
  final _name = TextEditingController();
  final _host = TextEditingController();
  final _port = TextEditingController(text: '6697');
  final _chans = TextEditingController();
  final _nick = TextEditingController();
  final _saslUser = TextEditingController();
  final _saslPass = TextEditingController();
  final _serverPass = TextEditingController();
  final _perform = TextEditingController();
  bool _tls = true;
  bool _badCert = false;
  bool _advanced = false;
  String? _err;

  bool get _editing => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    if (e != null) {
      _name.text = e.name;
      _host.text = e.host;
      _port.text = '${e.port}';
      _chans.text = e.autoJoin.join(', ');
      _nick.text = e.nick;
      _saslUser.text = e.saslUser;
      _perform.text = e.perform.join('\n');
      _tls = e.tls;
      _badCert = e.allowBadCert;
      _advanced = e.saslUser.isNotEmpty ||
          e.hasServerPass ||
          e.perform.isNotEmpty ||
          e.nick.isNotEmpty;
    }
  }

  @override
  Widget build(BuildContext context) {
    final locked = widget.existing?.locked ?? false;
    return Scaffold(
      appBar: AppBar(title: Text(_editing ? 'Edit ${widget.existing!.name}' : 'Add network')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView(padding: const EdgeInsets.all(16), children: [
            TextField(
                controller: _name,
                enabled: !locked,
                decoration: const InputDecoration(labelText: 'Name')),
            const SizedBox(height: 8),
            TextField(
                controller: _host,
                enabled: !_editing,
                autocorrect: false,
                keyboardType: TextInputType.url,
                decoration:
                    const InputDecoration(labelText: 'Server (e.g. irc.libera.chat)')),
            const SizedBox(height: 8),
            TextField(
                controller: _port,
                enabled: !_editing,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Port')),
            SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Use TLS (recommended)'),
                value: _tls,
                onChanged: _editing
                    ? null
                    : (v) => setState(() {
                          _tls = v;
                          if (v && _port.text == '6667') _port.text = '6697';
                          if (!v && _port.text == '6697') _port.text = '6667';
                        })),
            TextField(
                controller: _chans,
                autocorrect: false,
                decoration: const InputDecoration(
                    labelText: 'Auto-join channels (comma separated)')),
            const SizedBox(height: 8),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              initiallyExpanded: _advanced,
              title: const Text('Advanced: nick, SASL, ZNC, commands on connect'),
              children: [
                TextField(
                    controller: _nick,
                    autocorrect: false,
                    decoration: const InputDecoration(
                        labelText: 'Nick on this network (empty = your main nick)')),
                const SizedBox(height: 8),
                TextField(
                    controller: _saslUser,
                    autocorrect: false,
                    decoration: const InputDecoration(
                        labelText: 'SASL account (log in before joining)')),
                const SizedBox(height: 8),
                TextField(
                    controller: _saslPass,
                    obscureText: true,
                    decoration: InputDecoration(
                        labelText: 'SASL password',
                        helperText: _editing
                            ? 'Leave empty to keep the saved password'
                            : 'Saved in your system keyring')),
                const SizedBox(height: 8),
                TextField(
                    controller: _serverPass,
                    obscureText: true,
                    decoration: InputDecoration(
                        labelText: 'Server password (ZNC: user/network:password)',
                        helperText: _editing && widget.existing!.hasServerPass
                            ? 'Leave empty to keep the saved password'
                            : null)),
                const SizedBox(height: 8),
                TextField(
                    controller: _perform,
                    minLines: 2,
                    maxLines: 6,
                    autocorrect: false,
                    decoration: const InputDecoration(
                        labelText: 'Commands after connecting (one per line)',
                        hintText: '/mode \$me +x\n/msg NickServ IDENTIFY …')),
                if (_tls)
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Accept self-signed certificate'),
                    subtitle: const Text(
                        'Only for your own bouncer. Never for public networks.'),
                    value: _badCert,
                    onChanged: (v) => setState(() => _badCert = v),
                  ),
              ],
            ),
            if (_err != null)
              Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(_err!,
                      style: TextStyle(color: Theme.of(context).colorScheme.error))),
            const SizedBox(height: 16),
            FilledButton(
                onPressed: _save,
                child: Text(_editing ? 'Save and reconnect' : 'Connect')),
          ]),
        ),
      ),
    );
  }

  Future<void> _save() async {
    final host = _host.text.trim();
    final port = int.tryParse(_port.text.trim());
    if (host.isEmpty ||
        !RegExp(r'^[A-Za-z0-9.\-]+$').hasMatch(host) ||
        port == null ||
        port < 1 ||
        port > 65535) {
      setState(() => _err = 'Enter a valid server and port.');
      return;
    }
    final chans = _chans.text
        .split(RegExp(r'[,\s]+'))
        .where((e) => e.isNotEmpty)
        .map((e) => e.startsWith('#') || e.startsWith('&') ? e : '#$e')
        .toList();
    final perform = _perform.text
        .split('\n')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    final nav = Navigator.of(context);
    final s = context.read<AppState>();
    final e = widget.existing;
    if (e != null) {
      await s.updateNetwork(
        e.copyWith(
          name: _name.text.trim().isEmpty ? e.name : _name.text.trim(),
          autoJoin: chans,
          nick: _nick.text.trim(),
          saslUser: _saslUser.text.trim(),
          perform: perform,
          allowBadCert: _tls && _badCert,
        ),
        saslPass: _saslUser.text.trim().isEmpty
            ? ''
            : (_saslPass.text.isEmpty ? null : _saslPass.text),
        serverPass: _serverPass.text.isEmpty ? null : _serverPass.text,
      );
      nav.pop();
      return;
    }
    final ok = await s.addNetwork(
        _name.text.trim().isEmpty ? host : _name.text.trim(), host, port, _tls, chans,
        nick: _nick.text.trim(),
        saslUser: _saslUser.text.trim(),
        saslPass: _saslPass.text,
        serverPass: _serverPass.text,
        perform: perform,
        allowBadCert: _tls && _badCert);
    if (ok) nav.pop();
  }
}
