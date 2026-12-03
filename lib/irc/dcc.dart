import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

enum DccStatus { offered, active, done, failed, cancelled }

class DccTransfer {
  final int id;
  final bool incoming;
  final String network;
  final String nick;
  final String fileName;
  final int size;
  final InternetAddress? address; // for incoming offers
  final int port;
  String? path;
  int bytes = 0;
  DccStatus status;
  String? error;
  Socket? _sock;
  ServerSocket? _server;
  DateTime started = DateTime.now();

  DccTransfer({
    required this.id,
    required this.incoming,
    required this.network,
    required this.nick,
    required this.fileName,
    required this.size,
    this.address,
    this.port = 0,
    this.path,
    this.status = DccStatus.offered,
  });

  double get progress => size <= 0 ? 0 : (bytes / size).clamp(0, 1).toDouble();

  String get speed {
    final secs = DateTime.now().difference(started).inMilliseconds / 1000;
    if (secs <= 0 || bytes == 0) return '';
    return '${_human(bytes / secs)}/s';
  }
}

String _human(num b) {
  if (b < 1024) return '${b.toStringAsFixed(0)} B';
  if (b < 1024 * 1024) return '${(b / 1024).toStringAsFixed(1)} KB';
  if (b < 1024 * 1024 * 1024) return '${(b / 1024 / 1024).toStringAsFixed(1)} MB';
  return '${(b / 1024 / 1024 / 1024).toStringAsFixed(2)} GB';
}

String humanSize(num b) => _human(b);

/// DCC SEND file transfers (Linux version). Incoming offers are never
/// accepted automatically: the user has to click Accept.
class Dcc extends ChangeNotifier {
  static final Dcc instance = Dcc._();
  Dcc._();

  final List<DccTransfer> transfers = [];
  int _next = 1;

  /// Optional public IP to announce when sending (for users behind a router).
  String publicIp = '';

  DccTransfer? byId(int id) {
    for (final t in transfers) {
      if (t.id == id) return t;
    }
    return null;
  }

  /// Parses "DCC SEND name ip port size". Returns the new offer, or null.
  DccTransfer? parseOffer(String network, String nick, String ctcp) {
    final m = RegExp(r'^DCC SEND ("([^"]+)"|(\S+)) (\S+) (\d+)(?: (\d+))?')
        .firstMatch(ctcp);
    if (m == null) return null;
    var name = (m.group(2) ?? m.group(3) ?? 'file').split(RegExp(r'[\\/]')).last;
    name = name.replaceAll(RegExp(r'[^\w.\- ()\[\]]'), '_');
    if (name.isEmpty || name.startsWith('.')) name = 'file$name';
    final ipRaw = m.group(4)!;
    final port = int.parse(m.group(5)!);
    final size = int.tryParse(m.group(6) ?? '') ?? -1;
    InternetAddress? addr;
    final asInt = int.tryParse(ipRaw);
    if (asInt != null) {
      addr = InternetAddress(
          '${(asInt >> 24) & 255}.${(asInt >> 16) & 255}.${(asInt >> 8) & 255}.${asInt & 255}');
    } else {
      addr = InternetAddress.tryParse(ipRaw);
    }
    final t = DccTransfer(
      id: _next++,
      incoming: true,
      network: network,
      nick: nick,
      fileName: name,
      size: size,
      address: addr,
      port: port,
    );
    if (port == 0 || addr == null) {
      t.status = DccStatus.failed;
      t.error = 'Passive DCC is not supported. Ask the sender to use normal DCC.';
    }
    transfers.add(t);
    notifyListeners();
    return t;
  }

  static Future<Directory> downloadDir() async {
    Directory? d;
    try {
      d = await getDownloadsDirectory();
    } catch (_) {}
    d ??= await getApplicationDocumentsDirectory();
    final dir = Directory('${d.path}${Platform.pathSeparator}IRCzone');
    await dir.create(recursive: true);
    return dir;
  }

