import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';

import '../models/course_hole_pin.dart';
import '../providers/hole_pins_provider.dart';
import '../services/location_service.dart';

const String esriWorldImageryUrlTemplate =
    'https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}';

const LatLng _defaultMapCenter = LatLng(36.5685, -121.9490);

/// Optional override for the [TileProvider] used by [HoleMapView].
///
/// Defaults to `null`, allowing `TileLayer` to use its standard network tile
/// provider in production while tests can inject an offline tile provider.
final holeMapTileProviderProvider = Provider<TileProvider?>((ref) => null);

enum _PinPlacementMode { none, setTee, setGreen }

class HoleMapView extends ConsumerStatefulWidget {
  final String courseKey;
  final int holeNumber;
  final int holePar;
  final int? holeYardage;
  final int? totalHoles;
  final double? fallbackLatitude;
  final double? fallbackLongitude;
  final VoidCallback? onBack;
  final VoidCallback? onPreviousHole;
  final VoidCallback? onNextHole;
  final VoidCallback? onOpenFullScorecard;
  final double bottomHudPadding;

  const HoleMapView({
    super.key,
    required this.courseKey,
    required this.holeNumber,
    required this.holePar,
    this.holeYardage,
    this.totalHoles,
    this.fallbackLatitude,
    this.fallbackLongitude,
    this.onBack,
    this.onPreviousHole,
    this.onNextHole,
    this.onOpenFullScorecard,
    this.bottomHudPadding = 16.0,
  });

  @override
  ConsumerState<HoleMapView> createState() => _HoleMapViewState();
}

class _HoleMapViewState extends ConsumerState<HoleMapView> {
  final MapController _mapController = MapController();
  StreamSubscription<GpsCoordinate>? _positionSubscription;

  LatLng? _playerPosition;
  String? _gpsStatusMessage;
  bool _gpsWarningDismissed = false;
  String? _pinErrorMessage;
  _PinPlacementMode _placementMode = _PinPlacementMode.none;
  bool _isSavingPin = false;
  bool _isMapReady = false;
  bool _hasCenteredForCurrentHole = false;

  @override
  void initState() {
    super.initState();
    _startGpsStream();
  }

