import 'dart:io';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../irc/dcc.dart';
import '../services/chat_log.dart';
import '../theme.dart';
import 'home_screen.dart';

/// Search every saved chat log.
class LogSearchScreen extends StatefulWidget {
  const LogSearchScreen({super.key});
  @override
  State<LogSearchScreen> createState() => _LogSearchScreenState();
}

class _LogSearchScreenState extends State<LogSearchScreen> {
  final _q = TextEditingController();
  List<LogHit>? _hits;
  bool _busy = false;

  Future<void> _run() async {
    if (_q.text.trim().isEmpty) return;
    setState(() => _busy = true);
    final hits = await ChatLog.search(_q.text);
    if (!mounted) return;
    setState(() {
      _hits = hits;
      _busy = false;
    });
  }

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hits = _hits;
    return Scaffold(
      appBar: AppBar(title: const Text('Search saved logs')),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: Row(children: [
            Expanded(
              child: TextField(
                controller: _q,
                autofocus: true,
                decoration: const InputDecoration(
                    isDense: true,
                    prefixIcon: Icon(Icons.search),
                    hintText: 'Word, nick or sentence'),
                onSubmitted: (_) => _run(),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton(onPressed: _run, child: const Text('Search')),
          ]),
        ),
        if (_busy) const LinearProgressIndicator(),
        Expanded(
          child: hits == null
              ? Center(
                  child: Text('Searches every chat saved on this computer.',
                      style: TextStyle(color: AppColors.muted)))
              : hits.isEmpty
                  ? Center(
                      child: Text('Nothing found.',
                          style: TextStyle(color: AppColors.muted)))
                  : SelectionArea(
                      child: ListView.separated(
                        itemCount: hits.length,
                        separatorBuilder: (_, __) => const Divider(height: 1),
                        itemBuilder: (_, i) {
                          final h = hits[i];
                          return ListTile(
                            dense: true,
                            title: Text(h.line,
                                style: TextStyle(
                                    fontFamily: Ui.fontFamily,
                                    fontSize: Ui.fontSize - 1)),
                            subtitle: Text('${h.network} · ${h.chat} · ${h.day}',
                                style: TextStyle(color: AppColors.brandLight)),
                          );
                        },
                      ),
                    ),
        ),
        if (hits != null && hits.length >= 300)
          Padding(
            padding: const EdgeInsets.all(8),
            child: Text('Showing the newest 300 results. Use more words to narrow it down.',
                style: TextStyle(color: AppColors.muted)),
          ),
      ]),
    );
  }
}

/// DCC file transfers (Linux).
class TransfersScreen extends StatelessWidget {
  const TransfersScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final d = context.watch<Dcc>();
    final list = d.transfers.reversed.toList();
    return Scaffold(
      appBar: AppBar(
        title: const Text('File transfers'),
        actions: [
          IconButton(
              tooltip: 'Open downloads folder',
              icon: const Icon(Icons.folder_open),
              onPressed: () async {
                final dir = await Dcc.downloadDir();
                await openLink(Uri.directory(dir.path).toString());
              }),
          IconButton(
              tooltip: 'Clear finished',
              icon: const Icon(Icons.cleaning_services_outlined),
              onPressed: d.clearFinished),
        ],
      ),
      body: list.isEmpty
          ? Center(
              child: Text(
                  'No transfers yet.\nRight-click a nick and choose "Send file…",\nor accept a file someone sends you.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppColors.muted)))
          : ListView(children: [
              for (final t in list)
                ListTile(
                  leading: Icon(t.incoming ? Icons.download : Icons.upload),
                  title: Text('${t.fileName}  ·  ${t.incoming ? 'from' : 'to'} ${t.nick}'),
                  subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const SizedBox(height: 4),
                        if (t.status == DccStatus.active)
                          LinearProgressIndicator(value: t.size > 0 ? t.progress : null),
                        const SizedBox(height: 4),
                        Text(_status(t)),
                      ]),
                  trailing: _actions(context, d, t),
                ),
            ]),
    );
  }

  String _status(DccTransfer t) {
    final size = t.size > 0 ? humanSize(t.size) : 'unknown size';
    switch (t.status) {
      case DccStatus.offered:
        return t.incoming ? 'Waiting for you to accept · $size' : 'Waiting for ${t.nick} to accept · $size';
      case DccStatus.active:
        return '${humanSize(t.bytes)} of $size  ${t.speed}';
      case DccStatus.done:
        return 'Done · $size${t.path != null && t.incoming ? ' · ${t.path}' : ''}';
      case DccStatus.cancelled:
        return 'Cancelled';
      case DccStatus.failed:
        return 'Failed: ${t.error ?? 'unknown error'}';
    }
  }

  Widget? _actions(BuildContext context, Dcc d, DccTransfer t) {
    if (t.status == DccStatus.offered && t.incoming) {
      return Row(mainAxisSize: MainAxisSize.min, children: [
        FilledButton(onPressed: () => d.accept(t.id), child: const Text('Accept')),
        const SizedBox(width: 8),
        OutlinedButton(onPressed: () => d.cancel(t.id), child: const Text('Decline')),
      ]);
    }
    if (t.status == DccStatus.offered || t.status == DccStatus.active) {
      return OutlinedButton(onPressed: () => d.cancel(t.id), child: const Text('Cancel'));
    }
    if (t.status == DccStatus.done && t.incoming && t.path != null) {
      return IconButton(
          tooltip: 'Open folder',
          icon: const Icon(Icons.folder_open),
          onPressed: () => openLink(Uri.directory(File(t.path!).parent.path).toString()));
    }
    return null;
  }
}