  Future<void> accept(int id) async {
    final t = byId(id);
    if (t == null || !t.incoming || t.status != DccStatus.offered) return;
    t.status = DccStatus.active;
    t.started = DateTime.now();
    notifyListeners();
    IOSink? out;
    try {
      final dir = await downloadDir();
      var path = '${dir.path}${Platform.pathSeparator}${t.fileName}';
      var n = 1;
      while (await File(path).exists()) {
        final dot = t.fileName.lastIndexOf('.');
        final base = dot > 0 ? t.fileName.substring(0, dot) : t.fileName;
        final ext = dot > 0 ? t.fileName.substring(dot) : '';
        path = '${dir.path}${Platform.pathSeparator}$base ($n)$ext';
        n++;
      }
      t.path = path;
      out = File(path).openWrite();
      final s = await Socket.connect(t.address, t.port,
          timeout: const Duration(seconds: 20));
      t._sock = s;
      final done = Completer<void>();
      var lastUi = DateTime.now();
      s.listen((data) {
        out!.add(data);
        t.bytes += data.length;
        final ack = ByteData(4)..setUint32(0, t.bytes & 0xFFFFFFFF);
        s.add(ack.buffer.asUint8List());
        if (t.size > 0 && t.bytes >= t.size && !done.isCompleted) done.complete();
        if (DateTime.now().difference(lastUi).inMilliseconds > 250) {
          lastUi = DateTime.now();
          notifyListeners();
        }
      }, onDone: () {
        if (!done.isCompleted) done.complete();
      }, onError: (e) {
        if (!done.isCompleted) done.completeError(e);
      }, cancelOnError: true);
      await done.future;
      await out.close();
      s.destroy();
      if (t.status == DccStatus.cancelled) return;
      if (t.size > 0 && t.bytes < t.size) {
        t.status = DccStatus.failed;
        t.error = 'Connection closed early (${humanSize(t.bytes)} of ${humanSize(t.size)}).';
      } else {
        t.status = DccStatus.done;
      }
    } catch (e) {
      await out?.close();
      if (t.status != DccStatus.cancelled) {
        t.status = DccStatus.failed;
        t.error = '$e';
      }
    }
    notifyListeners();
  }

  /// Starts sending a file. Returns the CTCP text to send to [nick].
  Future<String?> offer(String network, String nick, String path) async {
    final f = File(path);
    if (!await f.exists()) return null;
    final size = await f.length();
    final name = path.split(Platform.pathSeparator).last.replaceAll(' ', '_');
    final server = await ServerSocket.bind(InternetAddress.anyIPv4, 0);
    final t = DccTransfer(
      id: _next++,
      incoming: false,
      network: network,
      nick: nick,
      fileName: name,
      size: size,
      port: server.port,
      path: path,
    );
    t._server = server;
    transfers.add(t);
    notifyListeners();

    // Give up if nobody connects within 3 minutes.
    final timeout = Timer(const Duration(minutes: 3), () {
      if (t.status == DccStatus.offered) {
        t.status = DccStatus.failed;
        t.error = '$nick did not accept the file in time.';
        server.close();
        notifyListeners();
      }
    });

    server.first.then((sock) async {
      timeout.cancel();
      await server.close();
      t._sock = sock;
      t.status = DccStatus.active;
      t.started = DateTime.now();
      notifyListeners();
      try {
        final acks = sock.listen((_) {}, onError: (_) {});
        var lastUi = DateTime.now();
        await for (final chunk in f.openRead()) {
          if (t.status == DccStatus.cancelled) break;
          sock.add(chunk);
          await sock.flush();
          t.bytes += chunk.length;
          if (DateTime.now().difference(lastUi).inMilliseconds > 250) {
            lastUi = DateTime.now();
            notifyListeners();
          }
        }
        await Future<void>.delayed(const Duration(seconds: 1));
        await acks.cancel();
        sock.destroy();
        if (t.status != DccStatus.cancelled) t.status = DccStatus.done;
      } catch (e) {
        if (t.status != DccStatus.cancelled) {
          t.status = DccStatus.failed;
          t.error = '$e';
        }
      }
      notifyListeners();
    }).catchError((_) {});

    final ip = await _announceIp();
    return 'DCC SEND $name $ip ${server.port} $size';
  }

  Future<String> _announceIp() async {
    final chosen = publicIp.trim().isNotEmpty ? publicIp.trim() : null;
    String dotted = chosen ?? '';
    if (dotted.isEmpty) {
      try {
        for (final i in await NetworkInterface.list(type: InternetAddressType.IPv4)) {
          for (final a in i.addresses) {
            if (!a.isLoopback) {
              dotted = a.address;
              break;
            }
          }
          if (dotted.isNotEmpty) break;
        }
      } catch (_) {}
    }
    final p = dotted.split('.').map(int.tryParse).toList();
    if (p.length != 4 || p.any((e) => e == null)) return '0';
    return ((p[0]! << 24) + (p[1]! << 16) + (p[2]! << 8) + p[3]!).toString();
  }

  void cancel(int id) {
    final t = byId(id);
    if (t == null) return;
    if (t.status == DccStatus.offered || t.status == DccStatus.active) {
      t.status = DccStatus.cancelled;
      t._sock?.destroy();
      t._server?.close();
    }
    notifyListeners();
  }

  void clearFinished() {
    transfers.removeWhere((t) =>
        t.status == DccStatus.done ||
        t.status == DccStatus.failed ||
        t.status == DccStatus.cancelled);
    notifyListeners();
  }
}
