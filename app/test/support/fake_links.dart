// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:async';

import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:itinerea/core/net/open_link.dart';
import 'package:url_launcher/url_launcher.dart' show LaunchMode;

/// The system that opens links, for tests: it keeps what the app gave it and
/// answers as told.
class FakeLinks {
  /// The links the app gave to the system, in order, as text.
  final opened = <String>[];

  /// The modes they were given with.
  final modes = <LaunchMode>[];

  /// False: no app takes the links.
  bool works = true;

  /// True: the platform throws instead of answering false.
  bool throws = false;

  /// Set: the system answers only when this completes.
  Completer<void>? waits;

  /// Puts it in place of the real system.
  Override get override => linkLauncherProvider.overrideWithValue(launch);

  /// Takes the place of `launchUrl`.
  Future<bool> launch(
    Uri link, {
    LaunchMode mode = LaunchMode.platformDefault,
  }) async {
    opened.add(link.toString());
    modes.add(mode);
    await waits?.future;
    if (throws) throw PlatformException(code: 'open_error');
    return works;
  }
}