  @override
  void didUpdateWidget(covariant HoleMapView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.holeNumber != widget.holeNumber ||
        oldWidget.courseKey != widget.courseKey) {
      setState(() {
        _placementMode = _PinPlacementMode.none;
        _pinErrorMessage = null;
        _hasCenteredForCurrentHole = false;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final pin = ref.read(
          holePinProvider((
            courseKey: widget.courseKey,
            holeNumber: widget.holeNumber,
          )),
        );
        _centerMapIfPossible(pin);
      });
    }
  }

  @override
  void dispose() {
    _positionSubscription?.cancel();
    _mapController.dispose();
    super.dispose();
  }

  void _startGpsStream() {
    _positionSubscription?.cancel();
    try {
      final stream = ref.read(locationServiceProvider).watchPosition();
      _positionSubscription = stream.listen(
        (coord) {
          if (!mounted) return;
          final nextPos = LatLng(coord.latitude, coord.longitude);
          final isFirstFix = _playerPosition == null;
          setState(() {
            _playerPosition = nextPos;
            _gpsStatusMessage = null;
            _gpsWarningDismissed = false;
          });
          if (isFirstFix && !_hasCenteredForCurrentHole && _isMapReady) {
            final pin = ref.read(
              holePinProvider((
                courseKey: widget.courseKey,
                holeNumber: widget.holeNumber,
              )),
            );
            if (pin == null || (!pin.hasGreen && !pin.hasTee)) {
              _moveCamera(nextPos, zoom: 17.5);
              _hasCenteredForCurrentHole = true;
            }
          }
        },
        onError: (Object error) {
          if (!mounted) return;
          final message = error is LocationException
              ? error.message
              : 'GPS unavailable';
          setState(() {
            _gpsStatusMessage = message;
          });
        },
      );
    } catch (_) {
      _gpsStatusMessage = 'GPS unavailable';
    }
  }

  LatLng _resolveInitialCenter(CourseHolePin? pin) {
    if (pin?.greenPosition != null && pin?.teePosition != null) {
      return LatLng(
        (pin!.greenLat! + pin.teeLat!) / 2,
        (pin.greenLng! + pin.teeLng!) / 2,
      );
    }
    if (pin?.greenPosition != null) return pin!.greenPosition!;
    if (pin?.teePosition != null) return pin!.teePosition!;
    if (_playerPosition != null) return _playerPosition!;
    if (widget.fallbackLatitude != null && widget.fallbackLongitude != null) {
      return LatLng(widget.fallbackLatitude!, widget.fallbackLongitude!);
    }
    return _defaultMapCenter;
  }

  void _moveCamera(LatLng target, {double zoom = 17.0}) {
    if (!_isMapReady) return;
    try {
      _mapController.move(target, zoom);
    } catch (_) {
      // Ignore if controller is not attached yet.
    }
  }

  void _centerMapIfPossible(CourseHolePin? pin) {
    if (!_isMapReady) return;
    if (pin != null && (pin.hasGreen || pin.hasTee)) {
      _moveCamera(_resolveInitialCenter(pin), zoom: 17.0);
      _hasCenteredForCurrentHole = true;
    } else if (_playerPosition != null) {
      _moveCamera(_playerPosition!, zoom: 17.5);
      _hasCenteredForCurrentHole = true;
    }
  }

  void _handleRecenter(CourseHolePin? pin) {
    final target =
        _playerPosition ??
        pin?.greenPosition ??
        pin?.teePosition ??
        (widget.fallbackLatitude != null && widget.fallbackLongitude != null
            ? LatLng(widget.fallbackLatitude!, widget.fallbackLongitude!)
            : _defaultMapCenter);
    _moveCamera(target, zoom: 17.5);
  }

  Future<void> _handleMapTap(TapPosition tapPosition, LatLng latLng) async {
    if (_placementMode == _PinPlacementMode.none || _isSavingPin) return;

    final mode = _placementMode;
    setState(() {
      _isSavingPin = true;
      _pinErrorMessage = null;
      _placementMode = _PinPlacementMode.none;
    });

    try {
      final notifier = ref.read(
        courseHolePinsProvider(widget.courseKey).notifier,
      );
      if (mode == _PinPlacementMode.setGreen) {
        await notifier.setGreenPin(
          holeNumber: widget.holeNumber,
          lat: latLng.latitude,
          lng: latLng.longitude,
        );
      } else {
        await notifier.setTeePin(
          holeNumber: widget.holeNumber,
          lat: latLng.latitude,
          lng: latLng.longitude,
        );
      }
      _hasCenteredForCurrentHole = true;
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _pinErrorMessage = 'Could not save pin. Try again.';
      });
    } finally {
      if (mounted) {
        setState(() => _isSavingPin = false);
      }
    }
  }

  void _togglePlacementMode(_PinPlacementMode mode) {
    setState(() {
      _pinErrorMessage = null;
      _placementMode = _placementMode == mode ? _PinPlacementMode.none : mode;
    });
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final pinsAsync = ref.watch(courseHolePinsProvider(widget.courseKey));
    final pin = pinsAsync.value?[widget.holeNumber];
    final tileProvider = ref.watch(holeMapTileProviderProvider);

    // Center once when saved pins finish loading for the current hole.
    ref.listen<AsyncValue<Map<int, CourseHolePin>>>(
      courseHolePinsProvider(widget.courseKey),
      (previous, next) {
        if (!_hasCenteredForCurrentHole && _isMapReady) {
          final loadedPin = next.value?[widget.holeNumber];
          if (loadedPin != null && (loadedPin.hasGreen || loadedPin.hasTee)) {
            _centerMapIfPossible(loadedPin);
          }
        }
      },
    );

    final teePos = pin?.teePosition;
    final greenPos = pin?.greenPosition;
    final lineOrigin = _playerPosition ?? teePos;

    final int? liveDistanceToGreen =
        (_playerPosition != null && greenPos != null)
        ? pin!.distanceToGreenYards(_playerPosition!)
        : null;
    final int? teeToGreenDistance = pin?.teeToGreenYards;

    final markers = <Marker>[
      if (teePos != null)
        Marker(
          key: const ValueKey('hole-map-tee-marker'),
          point: teePos,
          width: 40,
          height: 40,
          child: const IgnorePointer(child: _TeePinMarker()),
        ),
      if (greenPos != null)
        Marker(
          key: const ValueKey('hole-map-green-marker'),
          point: greenPos,
          width: 44,
          height: 44,
          alignment: Alignment.topCenter,
          child: const IgnorePointer(child: _GreenPinMarker()),
        ),
      if (_playerPosition != null)
        Marker(
          key: const ValueKey('hole-map-player-marker'),
          point: _playerPosition!,
          width: 28,
          height: 28,
          child: const IgnorePointer(child: _PlayerPositionMarker()),
        ),
    ];

    final polylines = <Polyline>[
      if (lineOrigin != null && greenPos != null) ...[
        Polyline(
          points: [lineOrigin, greenPos],
          strokeWidth: 5,
          color: Colors.black.withValues(alpha: 0.55),
        ),
        Polyline(
          points: [lineOrigin, greenPos],
          strokeWidth: 2.5,
          color: _playerPosition != null
              ? const Color(0xFF4CAF50)
              : Colors.white,
        ),
      ],
    ];

    final showGpsChip = _gpsStatusMessage != null && !_gpsWarningDismissed;
    final topSafePadding = MediaQuery.paddingOf(context).top;

    return Stack(
      children: [
        // 100% edge-to-edge satellite map behind status bar and overlays
        Positioned.fill(
          child: FlutterMap(
            mapController: _mapController,
            options: MapOptions(
              initialCenter: _resolveInitialCenter(pin),
              initialZoom: 17.0,
              minZoom: 3.0,
              maxZoom: 19.0,
              onMapReady: () {
                _isMapReady = true;
                _centerMapIfPossible(pin);
              },
              onTap: _handleMapTap,
            ),
            children: [
              TileLayer(
                urlTemplate: esriWorldImageryUrlTemplate,
                userAgentPackageName: 'com.scratch.golf',
                tileProvider: tileProvider,
              ),
              if (polylines.isNotEmpty) PolylineLayer(polylines: polylines),
              if (markers.isNotEmpty) MarkerLayer(markers: markers),
            ],
          ),
        ),

        // Floating Top Bar (inside SafeArea)
        Positioned(
          top: topSafePadding + 10,
          left: 12,
          right: 12,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                height: 52,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    if (widget.onBack != null)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: _CircularGlassButton(
                          icon: Icons.arrow_back,
                          tooltip: 'Back',
                          onPressed: widget.onBack!,
                        ),
                      ),
                    _TopHolePill(
                      holeNumber: widget.holeNumber,
                      holePar: widget.holePar,
                      holeYardage: widget.holeYardage,
                      onPreviousHole: widget.onPreviousHole,
                      onNextHole: widget.onNextHole,
                    ),
                  ],
                ),
              ),
              if (_placementMode != _PinPlacementMode.none) ...[
                const SizedBox(height: 8),
                _PlacementChip(
                  mode: _placementMode,
                  onCancel: () =>
                      setState(() => _placementMode = _PinPlacementMode.none),
                ),
              ],
              if (showGpsChip) ...[
                const SizedBox(height: 8),
                _DismissibleStatusChip(
                  key: const ValueKey('hole-map-gps-chip'),
                  icon: Icons.location_off,
                  text: _gpsStatusMessage!,
                  accentColor: const Color(0xFFFFB74D),
                  dismissTooltip: 'Dismiss GPS notice',
                  onDismiss: () => setState(() => _gpsWarningDismissed = true),
                ),
              ],
              if (_pinErrorMessage != null) ...[
                const SizedBox(height: 8),
                _DismissibleStatusChip(
                  icon: Icons.error_outline,
                  text: _pinErrorMessage!,
                  accentColor: colorScheme.error,
                  dismissTooltip: 'Dismiss error',
                  onDismiss: () => setState(() => _pinErrorMessage = null),
                ),
              ],
            ],
          ),
        ),

        // Bottom-Left Live Yardage Card
        Positioned(
          left: 12,
          bottom: widget.bottomHudPadding,
          child: _LiveYardageCard(
            liveDistanceToGreen: liveDistanceToGreen,
            teeToGreenDistance: teeToGreenDistance,
            hasGreenPin: greenPos != null,
            onTapSetFlag: greenPos == null
                ? () => _togglePlacementMode(_PinPlacementMode.setGreen)
                : null,
          ),
        ),

        // Right-Side Vertical Icon Rail
        Positioned(
          right: 12,
          bottom: widget.bottomHudPadding,
          child: _RightIconRail(
            isSetGreenActive: _placementMode == _PinPlacementMode.setGreen,
            isSetTeeActive: _placementMode == _PinPlacementMode.setTee,
            hasPlayerGps: _playerPosition != null,
            isBusy: _isSavingPin,
            onToggleSetGreen: () =>
                _togglePlacementMode(_PinPlacementMode.setGreen),
            onToggleSetTee: () =>
                _togglePlacementMode(_PinPlacementMode.setTee),
            onRecenter: () => _handleRecenter(pin),
            onOpenFullScorecard: widget.onOpenFullScorecard,
          ),
        ),
      ],
    );
  }
}

