class NetworkConfig {
  final String id;
  final String name;
  final String host;
  final int port;
  final bool tls;
  final bool locked; // the built-in IRCzone network cannot be removed
  final List<String> autoJoin;

  /// Nick for this network. Empty = use the main nick.
  final String nick;

  /// SASL PLAIN account name. The password lives in the secure store
  /// (never in this JSON). Empty = no SASL.
  final String saslUser;

  /// Server password (PASS), e.g. for a ZNC bouncer "user/network". The
  /// password itself lives in the secure store; this flag says one is set.
  final bool hasServerPass;

  /// Commands run after connecting, e.g. "/mode $me +x" or "/msg NickServ …".
  final List<String> perform;

  /// Skip certificate checks (self-signed bouncers only).
  final bool allowBadCert;

  const NetworkConfig({
    required this.id,
    required this.name,
    required this.host,
    required this.port,
    this.tls = true,
    this.locked = false,
    this.autoJoin = const [],
    this.nick = '',
    this.saslUser = '',
    this.hasServerPass = false,
    this.perform = const [],
    this.allowBadCert = false,
  });

  NetworkConfig copyWith({
    String? name,
    String? host,
    int? port,
    bool? tls,
    List<String>? autoJoin,
    String? nick,
    String? saslUser,
    bool? hasServerPass,
    List<String>? perform,
    bool? allowBadCert,
  }) =>
      NetworkConfig(
        id: id,
        name: name ?? this.name,
        host: host ?? this.host,
        port: port ?? this.port,
        tls: tls ?? this.tls,
        locked: locked,
        autoJoin: autoJoin ?? this.autoJoin,
        nick: nick ?? this.nick,
        saslUser: saslUser ?? this.saslUser,
        hasServerPass: hasServerPass ?? this.hasServerPass,
        perform: perform ?? this.perform,
        allowBadCert: allowBadCert ?? this.allowBadCert,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'host': host,
        'port': port,
        'tls': tls,
        'autoJoin': autoJoin,
        'nick': nick,
        'saslUser': saslUser,
        'hasServerPass': hasServerPass,
        'perform': perform,
        'allowBadCert': allowBadCert,
      };

  factory NetworkConfig.fromJson(Map<String, dynamic> j) => NetworkConfig(
        id: j['id'] as String,
        name: j['name'] as String,
        host: j['host'] as String,
        port: j['port'] as int,
        tls: (j['tls'] as bool?) ?? true,
        autoJoin: ((j['autoJoin'] as List?) ?? const []).cast<String>(),
        nick: (j['nick'] as String?) ?? '',
        saslUser: (j['saslUser'] as String?) ?? '',
        hasServerPass: (j['hasServerPass'] as bool?) ?? false,
        perform: ((j['perform'] as List?) ?? const []).cast<String>(),
        allowBadCert: (j['allowBadCert'] as bool?) ?? false,
      );
}

/// The built-in network (the only one in the free mobile version).
const irczoneNetwork = NetworkConfig(
  id: 'irczone',
  name: 'IRCzone',
  host: 'irc.irczone.org',
  port: 6697,
  tls: true,
  locked: true,
  autoJoin: ['#IRCzone'],
);

enum LineKind { message, action, notice, join, part, info, error }

class ChatLine {
  final DateTime time;
  final String from;
  final String text;
  final LineKind kind;
  final bool mention;

  /// Set for rows of the /list result: tapping the row joins this channel.
  final String? joinChannel;

  /// Set for an incoming DCC file offer: the transfer id to accept.
  final int? dccOffer;

  ChatLine(this.from, this.text,
      {this.kind = LineKind.message,
      this.mention = false,
      this.joinChannel,
      this.dccOffer,
      DateTime? time})
      : time = time ?? DateTime.now();
}

class Buffer {
  final String name; // "*" = server console
  final bool isChannel;
  final List<ChatLine> lines = [];
  final Map<String, String> users = {}; // nick -> mode prefix (@, +, ...)
  String topic = '';
  int unread = 0;
  bool mentioned = false;

  /// The last line you saw before leaving this chat ("New messages" line).
  ChatLine? lastSeen;

  /// Network name, used for the saved logs.
  final String network;

  /// Called for every new line (saves it to the log file).
  static void Function(Buffer b, ChatLine l)? onAdd;

  Buffer(this.name, {this.network = ''})
      : isChannel = name.startsWith('#') || name.startsWith('&');

  bool get isServer => name == '*';

  void add(ChatLine l) {
    onAdd?.call(this, l);
    lines.add(l);
    if (lines.length > 2000) lines.removeRange(0, lines.length - 2000);
  }

  List<MapEntry<String, String>> sortedUsers() {
    int rank(String p) {
      const order = '~&@%+';
      final i = p.isEmpty ? -1 : order.indexOf(p[0]);
      return i < 0 ? 99 : i;
    }

    final e = users.entries.toList();
    e.sort((a, b) {
      final r = rank(a.value).compareTo(rank(b.value));
      return r != 0 ? r : a.key.toLowerCase().compareTo(b.key.toLowerCase());
    });
    return e;
  }
}
