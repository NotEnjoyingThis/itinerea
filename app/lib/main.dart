// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:ui' show PlatformDispatcher;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'core/theme/font_licenses.dart';
import 'features/map/trip_map.dart';

void main() {
  registerFontLicenses();
  // Only the map loads stopped on purpose count as handled; every other
  // error goes on as before.
  PlatformDispatcher.instance.onError = (error, _) => isCancelledMapLoad(error);
  runApp(const ProviderScope(child: ItinereaApp()));
}