class _CircularGlassButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  const _CircularGlassButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xCC121212),
      shape: const CircleBorder(side: BorderSide(color: Color(0x2EFFFFFF))),
      elevation: 4,
      child: IconButton(
        tooltip: tooltip,
        icon: Icon(icon, color: Colors.white, size: 20),
        constraints: const BoxConstraints(minWidth: 42, minHeight: 42),
        onPressed: onPressed,
      ),
    );
  }
}

class _TopHolePill extends StatelessWidget {
  final int holeNumber;
  final int holePar;
  final int? holeYardage;
  final VoidCallback? onPreviousHole;
  final VoidCallback? onNextHole;

  const _TopHolePill({
    required this.holeNumber,
    required this.holePar,
    required this.holeYardage,
    required this.onPreviousHole,
    required this.onNextHole,
  });

  @override
  Widget build(BuildContext context) {
    final subtitle = holeYardage != null
        ? 'Par $holePar • $holeYardage yds'
        : 'Par $holePar';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xD9121212),
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: const Color(0x2EFFFFFF)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x66000000),
            blurRadius: 12,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            icon: Icon(
              Icons.chevron_left,
              size: 22,
              color: onPreviousHole != null ? Colors.white : Colors.white30,
            ),
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
            tooltip: 'Previous hole',
            onPressed: onPreviousHole,
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Hole $holeNumber',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                    height: 1.1,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                    color: Colors.white70,
                    height: 1.1,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            icon: Icon(
              Icons.chevron_right,
              size: 22,
              color: onNextHole != null ? Colors.white : Colors.white30,
            ),
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
            tooltip: 'Next hole',
            onPressed: onNextHole,
          ),
        ],
      ),
    );
  }
}

