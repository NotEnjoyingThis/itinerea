// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:async';
import 'dart:ui' show AppExitResponse;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'core/settings/app_settings.dart';
import 'core/theme/app_theme.dart';
import 'core/widgets/messages.dart';
import 'features/trips/trips_home_screen.dart';
import 'l10n/generated/app_localizations.dart';

/// Root widget: wires language, theme and the first screen, and saves what is
/// being written before the app goes away.
class ItinereaApp extends ConsumerStatefulWidget {
  /// Creates the root widget.
  const ItinereaApp({super.key});

  @override
  ConsumerState<ItinereaApp> createState() => _ItinereaAppState();
}

class _ItinereaAppState extends ConsumerState<ItinereaApp> {
  final _navigator = GlobalKey<NavigatorState>();
  late final AppLifecycleListener _lifecycle;

  Messages get _messages => ref.read(messagesProvider);

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      // On Android the last word before the app is closed from the recent
      // ones, but also what the notifications cause.
      onInactive: () => _save(writing: true),
      onHide: () => _save(writing: false),
      onExitRequested: _close,
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  void _save({required bool writing}) {
    // What the question is about has just been tried.
    if (_messages.asking) return;
    unawaited(_messages.saveFields(writing: writing));
  }

  Future<AppExitResponse> _close() async {
    final context = _navigator.currentContext;
    final leaves = context == null || await _messages.leaveApp(context);
    return leaves ? AppExitResponse.exit : AppExitResponse.cancel;
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: _navigator,
      onGenerateTitle: (context) => AppLocalizations.of(context).appTitle,
      debugShowCheckedModeBanner: false,
      scaffoldMessengerKey: ref.watch(messagesProvider).key,
      locale: ref.watch(localeProvider),
      supportedLocales: AppLocalizations.supportedLocales,
      // Not AppLocalizations.localizationsDelegates: that list carries the
      // delegates of flutter_localizations, which do not serve the widgets of
      // the material_ui package. Its own delegates cover Material, Cupertino
      // and Widgets.
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      themeMode: ref.watch(themeModeProvider),
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      home: const TripsHomeScreen(),
    );
  }
}
