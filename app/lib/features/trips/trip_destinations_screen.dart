// SPDX-License-Identifier: GPL-3.0-or-later

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models/ids.dart';
import '../../core/theme/window_size.dart';
import '../../core/widgets/messages.dart';
import '../../l10n/generated/app_localizations.dart';
import 'destinations_editor.dart';
import 'trip_providers.dart';

/// Changes the destinations of a trip (F1.1): every change is saved at once.
///
/// It touches nothing else of the trip: stops, days, routes and time zone
/// stay as they are.
class TripDestinationsScreen extends ConsumerStatefulWidget {
  /// Creates the screen for the trip [tripId].
  const TripDestinationsScreen({required this.tripId, super.key});

  /// Trip whose destinations change.
  final EntityId tripId;

  @override
  ConsumerState<TripDestinationsScreen> createState() =>
      _TripDestinationsScreenState();
}

class _TripDestinationsScreenState
    extends ConsumerState<TripDestinationsScreen> {
  final _field = TextEditingController();

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final provider = tripDestinationsProvider(widget.tripId);
    final destinations = ref.watch(provider).value;
    // Read now: "Restore" uses them also once this screen is closed.
    final changes = ref.read(provider.notifier);

    return Scaffold(
      appBar: AppBar(title: Text(l10n.tripDestinations)),
      body: SafeArea(
        child: destinations == null
            ? const Center(child: CircularProgressIndicator())
            : Align(
                alignment: Alignment.topCenter,
                child: SingleChildScrollView(
                  padding: EdgeInsets.all(WindowSize.of(context).margin)
                      .copyWith(bottom: messageRoom(context)),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 520),
                    child: DestinationsEditor(
                      destinations: destinations,
                      field: _field,
                      onEdit: changes.change,
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}