class _LiveYardageCard extends StatelessWidget {
  final int? liveDistanceToGreen;
  final int? teeToGreenDistance;
  final bool hasGreenPin;
  final VoidCallback? onTapSetFlag;

  const _LiveYardageCard({
    required this.liveDistanceToGreen,
    required this.teeToGreenDistance,
    required this.hasGreenPin,
    required this.onTapSetFlag,
  });

  @override
  Widget build(BuildContext context) {
    final String valueText;
    final String labelText;
    final Color labelColor;

    if (liveDistanceToGreen != null) {
      valueText = '${liveDistanceToGreen}y';
      labelText = 'TO GREEN';
      labelColor = const Color(0xFF4CAF50);
    } else if (teeToGreenDistance != null) {
      valueText = '${teeToGreenDistance}y';
      labelText = 'TEE → GREEN';
      labelColor = Colors.white70;
    } else if (hasGreenPin) {
      valueText = '--';
      labelText = 'NO GPS';
      labelColor = Colors.white60;
    } else {
      valueText = '--';
      labelText = 'Set Flag';
      labelColor = Colors.white70;
    }

    return Material(
      color: const Color(0xE0101010),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: Color(0x2EFFFFFF)),
      ),
      elevation: 6,
      shadowColor: const Color(0x99000000),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTapSetFlag,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 92),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  valueText,
                  key: const ValueKey('hole-map-distance-hud'),
                  style: const TextStyle(
                    fontSize: 32,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                    height: 1.0,
                    letterSpacing: -0.5,
                  ),
                ),
                const SizedBox(height: 4),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (!hasGreenPin) ...[
                      const Icon(
                        Icons.flag_outlined,
                        size: 12,
                        color: Color(0xFFEF5350),
                      ),
                      const SizedBox(width: 4),
                    ],
                    Text(
                      labelText,
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.7,
                        color: labelColor,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RightIconRail extends StatelessWidget {
  final bool isSetGreenActive;
  final bool isSetTeeActive;
  final bool hasPlayerGps;
  final bool isBusy;
  final VoidCallback onToggleSetGreen;
  final VoidCallback onToggleSetTee;
  final VoidCallback onRecenter;
  final VoidCallback? onOpenFullScorecard;

  const _RightIconRail({
    required this.isSetGreenActive,
    required this.isSetTeeActive,
    required this.hasPlayerGps,
    required this.isBusy,
    required this.onToggleSetGreen,
    required this.onToggleSetTee,
    required this.onRecenter,
    required this.onOpenFullScorecard,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey('hole-map-icon-rail'),
      padding: const EdgeInsets.symmetric(vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xE0101010),
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: const Color(0x2EFFFFFF)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x73000000),
            blurRadius: 12,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _RailIconButton(
            icon: Icons.flag,
            tooltip: 'Set Green',
            isActive: isSetGreenActive,
            activeColor: const Color(0xFFEF5350),
            iconColor: const Color(0xFFEF5350),
            onPressed: isBusy ? null : onToggleSetGreen,
          ),
          const _RailDivider(),
          _RailIconButton(
            icon: Icons.sports_golf,
            tooltip: 'Set Tee',
            isActive: isSetTeeActive,
            activeColor: const Color(0xFF4CAF50),
            iconColor: const Color(0xFF4CAF50),
            onPressed: isBusy ? null : onToggleSetTee,
          ),
          const _RailDivider(),
          _RailIconButton(
            icon: Icons.my_location,
            tooltip: 'Center map',
            iconColor: hasPlayerGps ? const Color(0xFF42A5F5) : Colors.white70,
            onPressed: onRecenter,
          ),
          if (onOpenFullScorecard != null) ...[
            const _RailDivider(),
            _RailIconButton(
              icon: Icons.grid_view_rounded,
              tooltip: 'Full Scorecard',
              iconColor: Colors.white,
              onPressed: onOpenFullScorecard,
            ),
          ],
        ],
      ),
    );
  }
}

