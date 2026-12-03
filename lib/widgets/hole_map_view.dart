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
  final VoidCallback? onPreviousHole;
  final VoidCallback? onNextHole;
  final double? controlsBottomPadding;
  final Widget? bottomOverlay;

  const HoleMapView({
    super.key,
    required this.courseKey,
    required this.holeNumber,
    required this.holePar,
    this.holeYardage,
    this.totalHoles,
    this.fallbackLatitude,
    this.fallbackLongitude,
    this.onPreviousHole,
    this.onNextHole,
    this.controlsBottomPadding,
    this.bottomOverlay,
  });

  @override
  ConsumerState<HoleMapView> createState() => _HoleMapViewState();
}

class _HoleMapViewState extends ConsumerState<HoleMapView> {
  final MapController _mapController = MapController();
  StreamSubscription<GpsCoordinate>? _positionSubscription;

  LatLng? _playerPosition;
  String? _gpsStatusMessage;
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
              : 'Live GPS unavailable — you can still view and place pins.';
          setState(() {
            _gpsStatusMessage = message;
          });
        },
      );
    } catch (_) {
      _gpsStatusMessage =
          'Live GPS unavailable — you can still view and place pins.';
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
        _pinErrorMessage = 'Could not save pin. Please try again.';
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

    return Stack(
      children: [
        FlutterMap(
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

        // Top Live Distance HUD + Hole switcher
        Positioned(
          top: 12,
          left: 12,
          right: 12,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _LiveDistanceHud(
                holeNumber: widget.holeNumber,
                holePar: widget.holePar,
                holeYardage: widget.holeYardage,
                totalHoles: widget.totalHoles,
                liveDistanceToGreen: liveDistanceToGreen,
                teeToGreenDistance: teeToGreenDistance,
                hasGreenPin: greenPos != null,
                onPreviousHole: widget.onPreviousHole,
                onNextHole: widget.onNextHole,
              ),
              if (_placementMode != _PinPlacementMode.none) ...[
                const SizedBox(height: 8),
                _PlacementBanner(
                  mode: _placementMode,
                  onCancel: () =>
                      setState(() => _placementMode = _PinPlacementMode.none),
                ),
              ],
              if (_gpsStatusMessage != null) ...[
                const SizedBox(height: 8),
                _StatusPill(
                  icon: Icons.location_off,
                  text: _gpsStatusMessage!,
                  accentColor: const Color(0xFFFFB74D),
                ),
              ],
              if (_pinErrorMessage != null) ...[
                const SizedBox(height: 8),
                _StatusPill(
                  icon: Icons.error_outline,
                  text: _pinErrorMessage!,
                  accentColor: colorScheme.error,
                ),
              ],
            ],
          ),
        ),

        // Right-side floating pin placement & recenter controls
        Positioned(
          right: 12,
          bottom:
              widget.controlsBottomPadding ??
              (widget.bottomOverlay != null ? 92 : 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              _MapControlButton(
                icon: Icons.flag,
                label: 'Set Green',
                isActive: _placementMode == _PinPlacementMode.setGreen,
                activeColor: const Color(0xFFEF5350),
                isBusy: _isSavingPin,
                onPressed: () =>
                    _togglePlacementMode(_PinPlacementMode.setGreen),
              ),
              const SizedBox(height: 8),
              _MapControlButton(
                icon: Icons.sports_golf,
                label: 'Set Tee',
                isActive: _placementMode == _PinPlacementMode.setTee,
                activeColor: const Color(0xFF4CAF50),
                isBusy: _isSavingPin,
                onPressed: () => _togglePlacementMode(_PinPlacementMode.setTee),
              ),
              const SizedBox(height: 8),
              Material(
                color: const Color(0xE6141414),
                shape: const CircleBorder(
                  side: BorderSide(color: Color(0xFF2E2E2E)),
                ),
                elevation: 4,
                child: IconButton(
                  tooltip: 'Center map',
                  icon: Icon(
                    Icons.my_location,
                    color: _playerPosition != null
                        ? const Color(0xFF42A5F5)
                        : Colors.white70,
                  ),
                  onPressed: () => _handleRecenter(pin),
                ),
              ),
            ],
          ),
        ),

        // Optional docked bottom overlay
        if (widget.bottomOverlay != null)
          Positioned(
            left: 12,
            right: 12,
            bottom: 12,
            child: widget.bottomOverlay!,
          ),
      ],
    );
  }
}

class _LiveDistanceHud extends StatelessWidget {
  final int holeNumber;
  final int holePar;
  final int? holeYardage;
  final int? totalHoles;
  final int? liveDistanceToGreen;
  final int? teeToGreenDistance;
  final bool hasGreenPin;
  final VoidCallback? onPreviousHole;
  final VoidCallback? onNextHole;

