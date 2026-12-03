import 'package:flutter/material.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:provider/provider.dart';

import 'irc/dcc.dart';
import 'nav.dart';
import 'platform.dart';
import 'services/background.dart';
import 'services/desktop.dart';
import 'services/notifier.dart';
import 'services/purchase_service.dart';
import 'state/app_state.dart';
import 'theme.dart';
import 'ui/home_screen.dart';
import 'ui/settings_screens.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (Plat.mobile) {
    FlutterForegroundTask.initCommunicationPort();
  }
  BackgroundService.init();
  await Desktop.instance.init();
  await Notifier.init();
  final purchases = PurchaseService();
  final state = AppState(purchases);
  runApp(MultiProvider(
    providers: [
      ChangeNotifierProvider.value(value: purchases),
      ChangeNotifierProvider.value(value: state),
      ChangeNotifierProvider.value(value: Dcc.instance),
    ],
    child: const IrczoneApp(),
  ));
  state.init();
}

class IrczoneApp extends StatelessWidget {
  const IrczoneApp({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    return MaterialApp(
      navigatorKey: navKey,
      scaffoldMessengerKey: messengerKey,
      title: 'IRCzone',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      darkTheme: buildTheme(),
      themeMode: Ui.p.brightness == Brightness.dark ? ThemeMode.dark : ThemeMode.light,
      home: !s.ready
          ? const Scaffold(body: Center(child: CircularProgressIndicator()))
          : s.hasNick
              ? (Plat.mobile
                  ? const WithForegroundTask(child: HomeScreen())
                  : const HomeScreen())
              : const NickScreen(),
    );
  }
}
