import 'package:flutter/material.dart';

import '../theme.dart';

/// One titled section: a paragraph and/or a list of points.
class _Sec {
  final String title;
  final String? text;
  final List<String> points;
  const _Sec(this.title, {this.text, this.points = const []});
}

const _updated = 'Last updated: 3 December 2026';

const _rulesIntro =
    'IRCzone is a free, non-profit IRC community. By connecting to irc.irczone.org '
    'or using the IRCzone app, you agree to these rules. Abuse is not tolerated. '
    'The staff can warn, mute, kick or ban anyone who breaks them, without notice.';

const _rules = <_Sec>[
  _Sec('1. Respect everyone', points: [
    'No harassment, bullying, threats, stalking or personal attacks.',
    'No hate speech or discrimination based on race, ethnicity, nationality, religion, gender, sexual orientation, disability or age.',
    'Disagree with ideas, not with people. Keep arguments out of public channels.',
  ]),
  _Sec('2. No spam or flooding', points: [
    'No flooding (many lines or repeated messages in a short time).',
    'No advertising, mass messaging or unsolicited private messages.',
    'No inviting people to other networks or channels without their consent.',
  ]),
  _Sec('3. Content', points: [
    'Nothing illegal: no piracy, malware, scams, phishing or sharing of other people\'s private information.',
    'No sexual content involving minors, ever. It is reported to the authorities.',
    'No pornographic, gory or shocking content in public channels.',
    'Only send files (DCC) to people who asked for them.',
  ]),
  _Sec('4. Nicknames and identity', points: [
    'No offensive nicknames, and no pretending to be staff or another person.',
    'Register your nick with /msg NickServ REGISTER password email to protect it.',
  ]),
  _Sec('5. Channels, bots and the network', points: [
    'Channel owners set their own extra rules; follow them in their channel.',
    'Bots are only allowed with permission from the IRCzone staff.',
    'No attacks on the network, its servers or its users (DDoS, exploits, clones, ban evasion).',
    'IRCzone has an AI assistant bot (nick IRCzone). It is not a person, it cannot take action against anyone, and you should not share personal information with it.',
  ]),
  _Sec('6. Age', text: 'You must be at least 18 years old to use IRCzone.'),
  _Sec('7. Reporting abuse', points: [
    'In the IRCzone app: right-click a nick (or press and hold on a phone) and choose "Report to IRCzone staff", or "Ignore" to stop seeing their messages.',
    'From any IRC program: join #HelpZone and tell an operator, or type /ignore nick.',
    'We review reports as soon as possible and act within 24 hours.',
  ]),
  _Sec('8. Consequences',
      text: 'Depending on how serious it is: a warning, a kick, a temporary ban or a permanent '
          'ban from a channel or from the whole network. Serious illegal content is reported '
          'to the authorities.'),
  _Sec('Contact',
      text: 'Questions or appeals: join #HelpZone on irc.irczone.org, or email admin@irczone.org.'),
];

const _privacyIntro =
    'In short: the IRCzone app has no accounts, no tracking, no ads and no analytics. '
    'Your settings and chat logs stay on your device. What you say in chat is sent to the '
    'IRC networks you connect to, as with any IRC program.';

