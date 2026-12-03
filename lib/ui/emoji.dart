import 'package:flutter/material.dart';

import '../platform.dart';
import '../theme.dart';

/// :shortcode: → emoji, replaced when you send a message.
const emojiShortcodes = <String, String>{
  'smile': '😄', 'grin': '😁', 'joy': '😂', 'rofl': '🤣', 'wink': '😉',
  'blush': '😊', 'heart_eyes': '😍', 'kiss': '😘', 'yum': '😋', 'cool': '😎',
  'sunglasses': '😎', 'thinking': '🤔', 'neutral': '😐', 'eyeroll': '🙄',
  'smirk': '😏', 'sad': '😢', 'cry': '😭', 'angry': '😠', 'rage': '😡',
  'scream': '😱', 'sleepy': '😴', 'shush': '🤫', 'hug': '🤗', 'clown': '🤡',
  'skull': '💀', 'ghost': '👻', 'alien': '👽', 'robot': '🤖', 'poop': '💩',
  'thumbsup': '👍', '+1': '👍', 'thumbsdown': '👎', '-1': '👎', 'ok': '👌',
  'clap': '👏', 'wave': '👋', 'pray': '🙏', 'muscle': '💪', 'facepalm': '🤦',
  'shrug': '🤷', 'heart': '❤️', 'broken_heart': '💔', 'fire': '🔥',
  'star': '⭐', 'sparkles': '✨', 'tada': '🎉', 'party': '🥳', 'beer': '🍺',
  'beers': '🍻', 'coffee': '☕', 'pizza': '🍕', 'cake': '🎂', 'rocket': '🚀',
  'eyes': '👀', '100': '💯', 'check': '✅', 'x': '❌', 'warning': '⚠️',
  'question': '❓', 'zzz': '💤', 'penguin': '🐧', 'computer': '💻',
  'keyboard': '⌨️', 'lock': '🔒', 'key': '🔑', 'bug': '🐛', 'sun': '☀️',
  'moon': '🌙', 'rainbow': '🌈', 'pt': '🇵🇹', 'uk': '🇬🇧', 'br': '🇧🇷',
};

/// Replaces :shortcodes: with emoji.
String applyShortcodes(String text) => text.replaceAllMapped(
    RegExp(r':([a-z0-9_+\-]{1,20}):'),
    (m) => emojiShortcodes[m.group(1)] ?? m.group(0)!);

const _groups = <String, List<String>>{
  'Smileys': [
    '😀', '😃', '😄', '😁', '😆', '😅', '😂', '🤣', '😊', '😇', '🙂', '🙃', '😉', '😌',
    '😍', '🥰', '😘', '😋', '😛', '😜', '🤪', '😎', '🤓', '🥳', '🤩', '🤔', '🤨', '😐',
    '😑', '😶', '🙄', '😏', '😬', '😴', '🤤', '😪', '😷', '🤒', '🤯', '😵', '🥶', '🥵',
    '😢', '😭', '😤', '😠', '😡', '🤬', '😱', '😳', '🤗', '🤭', '🤫', '🤡', '💀', '👻',
  ],
  'Gestures': [
    '👍', '👎', '👌', '✌️', '🤞', '🤟', '🤘', '👋', '🤙', '👏', '🙌', '🙏', '💪', '🤝',
    '✊', '👊', '🫶', '👀', '🤦', '🤷', '🙋', '🙈', '🙉', '🙊',
  ],
  'Hearts': [
    '❤️', '🧡', '💛', '💚', '💙', '💜', '🖤', '🤍', '💔', '❣️', '💕', '💖', '💯', '✨',
    '🔥', '⭐', '🌟', '💥', '🎉', '🎊',
  ],
  'Things': [
    '☕', '🍺', '🍻', '🍷', '🍕', '🍔', '🍟', '🎂', '🍫', '🍿', '💻', '⌨️', '🖥️', '📱',
    '🐧', '🔒', '🔑', '🐛', '🚀', '⚽', '🎮', '🎵', '🎧', '📷', '☀️', '🌙', '🌈', '⚡',
  ],
  'Symbols': [
    '✅', '❌', '⚠️', '❓', '❗', '💤', '➡️', '⬅️', '⬆️', '⬇️', '🔴', '🟢', '🔵', '⚪',
    '🇵🇹', '🇬🇧', '🇧🇷', '🇺🇸', '🇪🇸', '🇫🇷', '🇩🇪', '🇮🇹',
  ],
};

/// Opens the emoji picker and returns the chosen emoji (or null).
Future<String?> pickEmoji(BuildContext context) {
  return showDialog<String>(
    context: context,
    barrierColor: Colors.black26,
    builder: (ctx) => Dialog(
      backgroundColor: AppColors.panel,
      alignment: Alignment.bottomLeft,
      insetPadding: Plat.desktop && MediaQuery.of(ctx).size.width > 900
          ? const EdgeInsets.fromLTRB(300, 24, 24, 80)
          : const EdgeInsets.all(16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: SizedBox(
        width: 380,
        height: 360,
        child: DefaultTabController(
          length: _groups.length,
          child: Column(children: [
            TabBar(
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              labelColor: AppColors.brandLight,
              indicatorColor: AppColors.accent,
              tabs: [for (final g in _groups.keys) Tab(text: g)],
            ),
            Expanded(
              child: TabBarView(children: [
                for (final list in _groups.values)
                  GridView.count(
                    crossAxisCount: 8,
                    padding: const EdgeInsets.all(8),
                    children: [
                      for (final e in list)
                        InkWell(
                          borderRadius: BorderRadius.circular(8),
                          onTap: () => Navigator.pop(ctx, e),
                          child: Center(
                              child: Text(e,
                                  style: const TextStyle(
                                      fontSize: 24, fontFamily: 'Noto Color Emoji'))),
                        ),
                    ],
                  ),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
              child: Text('Tip: type :smile: :thumbsup: :heart: :fire: … in your message',
                  style: TextStyle(fontSize: 11, color: AppColors.muted)),
            ),
          ]),
        ),
      ),
    ),
  );
}
