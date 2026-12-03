import 'package:flutter/material.dart';

/// Lets the app close open screens (settings, dialogs) from anywhere.
final GlobalKey<NavigatorState> navKey = GlobalKey<NavigatorState>();

/// Lets the app show banners (for example "someone wrote to you in #channel").
final GlobalKey<ScaffoldMessengerState> messengerKey =
    GlobalKey<ScaffoldMessengerState>();