const _privacy = <_Sec>[
  _Sec('Who this covers',
      text: 'The IRCzone app (iPhone, iPad, Mac, Android and Linux) and the IRCzone IRC '
          'network (irc.irczone.org), both run by IRCzone.org.'),
  _Sec('1. What stays on your device', points: [
    'Settings: your nick, channels, networks, theme, aliases and ignore list.',
    'Passwords: on phones the nick password is kept in memory only and forgotten when you sign out. On Linux, if you tick "Remember password", it is saved in your system keyring (GNOME Keyring or KWallet), never in a plain file.',
    'Chat logs: only if "Save chat logs" is on (on by default on Linux, off on phones). They are plain text files on your device. We never receive them.',
    'Downloaded files (DCC) are saved in your Downloads/IRCzone folder.',
    'Deleting the app, or signing out and turning off logs, removes this data.',
  ]),
  _Sec('2. What is sent over the internet', points: [
    'IRC networks: when you connect, the server receives your IP address, nick and anything you type. Messages in channels are seen by everyone in that channel. Each network you add has its own privacy rules.',
    'Link previews (can be turned off in Settings): when someone posts a link, the app opens that web page to show a title and picture, so that website sees your IP address.',
    'File transfers (DCC): the other person\'s program connects directly to yours, so they can see your IP address. Only accept files from people you trust.',
    'Notifications are shown by your device. No push server is used.',
  ]),
  _Sec('3. Purchases',
      text: 'The optional multi-network upgrade (iPhone, iPad, Mac, Android) is processed entirely '
          'by Apple or Google. We never see your payment details. The Linux version is free.'),
  _Sec('4. The IRCzone network', points: [
    'Like every IRC network, our server keeps short technical logs (connection times, IP addresses and nicks) to protect the network against abuse. These are kept for a limited time and only seen by the IRCzone staff.',
    'If you register a nick, NickServ stores your nick, an encrypted password and the email you give.',
    'The IRCzone assistant bot (nick IRCzone) uses an AI service (Google Gemini) to answer. Only the messages you send to the bot, or that mention its name, and a few recent lines of the channel for context, are sent to that service. Don\'t share personal information with it.',
    'We do not sell or share your data with anyone, except when required by law.',
  ]),
  _Sec('5. Children',
      text: 'IRCzone is only for adults (18 and over). It is not meant for children, and we do not knowingly collect their data.'),
  _Sec('6. Your rights',
      text: 'You can ask us what data the IRCzone network holds about you, or ask us to delete it '
          '(for example, your registered nick). Write to the contact below.'),
  _Sec('Contact', text: 'Email admin@irczone.org, or join #HelpZone on irc.irczone.org.'),
];

class RulesScreen extends StatelessWidget {
  const RulesScreen({super.key});
  @override
  Widget build(BuildContext context) =>
      const _LegalPage(title: 'IRCzone rules', intro: _rulesIntro, sections: _rules);
}

class PrivacyScreen extends StatelessWidget {
  const PrivacyScreen({super.key});
  @override
  Widget build(BuildContext context) =>
      const _LegalPage(title: 'Privacy policy', intro: _privacyIntro, sections: _privacy);
}

class _LegalPage extends StatelessWidget {
  final String title;
  final String intro;
  final List<_Sec> sections;
  const _LegalPage({required this.title, required this.intro, required this.sections});

  @override
  Widget build(BuildContext context) {
    final body = TextStyle(fontSize: 15, height: 1.55, color: AppColors.text);
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: SelectionArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 780),
            child: ListView(padding: const EdgeInsets.fromLTRB(20, 20, 20, 40), children: [
              Text(_updated, style: TextStyle(color: AppColors.muted, fontSize: 13)),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppColors.panel,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: AppColors.accent, width: 2.5),
                ),
                child: Text(intro, style: body),
              ),
              for (final s in sections) ...[
                const SizedBox(height: 24),
                Row(children: [
                  Container(
                    width: 5,
                    height: 22,
                    decoration: BoxDecoration(
                        color: AppColors.accent, borderRadius: BorderRadius.circular(3)),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(s.title,
                        style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: AppColors.text)),
                  ),
                ]),
                const SizedBox(height: 8),
                if (s.text != null) Text(s.text!, style: body),
                for (final pt in s.points)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 8, right: 10, left: 4),
                        child: Icon(Icons.circle, size: 6, color: AppColors.brandLight),
                      ),
                      Expanded(child: Text(pt, style: body)),
                    ]),
                  ),
              ],
            ]),
          ),
        ),
      ),
    );
  }
}