class _RailDivider extends StatelessWidget {
  const _RailDivider();

  @override
  Widget build(BuildContext context) {
    return Container(width: 24, height: 1, color: const Color(0x24FFFFFF));
  }
}

class _RailIconButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final bool isActive;
  final Color? activeColor;
  final Color iconColor;
  final VoidCallback? onPressed;

  const _RailIconButton({
    required this.icon,
    required this.tooltip,
    this.isActive = false,
    this.activeColor,
    required this.iconColor,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(3),
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: isActive ? activeColor : Colors.transparent,
        ),
        child: IconButton(
          tooltip: tooltip,
          icon: Icon(
            icon,
            size: 20,
            color: isActive ? Colors.white : iconColor,
          ),
          constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
          padding: EdgeInsets.zero,
          onPressed: onPressed,
        ),
      ),
    );
  }
}

class _PlacementChip extends StatelessWidget {
  final _PinPlacementMode mode;
  final VoidCallback onCancel;

  const _PlacementChip({required this.mode, required this.onCancel});

  @override
  Widget build(BuildContext context) {
    final isGreen = mode == _PinPlacementMode.setGreen;
    final accent = isGreen ? const Color(0xFFEF5350) : const Color(0xFF4CAF50);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: const Color(0xEB121212),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: accent, width: 1.5),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            isGreen ? Icons.flag : Icons.sports_golf,
            color: accent,
            size: 16,
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              isGreen
                  ? 'Tap map to place Green pin'
                  : 'Tap map to place Tee pin',
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: Colors.white,
              ),
            ),
          ),
          const SizedBox(width: 6),
          GestureDetector(
            onTap: onCancel,
            child: const Icon(Icons.close, size: 16, color: Colors.white70),
          ),
        ],
      ),
    );
  }
}

