// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:math' show max, min;

import 'package:material_ui/material_ui.dart';

import '../../core/providers/map_places.dart';
import '../../l10n/generated/app_localizations.dart';
import 'map_layers.dart';

/// The icon of [layer]: in the list of the layers, and on the marker of
/// several of its places.
IconData layerIcon(PoiLayer layer) => switch (layer) {
  PoiLayer.toilets => Icons.wc_outlined,
  PoiLayer.fuel => Icons.local_gas_station_outlined,
  PoiLayer.charging => Icons.ev_station_outlined,
  PoiLayer.camping => Icons.cabin_outlined,
  PoiLayer.hotels => Icons.hotel_outlined,
  PoiLayer.attractions => Icons.attractions_outlined,
};

/// "Layers", with how many are on (F1.7). It opens their list, which stays
/// open while the user turns them on and off, and says what the layers find
/// in the area, where the places come from and what is missing.
class LayersButton extends StatefulWidget {
  /// Creates the button; [onToggle] turns a layer on or off.
  const LayersButton({
    required this.menu,
    required this.on,
    required this.onToggle,
    required this.onOpen,
    this.notice,
    super.key,
  });

  /// Opens and closes the list.
  final MenuController menu;

  /// The layers that are on.
  final Set<PoiLayer> on;

  /// Called with the layer the user taps in the list.
  final ValueChanged<PoiLayer> onToggle;

  /// Called when the list opens (true) and closes.
  final ValueChanged<bool> onOpen;

  /// What the layers say about the area, for the open list: it covers the
  /// place of the message on the map. Under the layers, which do not move.
  final Widget? notice;

  @override
  State<LayersButton> createState() => _LayersButtonState();
}

class _LayersButtonState extends State<LayersButton> {
  /// How wide the list may be.
  static const double _width = 320;

  bool _open = false;

  void _opened(bool open) {
    if (!mounted) return;
    setState(() => _open = open);
    widget.onOpen(open);
  }

  void _toggleMenu() {
    if (widget.menu.isOpen) return widget.menu.close();
    final button = context.findRenderObject()! as RenderBox;
    final left = button.localToGlobal(Offset.zero).dx;
    final last = MediaQuery.sizeOf(context).width - 8 - _width;
    // Under the button, but clear of the edge of the screen: on a phone the
    // package would put the list against it.
    widget.menu.open(
      position: Offset(max(8, min(left, last)) - left, button.size.height),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return PopScope(
      // The list is not a page of its own: "back" on Android closes it.
      canPop: !_open,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) widget.menu.close();
      },
      child: MenuAnchor(
        controller: widget.menu,
        semanticLabel: l10n.mapLayers,
        // Long names go to a new line on a narrow screen.
        crossAxisUnconstrained: false,
        style: const MenuStyle(
          maximumSize: WidgetStatePropertyAll(Size(_width, double.infinity)),
        ),
        onOpen: () => _opened(true),
        onClose: () => _opened(false),
        menuChildren: [
          for (final layer in PoiLayer.values)
            CheckboxMenuButton(
              key: Key('mapLayer-${layer.name}'),
              value: widget.on.contains(layer),
              closeOnActivate: false,
              trailingIcon: Icon(layerIcon(layer)),
              onChanged: (_) => widget.onToggle(layer),
              child: Text(l10n.mapLayer(layer.name)),
            ),
          ?widget.notice,
          const Divider(),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text(
              l10n.mapLayersSource,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
        // One with the button, which takes the focus: screen readers hear
        // the label also with Tab.
        child: MergeSemantics(
          child: Semantics(
            expanded: _open,
            label: l10n.mapLayersLabel(widget.on.length),
            child: TextButton.icon(
              key: const Key('mapLayers'),
              onPressed: _toggleMenu,
              icon: const Icon(Icons.layers_outlined),
              // The number beside the name: over the icon, large text would
              // cover both.
              label: ExcludeSemantics(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 6,
                  children: [
                    Flexible(child: Text(l10n.mapLayers)),
                    if (widget.on.isNotEmpty)
                      Badge.count(
                        count: widget.on.length,
                        backgroundColor: theme.colorScheme.primary,
                        textColor: theme.colorScheme.onPrimary,
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// What the layers say about the area on the map, under their button or in
/// their open list (F1.7): an empty map always says why.
class LayersNoticeLabel extends StatelessWidget {
  /// Creates the label of [notice].
  const LayersNoticeLabel(
    this.notice, {
    required this.onZoomIn,
    required this.onRetry,
    super.key,
  });

  /// What to say.
  final LayersNotice notice;

  /// Zooms in until the places show.
  final VoidCallback onZoomIn;

  /// Reads the places again.
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final text = Text(
      switch (notice) {
        LayersNotice.zoomIn => l10n.mapLayersZoomIn,
        LayersNotice.searching => l10n.mapLayersSearching,
        LayersNotice.none => l10n.mapLayersNone,
        LayersNotice.incomplete => l10n.mapLayersIncomplete,
      },
      style: notice == LayersNotice.zoomIn
          ? null
          : Theme.of(context).textTheme.labelMedium,
    );
    return Semantics(
      liveRegion: true,
      child: switch (notice) {
        LayersNotice.zoomIn => TextButton.icon(
          key: const Key('mapLayersZoomIn'),
          onPressed: onZoomIn,
          icon: const Icon(Icons.zoom_in_rounded),
          label: text,
        ),
        LayersNotice.incomplete => Padding(
          padding: const EdgeInsets.only(left: 12, right: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(child: text),
              TextButton(
                key: const Key('mapLayersRetry'),
                onPressed: onRetry,
                child: Text(l10n.retry),
              ),
            ],
          ),
        ),
        LayersNotice.searching || LayersNotice.none => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: text,
        ),
      },
    );
  }
}
