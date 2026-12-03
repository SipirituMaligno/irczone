import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/purchase_service.dart';

Future<void> showUpgradeSheet(BuildContext context) {
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => const _UpgradeSheet(),
  );
}

class _UpgradeSheet extends StatelessWidget {
  const _UpgradeSheet();

  @override
  Widget build(BuildContext context) {
    final p = context.watch<PurchaseService>();
    final t = Theme.of(context).textTheme;
    if (p.unlocked) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Text('Multi-network is unlocked. Thank you!'),
      );
    }
    return Padding(
      padding: EdgeInsets.fromLTRB(
          24, 8, 24, 24 + MediaQuery.of(context).viewInsets.bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Upgrade to Multi-network', style: t.titleLarge),
          const SizedBox(height: 8),
          const Text(
              'The free version connects to irc.irczone.org only. Upgrade to '
              'connect to any IRC network you choose.'),
          const SizedBox(height: 12),
          const Text('• Add unlimited networks'),
          const Text('• One-time payment, yours for life'),
          const Text('• Free security updates for everyone'),
          if (p.message != null) ...[
            const SizedBox(height: 8),
            Text(p.message!,
                style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ],
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: p.buy,
              child: Text('Upgrade for ${p.priceLabel} – lifetime'),
            ),
          ),
          Center(
            child: TextButton(
                onPressed: p.restore, child: const Text('Restore purchase')),
          ),
        ],
      ),
    );
  }
}