class _DismissibleStatusChip extends StatelessWidget {
  final IconData icon;
  final String text;
  final Color accentColor;
  final String dismissTooltip;
  final VoidCallback onDismiss;

  const _DismissibleStatusChip({
    super.key,
    required this.icon,
    required this.text,
    required this.accentColor,
    required this.dismissTooltip,
    required this.onDismiss,
  });

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 320),
      child: Container(
        padding: const EdgeInsets.only(left: 10, right: 4, top: 4, bottom: 4),
        decoration: BoxDecoration(
          color: const Color(0xD9121212),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: accentColor.withValues(alpha: 0.55)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: accentColor),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11, color: Colors.white),
              ),
            ),
            IconButton(
              tooltip: dismissTooltip,
              icon: const Icon(Icons.close, size: 14, color: Colors.white70),
              padding: EdgeInsets.zero,
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
              onPressed: onDismiss,
            ),
          ],
        ),
      ),
    );
  }
}

class _PlayerPositionMarker extends StatelessWidget {
  const _PlayerPositionMarker();

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: const Color(0xFF2196F3).withValues(alpha: 0.28),
      ),
      alignment: Alignment.center,
      child: Container(
        width: 14,
        height: 14,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: const Color(0xFF2196F3),
          border: Border.all(color: Colors.white, width: 2.5),
          boxShadow: const [BoxShadow(color: Color(0x80000000), blurRadius: 4)],
        ),
      ),
    );
  }
}

class _TeePinMarker extends StatelessWidget {
  const _TeePinMarker();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        width: 30,
        height: 30,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: const Color(0xFF2E7D32),
          border: Border.all(color: Colors.white, width: 2),
          boxShadow: const [BoxShadow(color: Color(0x80000000), blurRadius: 6)],
        ),
        alignment: Alignment.center,
        child: const Text(
          'T',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.bold,
            color: Colors.white,
          ),
        ),
      ),
    );
  }
}

class _GreenPinMarker extends StatelessWidget {
  const _GreenPinMarker();

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: const Color(0xFFEF5350),
            border: Border.all(color: Colors.white, width: 2),
            boxShadow: const [
              BoxShadow(color: Color(0x80000000), blurRadius: 6),
            ],
          ),
          alignment: Alignment.center,
          child: const Icon(Icons.flag, size: 18, color: Colors.white),
        ),
        Container(
          width: 3,
          height: 8,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
      ],
    );
  }
}
