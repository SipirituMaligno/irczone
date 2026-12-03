# IRCzone – IRC client for iPhone, iPad, Mac, Android and Linux

One Flutter codebase, one store listing, two tiers:

| | Free | Multi-network (£5.00 one-time, lifetime) |
|---|---|---|
| irc.irczone.org:6697 (TLS) | yes | yes |
| Other networks | prompts upgrade | unlimited |
| Background connection + mention/PM notifications | yes | yes |
| Channel list, user list | yes | yes |
| Security updates | free | free |

The paid tier is a **non-consumable in-app purchase** (`irczone_multinet_lifetime`)
inside the same app, so a single App Store + Play Store listing under IRCzone.org covers both.

## Set up

```bash
flutter create --org org.irczone --project-name irczone .   # generates android/ and ios/
flutter pub get
flutter test
flutter run
```

`flutter create .` keeps the `lib/`, `test/` and `pubspec.yaml` in this folder.

### Android – `android/app/src/main/AndroidManifest.xml`

Inside `<manifest>`:

```xml
<uses-permission android:name="android.permission.INTERNET"/>
<uses-permission android:name="android.permission.POST_NOTIFICATIONS"/>
<uses-permission android:name="android.permission.WAKE_LOCK"/>
<uses-permission android:name="android.permission.FOREGROUND_SERVICE"/>
<uses-permission android:name="android.permission.FOREGROUND_SERVICE_DATA_SYNC"/>
```

Inside `<application>`:

```xml
<service
    android:name="com.pravera.flutter_foreground_task.service.ForegroundService"
    android:foregroundServiceType="dataSync"
    android:exported="false"/>
```

Set `minSdkVersion 23` in `android/app/build.gradle`.

### iOS – `ios/Runner/Info.plist`

```xml
<key>UIBackgroundModes</key>
<array><string>fetch</string><string>processing</string></array>
```

Enable the **In-App Purchase** capability in Xcode.

## Store products (both stores)

- Product id: `irczone_multinet_lifetime`
- Type: non-consumable / one-time (managed) product
- Price: £5.00 (GBP tier)
- Listing/publisher: IRCzone.org

## Important: background connections on iOS

Android keeps the IRC socket alive through a foreground service (a persistent
notification is mandatory there). **iOS does not allow an app to hold a TCP
socket open in the background** – it is suspended within seconds/minutes. To get
reliable "your nick was mentioned" notifications on iPhones you need a
server-side component, e.g. a small push relay on irc.irczone.org (or a ZNC-style
bouncer) that stays connected and sends APNs/FCM pushes to the app. That is the
same approach IRCCloud uses. The app side (notifications permission, local
notification display) is ready; the relay is a separate backend piece.

## Before release

- Verify purchase receipts server-side (see note in `purchase_service.dart`).
- Add a privacy policy URL (required by both stores).
- Add app icons / splash (`flutter_launcher_icons`).
- Test against irc.irczone.org: nick collisions, reconnect, long-lived sessions.

## Layout

```
lib/irc/irc_message.dart        IRC line parser
lib/irc/irc_connection.dart     TLS socket, registration, channels, users, reconnect, mentions
lib/state/app_state.dart        networks, free/paid gating, lifecycle
lib/services/purchase_service.dart  £5 lifetime unlock + restore
lib/services/background.dart    Android foreground service
lib/services/notifier.dart      local notifications
lib/ui/*                        nick screen, chat, drawers (channels / users), settings, upgrade sheet
```

## Linux version (free for every network)

Same code as the phone and Mac apps. On Linux there is no store and no
paywall: every network is free. Extra desktop features:

- Tray icon; closing the window keeps you connected (Quit from the tray)
- Desktop notifications for mentions and private messages
- Saved chat logs (one file per chat per day) and full-text search (Ctrl+Shift+F)
- Themes (IRCzone Dark, Midnight, Deep Navy, IRCzone Light), text size, monospace,
  timestamps and join/part toggles
- mIRC colours and bold, clickable links, Tab nick completion, ↑/↓ input history,
  keyboard shortcuts (menu > Keyboard shortcuts)
- Per-network nick, SASL login, server password (ZNC), commands on connect,
  self-signed certificates for your own bouncer
- Aliases (/alias), saved ignore list, report a user
- DCC file transfers (accept/decline, progress, send with right-click > Send file…)
- Passwords are stored in the system keyring, never in plain files

### Build on Linux (Debian, Ubuntu, Kali…)

```bash
sudo apt install -y clang cmake ninja-build pkg-config libgtk-3-dev liblzma-dev \
  libayatana-appindicator3-dev libsecret-1-dev libjsoncpp-dev libnotify-dev
flutter create --org org.irczone --project-name irczone --platforms=linux .
python3 tool/patch_platforms.py
flutter pub get
flutter run -d linux                 # try it
flutter build linux --release        # release build
bash linux_packaging/package.sh      # .tar.gz, .deb and AppImage in dist/
```

### Publishing on Linux

GitHub Actions (`.github/workflows/build.yml`) builds the tar.gz, .deb,
AppImage, Snap and Flatpak on every push; tagging a version (`v1.1.0`)
attaches them to a GitHub release.

- **Snap Store:** `snapcraft register irczone`, then `snapcraft upload --release=stable irczone_*.snap`
- **Flathub:** submit `linux_packaging/org.irczone.irczone.yml` as a new app at
  github.com/flathub/flathub (they review it). Needs real screenshots and the
  final licence in `org.irczone.irczone.metainfo.xml`.
- **.deb / AppImage:** offer the files from the GitHub release or irczone.org.

## App Store review notes (iPhone / Mac)

- Unused background modes were removed (rejected under guideline 2.5.4).
- Chat apps must let users report and block abusive users and agree to
  rules (guideline 1.2): right-click/press-and-hold a nick > Report / Ignore,
  and the first screen links to the IRCzone rules (`kRulesUrl`).
- Set real pages for `kRulesUrl` and `kPrivacyUrl` in `lib/ui/settings_screens.dart`
  and the report destination `kReportTarget` in `lib/ui/home_screen.dart`.