  const _LiveDistanceHud({
    required this.holeNumber,
    required this.holePar,
    required this.holeYardage,
    required this.totalHoles,
    required this.liveDistanceToGreen,
    required this.teeToGreenDistance,
    required this.hasGreenPin,
    required this.onPreviousHole,
    required this.onNextHole,
  });

  @override
  Widget build(BuildContext context) {
    final String? distanceText;
    final String subtitleText;

    if (liveDistanceToGreen != null) {
      distanceText = '$liveDistanceToGreen yds';
      subtitleText = 'TO GREEN';
    } else if (teeToGreenDistance != null) {
      distanceText = '$teeToGreenDistance yds';
      subtitleText = 'TEE → GREEN';
    } else if (hasGreenPin) {
      distanceText = null;
      subtitleText = 'Waiting for GPS or Tee pin';
    } else {
      distanceText = null;
      subtitleText = 'Tap Set Green to drop flag';
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xE60A0A0A),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFF2E2E2E)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x66000000),
            blurRadius: 10,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        children: [
          if (onPreviousHole != null || onNextHole != null)
            IconButton(
              icon: Icon(
                Icons.chevron_left,
                color: onPreviousHole != null ? Colors.white : Colors.white30,
              ),
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
              tooltip: 'Previous hole',
              onPressed: onPreviousHole,
            ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  totalHoles != null
                      ? 'Hole $holeNumber/$totalHoles • Par $holePar'
                      : 'Hole $holeNumber • Par $holePar',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                  ),
                ),
                if (holeYardage != null)
                  Text(
                    'Par $holePar • $holeYardage yds',
                    style: const TextStyle(fontSize: 11, color: Colors.white70),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (distanceText != null)
                Text(
                  distanceText,
                  key: const ValueKey('hole-map-distance-hud'),
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF4CAF50),
                    height: 1.05,
                  ),
                ),
              Text(
                subtitleText,
                style: TextStyle(
                  fontSize: distanceText != null ? 10 : 12,
                  fontWeight: distanceText != null
                      ? FontWeight.w700
                      : FontWeight.w500,
                  letterSpacing: distanceText != null ? 0.8 : 0,
                  color: Colors.white70,
                ),
              ),
            ],
          ),
          if (onPreviousHole != null || onNextHole != null)
            IconButton(
              icon: Icon(
                Icons.chevron_right,
                color: onNextHole != null ? Colors.white : Colors.white30,
              ),
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
              tooltip: 'Next hole',
              onPressed: onNextHole,
            ),
        ],
      ),
    );
  }
}

class _PlacementBanner extends StatelessWidget {
  final _PinPlacementMode mode;
  final VoidCallback onCancel;

  const _PlacementBanner({required this.mode, required this.onCancel});

  @override
  Widget build(BuildContext context) {
    final isGreen = mode == _PinPlacementMode.setGreen;
    final accent = isGreen ? const Color(0xFFEF5350) : const Color(0xFF4CAF50);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xEB141414),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: accent, width: 1.5),
      ),
      child: Row(
        children: [
          Icon(
            isGreen ? Icons.flag : Icons.sports_golf,
            color: accent,
            size: 18,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              isGreen
                  ? 'Tap anywhere on the map to place Green pin'
                  : 'Tap anywhere on the map to place Tee pin',
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: Colors.white,
              ),
            ),
          ),
          TextButton(
            onPressed: onCancel,
            style: TextButton.styleFrom(
              foregroundColor: Colors.white70,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              minimumSize: const Size(0, 32),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  final IconData icon;
  final String text;
  final Color accentColor;

  const _StatusPill({
    required this.icon,
    required this.text,
    required this.accentColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xE0141414),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: accentColor.withValues(alpha: 0.6)),
      ),
      child: Row(
        children: [
          Icon(icon, size: 16, color: accentColor),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(fontSize: 12, color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }
}

class _MapControlButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool isActive;
  final Color activeColor;
  final bool isBusy;
  final VoidCallback onPressed;

  const _MapControlButton({
    required this.icon,
    required this.label,
    required this.isActive,
    required this.activeColor,
    required this.isBusy,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: isActive ? activeColor : const Color(0xE6141414),
      borderRadius: BorderRadius.circular(24),
      elevation: 4,
      child: InkWell(
        borderRadius: BorderRadius.circular(24),
        onTap: isBusy ? null : onPressed,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: isActive ? Colors.white : const Color(0xFF2E2E2E),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 18,
                color: isActive ? Colors.white : activeColor,
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                ),
              ),
            ],
          ),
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
