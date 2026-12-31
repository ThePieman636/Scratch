import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart' hide Path;

import '../models/course_hole_pin.dart';
import '../models/user_club.dart';
import '../providers/caddie_preferences_provider.dart';
import '../providers/hole_pins_provider.dart';
import '../providers/user_clubs_provider.dart';
import '../services/elevation_service.dart';
import '../services/location_service.dart';
import '../services/osm_hole_import_service.dart';
import '../services/weather_service.dart';
import '../theme/app_theme.dart';
import '../utils/caddie_planner.dart';
import '../utils/hole_map_geometry.dart';
import '../utils/plays_like_calculator.dart';
import 'ui/glass_surface.dart';

const String esriWorldImageryUrlTemplate =
    'https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}';

const LatLng _defaultMapCenter = LatLng(36.5685, -121.9490);
const Duration _cameraAnimationDuration = Duration(milliseconds: 420);
const Duration _reticleMoveAnimationDuration = Duration(milliseconds: 180);
const Duration _autoMappedToastDuration = Duration(milliseconds: 3500);

/// Optional override for the [TileProvider] used by [HoleMapView].
///
/// Defaults to `null`, allowing `TileLayer` to use its standard network tile
/// provider in production while tests can inject an offline tile provider.
final holeMapTileProviderProvider = Provider<TileProvider?>((ref) => null);

enum _PinPlacementMode { none, setTee, setGreen }

class HoleMapView extends ConsumerStatefulWidget {
  final String courseKey;
  final String? courseName;
  final Map<int, HoleScorecardExpectation>? holeExpectations;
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
  final bool? isKeepScreenAwake;
  final VoidCallback? onToggleKeepScreenAwake;
  final double bottomHudPadding;

  const HoleMapView({
    super.key,
    required this.courseKey,
    this.courseName,
    this.holeExpectations,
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
    this.isKeepScreenAwake,
    this.onToggleKeepScreenAwake,
    this.bottomHudPadding = 16.0,
  });

  @override
  ConsumerState<HoleMapView> createState() => _HoleMapViewState();
}

class _HoleMapViewState extends ConsumerState<HoleMapView>
    with TickerProviderStateMixin {
  final GlobalKey _mapKey = GlobalKey();
  final MapController _mapController = MapController();
  StreamSubscription<GpsCoordinate>? _positionSubscription;
  AnimationController? _cameraAnimationController;
  AnimationController? _reticleAnimationController;
  Timer? _autoMappedToastTimer;

  LatLng? _playerPosition;
  LatLng? _targetPosition;
  LatLng? _displayedTargetPosition;
  bool _isDraggingTarget = false;
  bool _showDistanceArcs = false;
  bool _showCaddieCard = false;
  String? _lastElevationSignature;
  bool _showAutoMappedToast = false;
  bool _hasShownAutoMappedToastForCourse = false;
  bool _retryImportDismissed = false;
  bool _isRetryingImport = false;
  String? _gpsStatusMessage;
  bool _gpsWarningDismissed = false;
  String? _pinErrorMessage;
  _PinPlacementMode _placementMode = _PinPlacementMode.none;
  bool _isSavingPin = false;
  bool _isMapReady = false;
  bool _hasFramedPinsForCurrentHole = false;

  @override
  void initState() {
    super.initState();
    _startGpsStream();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _triggerOsmHoleImportIfAvailable();
    });
  }

  @override
  void didUpdateWidget(covariant HoleMapView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final courseChanged = oldWidget.courseKey != widget.courseKey;
    final importInputsChanged =
        courseChanged ||
        oldWidget.courseName != widget.courseName ||
        oldWidget.fallbackLatitude != widget.fallbackLatitude ||
        oldWidget.fallbackLongitude != widget.fallbackLongitude;
    if (importInputsChanged) {
      if (courseChanged) {
        _autoMappedToastTimer?.cancel();
        _showAutoMappedToast = false;
        _hasShownAutoMappedToastForCourse = false;
        _retryImportDismissed = false;
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _triggerOsmHoleImportIfAvailable();
      });
    }
    if (oldWidget.holeNumber != widget.holeNumber || courseChanged) {
      _stopReticleAnimation();
      setState(() {
        _placementMode = _PinPlacementMode.none;
        _pinErrorMessage = null;
        _targetPosition = null;
        _displayedTargetPosition = null;
        _isDraggingTarget = false;
        _showCaddieCard = false;
        _lastElevationSignature = null;
        _hasFramedPinsForCurrentHole = false;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final pin = ref.read(
          holePinProvider((
            courseKey: widget.courseKey,
            holeNumber: widget.holeNumber,
          )),
        );
        _frameHole(pin, animate: true);
      });
    }
  }

  void _triggerOsmHoleImportIfAvailable({bool forceRetry = false}) {
    if (!mounted) return;
    final lat = widget.fallbackLatitude;
    final lng = widget.fallbackLongitude;
    final name = widget.courseName?.trim();
    if ((lat == null || lng == null) && (name == null || name.isEmpty)) {
      return;
    }
    unawaited(
      ref
          .read(courseHolePinsProvider(widget.courseKey).notifier)
          .importOsmPinsIfNeeded(
            latitude: lat,
            longitude: lng,
            courseName: name,
            holeExpectations: widget.holeExpectations,
            expectedHoles: widget.totalHoles ?? 18,
            forceRetry: forceRetry,
          ),
    );
  }

  Future<void> _handleRetryOsmImport() async {
    if (_isRetryingImport) return;
    setState(() {
      _isRetryingImport = true;
      _retryImportDismissed = false;
    });
    try {
      await ref
          .read(courseHolePinsProvider(widget.courseKey).notifier)
          .importOsmPinsIfNeeded(
            latitude: widget.fallbackLatitude,
            longitude: widget.fallbackLongitude,
            courseName: widget.courseName?.trim(),
            holeExpectations: widget.holeExpectations,
            expectedHoles: widget.totalHoles ?? 18,
            forceRetry: true,
          );
    } finally {
      if (mounted) {
        setState(() => _isRetryingImport = false);
      }
    }
  }

  void _triggerAutoMappedToastIfNeeded(HolePinSource? pinSource) {
    if (_hasShownAutoMappedToastForCourse) return;
    if (pinSource != HolePinSource.osmAutoImport &&
        pinSource != HolePinSource.mixed) {
      return;
    }
    _hasShownAutoMappedToastForCourse = true;
    _autoMappedToastTimer?.cancel();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() => _showAutoMappedToast = true);
      _autoMappedToastTimer = Timer(_autoMappedToastDuration, () {
        if (!mounted) return;
        setState(() => _showAutoMappedToast = false);
      });
    });
  }

  void _dismissAutoMappedToast() {
    _autoMappedToastTimer?.cancel();
    if (!_showAutoMappedToast) return;
    setState(() => _showAutoMappedToast = false);
  }

  @override
  void dispose() {
    _positionSubscription?.cancel();
    _autoMappedToastTimer?.cancel();
    _stopCameraAnimation();
    _stopReticleAnimation();
    _mapController.dispose();
    super.dispose();
  }

  void _stopCameraAnimation() {
    final controller = _cameraAnimationController;
    if (controller != null) {
      controller.stop();
      controller.dispose();
      _cameraAnimationController = null;
    }
  }

  void _stopReticleAnimation() {
    final controller = _reticleAnimationController;
    if (controller != null) {
      controller.stop();
      controller.dispose();
      _reticleAnimationController = null;
    }
  }

  void _handleTargetDragStart(DragStartDetails details) {
    _stopReticleAnimation();
    HapticFeedback.selectionClick();
    setState(() => _isDraggingTarget = true);
    _updateTargetFromGlobalOffset(details.globalPosition);
  }

  void _handleTargetDragUpdate(DragUpdateDetails details) {
    _updateTargetFromGlobalOffset(details.globalPosition);
  }

  void _handleTargetDragEnd([DragEndDetails? _]) {
    if (!_isDraggingTarget) return;
    setState(() => _isDraggingTarget = false);
  }

  void _updateTargetFromGlobalOffset(Offset globalPosition) {
    if (!_isMapReady) return;
    final renderBox = _mapKey.currentContext?.findRenderObject() as RenderBox?;
    if (renderBox == null) return;
    final localOffset = renderBox.globalToLocal(globalPosition);
    try {
      final nextLatLng = _mapController.camera.screenOffsetToLatLng(
        localOffset,
      );
      setState(() {
        _targetPosition = nextLatLng;
        _displayedTargetPosition = nextLatLng;
      });
    } catch (_) {
      // Ignore if camera is not yet attached.
    }
  }

  void _setTargetPosition(LatLng nextTarget) {
    final previous = _displayedTargetPosition;
    _stopReticleAnimation();

    if (previous == null) {
      setState(() {
        _targetPosition = nextTarget;
        _displayedTargetPosition = nextTarget;
      });
      return;
    }

    setState(() {
      _targetPosition = nextTarget;
    });

    final controller = AnimationController(
      duration: _reticleMoveAnimationDuration,
      vsync: this,
    );
    _reticleAnimationController = controller;
    final curve = CurvedAnimation(
      parent: controller,
      curve: Curves.easeOutCubic,
    );

    controller.addListener(() {
      if (!mounted) return;
      final t = curve.value;
      setState(() {
        _displayedTargetPosition = LatLng(
          lerpDouble(previous.latitude, nextTarget.latitude, t)!,
          lerpDouble(previous.longitude, nextTarget.longitude, t)!,
        );
      });
    });

    controller.addStatusListener((status) {
      if (status == AnimationStatus.completed ||
          status == AnimationStatus.dismissed) {
        if (status == AnimationStatus.completed && mounted) {
          setState(() => _displayedTargetPosition = nextTarget);
        }
        if (_reticleAnimationController == controller) {
          _reticleAnimationController = null;
          controller.dispose();
        }
      }
    });

    controller.forward();
  }

  void _clearTarget() {
    _stopReticleAnimation();
    if (_targetPosition == null && _displayedTargetPosition == null) return;
    setState(() {
      _targetPosition = null;
      _displayedTargetPosition = null;
    });
  }

  void _toggleDistanceArcs() {
    setState(() => _showDistanceArcs = !_showDistanceArcs);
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
          if (isFirstFix && _isMapReady) {
            final pin = ref.read(
              holePinProvider((
                courseKey: widget.courseKey,
                holeNumber: widget.holeNumber,
              )),
            );
            // Frame once GPS arrives if pins haven't been framed yet, if green
            // is set without a tee pin, or if the player is actively on-hole.
            final canAlignPlayerToGreen =
                pin != null && pin.hasGreen && !pin.hasTee;
            final playerOnCurrentHole =
                pin != null &&
                pin.hasTee &&
                pin.hasGreen &&
                isPlayerOnHole(
                  player: nextPos,
                  tee: pin.teePosition!,
                  green: pin.greenPosition!,
                );
            if (!_hasFramedPinsForCurrentHole ||
                canAlignPlayerToGreen ||
                playerOnCurrentHole) {
              _frameHole(pin, animate: true);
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

  LatLng _resolveFallbackCenter() {
    if (widget.fallbackLatitude != null && widget.fallbackLongitude != null) {
      return LatLng(widget.fallbackLatitude!, widget.fallbackLongitude!);
    }
    return _defaultMapCenter;
  }

  EdgeInsets _buildCameraFitPadding() {
    return buildHoleCameraFitPadding(
      mediaPadding: MediaQuery.paddingOf(context),
      bottomHudPadding: widget.bottomHudPadding,
      viewportSize: MediaQuery.sizeOf(context),
    );
  }

  HoleCameraPlan _resolvePlan(
    CourseHolePin? pin, {
    bool preferPlayerOrigin = false,
  }) {
    return resolveHoleCameraPlan(
      pin: pin,
      playerPosition: _playerPosition,
      fallbackCenter: _resolveFallbackCenter(),
      preferPlayerOrigin: preferPlayerOrigin,
    );
  }

  void _frameHole(
    CourseHolePin? pin, {
    required bool animate,
    bool preferPlayerOrigin = false,
  }) {
    if (!_isMapReady) return;
    final plan = _resolvePlan(pin, preferPlayerOrigin: preferPlayerOrigin);
    _applyCameraPlan(plan, animate: animate);
    if (pin != null && (pin.hasGreen || pin.hasTee)) {
      _hasFramedPinsForCurrentHole = true;
    }
  }

  void _applyCameraPlan(HoleCameraPlan plan, {required bool animate}) {
    if (!_isMapReady) return;
    _stopCameraAnimation();

    try {
      final currentCamera = _mapController.camera;
      final CameraFit? cameraFit = plan.toCameraFit(
        padding: _buildCameraFitPadding(),
        maxZoom: holeMapAutoFitMaxZoom,
        minZoom: holeMapAutoFitMinZoom,
      );

      if (!animate) {
        if (cameraFit != null) {
          _mapController.rotate(plan.rotationDegrees);
          _mapController.fitCamera(cameraFit);
        } else {
          _mapController.moveAndRotate(
            plan.center,
            plan.zoom,
            plan.rotationDegrees,
          );
        }
        return;
      }

      final targetCamera = cameraFit != null
          ? cameraFit.fit(currentCamera.withRotation(plan.rotationDegrees))
          : currentCamera.withPosition(center: plan.center, zoom: plan.zoom);
      final targetCenter = targetCamera.center;
      final targetZoom = targetCamera.zoom;
      final startCenter = currentCamera.center;
      final startZoom = currentCamera.zoom;
      final startRotation = currentCamera.rotation;
      final rotationDelta = shortestAngleDeltaDegrees(
        startRotation,
        plan.rotationDegrees,
      );

      final controller = AnimationController(
        duration: _cameraAnimationDuration,
        vsync: this,
      );
      _cameraAnimationController = controller;

      final curve = CurvedAnimation(
        parent: controller,
        curve: Curves.easeInOutCubic,
      );

      controller.addListener(() {
        if (!mounted || !_isMapReady) return;
        final t = curve.value;
        final lat = lerpDouble(startCenter.latitude, targetCenter.latitude, t)!;
        final lng = lerpDouble(
          startCenter.longitude,
          targetCenter.longitude,
          t,
        )!;
        final zoom = lerpDouble(startZoom, targetZoom, t)!;
        final rotation = normalizeRotationDegrees(
          startRotation + rotationDelta * t,
        );
        try {
          _mapController.moveAndRotate(LatLng(lat, lng), zoom, rotation);
        } catch (_) {
          // Ignore if controller detaches during teardown.
        }
      });

      controller.addStatusListener((status) {
        if (status == AnimationStatus.completed ||
            status == AnimationStatus.dismissed) {
          if (status == AnimationStatus.completed &&
              mounted &&
              _isMapReady &&
              cameraFit != null) {
            try {
              _mapController.rotate(plan.rotationDegrees);
              _mapController.fitCamera(cameraFit);
            } catch (_) {
              // Ignore if controller detaches during teardown.
            }
          }
          if (_cameraAnimationController == controller) {
            _cameraAnimationController = null;
            controller.dispose();
          }
        }
      });

      controller.forward();
    } catch (_) {
      // Ignore if controller is not attached yet.
    }
  }

  void _handleRecenter(CourseHolePin? pin) {
    _frameHole(pin, animate: true, preferPlayerOrigin: true);
  }

  Future<void> _handleMapTap(TapPosition tapPosition, LatLng latLng) async {
    if (_placementMode == _PinPlacementMode.none) {
      if (_isSavingPin) return;
      _setTargetPosition(latLng);
      return;
    }
    if (_isSavingPin) return;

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
      final CourseHolePin savedPin;
      if (mode == _PinPlacementMode.setGreen) {
        savedPin = await notifier.setGreenPin(
          holeNumber: widget.holeNumber,
          lat: latLng.latitude,
          lng: latLng.longitude,
        );
      } else {
        savedPin = await notifier.setTeePin(
          holeNumber: widget.holeNumber,
          lat: latLng.latitude,
          lng: latLng.longitude,
        );
      }
      if (!mounted) return;
      _dismissAutoMappedToast();
      _frameHole(savedPin, animate: true);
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
    final nextMode = _placementMode == mode ? _PinPlacementMode.none : mode;
    if (nextMode != _PinPlacementMode.none) {
      _stopReticleAnimation();
    }
    setState(() {
      _pinErrorMessage = null;
      _placementMode = nextMode;
      if (nextMode != _PinPlacementMode.none) {
        _targetPosition = null;
        _displayedTargetPosition = null;
        _isDraggingTarget = false;
        _showCaddieCard = false;
      }
    });
  }

  void _toggleCaddieCard() {
    HapticFeedback.selectionClick();
    setState(() {
      _showCaddieCard = !_showCaddieCard;
      if (_showCaddieCard) {
        _placementMode = _PinPlacementMode.none;
      }
    });
  }

  void _applyCaddiePlanOption({
    required CaddiePlanOption option,
    required LatLng? origin,
    required LatLng? green,
  }) {
    final carryYards = option.layupCarryYards;
    if (carryYards == null ||
        carryYards <= 0 ||
        origin == null ||
        green == null) {
      setState(() => _showCaddieCard = false);
      return;
    }

    final holeBearing = calculateCompassBearing(origin, green);
    final layupTarget = destinationPoint(
      origin: origin,
      distanceYards: carryYards.toDouble(),
      bearingDegrees: holeBearing,
    );
    HapticFeedback.selectionClick();
    setState(() {
      _showCaddieCard = false;
      _placementMode = _PinPlacementMode.none;
    });
    _setTargetPosition(layupTarget);
  }

  void _scheduleElevationFetch(List<LatLng?> candidates) {
    if (_isDraggingTarget) return;
    final elevationService = ref.read(elevationServiceProvider);
    final points = <LatLng>[];
    for (final pt in candidates) {
      if (pt != null) points.add(pt);
    }
    if (points.isEmpty) return;

    final uncached = points
        .where((p) => elevationService.getCachedElevationFeet(p) == null)
        .toList();
    if (uncached.isEmpty) return;

    final signature = uncached.map(ElevationService.cacheKeyFor).join('|');
    if (signature == _lastElevationSignature) return;
    _lastElevationSignature = signature;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(
        elevationService.getElevationsFeet(uncached).then((values) {
          if (!mounted) return;
          if (values.any((v) => v != null)) {
            setState(() {});
          }
        }),
      );
    });
  }

  Future<void> _showPlaysLikeBreakdownSheet({
    required BuildContext context,
    required PlaysLikeResult? playsLikeResult,
    required CourseWeather? weather,
    required int? actualYards,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      builder: (_) => _PlaysLikeBreakdownSheet(
        playsLikeResult: playsLikeResult,
        weather: weather,
        actualYards: actualYards,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final scratchColors = ScratchColors.of(context);
    final pinsAsync = ref.watch(courseHolePinsProvider(widget.courseKey));
    final pin = pinsAsync.value?[widget.holeNumber];
    final pinSource = ref.watch(
      holePinSourceProvider((
        courseKey: widget.courseKey,
        holeNumber: widget.holeNumber,
      )),
    );
    final osmImportStatus = ref.watch(
      courseOsmImportStatusProvider(widget.courseKey),
    );
    final tileProvider = ref.watch(holeMapTileProviderProvider);
    final caddiePrefs = ref.watch(caddiePreferencesProvider);
    final elevationService = ref.watch(elevationServiceProvider);

    _triggerAutoMappedToastIfNeeded(pinSource);

    // Frame smoothly once saved pins finish loading for the current hole.
    ref.listen<AsyncValue<Map<int, CourseHolePin>>>(
      courseHolePinsProvider(widget.courseKey),
      (previous, next) {
        if (!_hasFramedPinsForCurrentHole && _isMapReady) {
          final loadedPin = next.value?[widget.holeNumber];
          if (loadedPin != null && (loadedPin.hasGreen || loadedPin.hasTee)) {
            _frameHole(loadedPin, animate: true);
          }
        }
      },
    );

    final teePos = pin?.teePosition;
    final greenPos = pin?.greenPosition;
    final yardageDisplay = resolveHoleYardageDisplay(
      pin: pin,
      playerPosition: _playerPosition,
    );
    final lineOrigin = yardageDisplay.isUsingLiveGps ? _playerPosition : teePos;
    final initialPlan = _resolvePlan(pin);

    final int? liveDistanceToGreen = yardageDisplay.liveDistanceToGreen;
    final int? teeToGreenDistance = yardageDisplay.teeToGreenDistance;
    final int? frontDistanceYards = yardageDisplay.frontDistanceYards;
    final int? backDistanceYards = yardageDisplay.backDistanceYards;

    // Resolve live weather for the active course location (cached 15 min per ~0.01°).
    final LatLng? weatherCoord =
        greenPos ??
        teePos ??
        _playerPosition ??
        (widget.fallbackLatitude != null && widget.fallbackLongitude != null
            ? LatLng(widget.fallbackLatitude!, widget.fallbackLongitude!)
            : null);
    final CourseWeather? weather = weatherCoord != null
        ? ref
              .watch(courseWeatherProvider(weatherKeyFromLatLng(weatherCoord)))
              .value
        : null;

    // Schedule non-blocking elevation lookups for origin, green, and resting reticle.
    _scheduleElevationFetch(<LatLng?>[lineOrigin, greenPos, _targetPosition]);

    final double? originElevFt = lineOrigin != null
        ? elevationService.getCachedElevationFeet(lineOrigin)
        : null;
    final double? greenElevFt = greenPos != null
        ? elevationService.getCachedElevationFeet(greenPos)
        : null;

    final int? actualHoleYards = liveDistanceToGreen ?? teeToGreenDistance;
    final double holeBearingDeg = (lineOrigin != null && greenPos != null)
        ? calculateCompassBearing(lineOrigin, greenPos)
        : (initialPlan.bearingDegrees ?? 0.0);
    final double? holeElevDiffFt = (originElevFt != null && greenElevFt != null)
        ? greenElevFt - originElevFt
        : null;

    final PlaysLikeResult? holePlaysLike =
        (actualHoleYards != null && actualHoleYards > 0)
        ? PlaysLikeCalculator.calculate(
            actualYards: actualHoleYards,
            shotBearingDeg: holeBearingDeg,
            holeBearingDeg: holeBearingDeg,
            elevationDiffFeet: holeElevDiffFt,
            weather: weather,
          )
        : null;

    final bool hasPlaysLikeData =
        holePlaysLike != null && holePlaysLike.hasAdjustments;
    final int? displayedPlaysLikeYards =
        (caddiePrefs.playsLikeEnabled && hasPlaysLikeData)
        ? holePlaysLike.playsLikeYards
        : null;

    final displayedTarget = _displayedTargetPosition;
    final bool needsUserClubs = displayedTarget != null || _showCaddieCard;
    final userClubs = needsUserClubs
        ? (ref.watch(userClubsProvider).value ?? const <UserClub>[])
        : const <UserClub>[];

    final LatLng? measureOrigin = displayedTarget != null
        ? resolveMeasurementOrigin(pin: pin, playerPosition: _playerPosition)
        : null;
    final double? measureOriginElevFt = measureOrigin != null
        ? elevationService.getCachedElevationFeet(measureOrigin)
        : null;
    final double? targetElevFt = displayedTarget != null
        ? elevationService.getCachedElevationFeet(displayedTarget)
        : null;

    final TargetMeasurement? measurement = displayedTarget != null
        ? calculateTargetMeasurement(
            target: displayedTarget,
            pin: pin,
            playerPosition: _playerPosition,
            clubs: userClubs,
            weather: weather,
            originElevationFeet: measureOriginElevFt,
            targetElevationFeet: targetElevFt,
            greenElevationFeet: greenElevFt,
            playsLikeEnabled: caddiePrefs.playsLikeEnabled,
          )
        : null;

    final CaddieHolePlan? caddiePlan =
        (_showCaddieCard && actualHoleYards != null && actualHoleYards > 0)
        ? CaddiePlanner.planHole(
            actualYards: actualHoleYards,
            playsLikeYards: displayedPlaysLikeYards,
            clubs: userClubs,
            preferredApproachYards: caddiePrefs.preferredApproachYards,
          )
        : null;

    final distanceArcs = (_showDistanceArcs && greenPos != null)
        ? buildFairwayDistanceArcs(
            green: greenPos,
            corridorOrigin: teePos ?? _playerPosition,
          )
        : const <FairwayDistanceArc>[];

    final aimDashPattern = StrokePattern.dashed(
      segments: const <double>[10, 7],
    );
    final measureDashPattern = StrokePattern.dashed(
      segments: const <double>[8, 6],
    );

    final polylines = <Polyline>[
      // Concentric 100y / 150y / 200y fairway distance arcs (rendered under aim lines)
      for (final arc in distanceArcs) ...[
        Polyline(
          points: arc.points,
          strokeWidth: 3.4,
          color: const Color(0x52000000),
        ),
        Polyline(
          points: arc.points,
          strokeWidth: arc.yards == 150 ? 2.0 : 1.5,
          color: arc.yards == 150
              ? colorScheme.primary.withValues(alpha: 0.82)
              : Colors.white.withValues(alpha: 0.65),
        ),
      ],
      if (measurement != null) ...[
        // Segment 1: Origin (live GPS on-hole or Tee pin) -> Target Reticle
        if (measurement.hasOriginSegment) ...[
          Polyline(
            points: [measurement.origin!, measurement.target],
            strokeWidth: 5.0,
            color: const Color(0x7A000000),
            pattern: measureDashPattern,
          ),
          Polyline(
            points: [measurement.origin!, measurement.target],
            strokeWidth: 2.6,
            color: colorScheme.primary,
            pattern: measureDashPattern,
          ),
        ],
        // Segment 2: Target Reticle -> Green pin
        if (measurement.hasGreenSegment) ...[
          Polyline(
            points: [measurement.target, measurement.green!],
            strokeWidth: 5.0,
            color: const Color(0x7A000000),
            pattern: measureDashPattern,
          ),
          Polyline(
            points: [measurement.target, measurement.green!],
            strokeWidth: 2.4,
            color: Colors.white.withValues(alpha: 0.92),
            pattern: measureDashPattern,
          ),
        ],
      ] else if (lineOrigin != null && greenPos != null) ...[
        Polyline(
          points: [lineOrigin, greenPos],
          strokeWidth: 5.0,
          color: const Color(0x73000000),
          pattern: aimDashPattern,
        ),
        Polyline(
          points: [lineOrigin, greenPos],
          strokeWidth: 2.5,
          color: yardageDisplay.isUsingLiveGps
              ? colorScheme.primary
              : Colors.white.withValues(alpha: 0.92),
          pattern: aimDashPattern,
        ),
      ],
    ];

    final markers = <Marker>[
      // Distance arc yardage labels (beneath pins & reticle)
      for (final arc in distanceArcs)
        Marker(
          key: ValueKey('hole-map-arc-label-${arc.yards}'),
          point: arc.labelPosition,
          width: 44,
          height: 22,
          rotate: true,
          child: IgnorePointer(
            child: Center(
              child: _DistanceArcLabel(
                yards: arc.yards,
                accentColor: arc.yards == 150
                    ? colorScheme.primary
                    : Colors.white,
              ),
            ),
          ),
        ),
      if (teePos != null)
        Marker(
          key: const ValueKey('hole-map-tee-marker'),
          point: teePos,
          width: 36,
          height: 36,
          rotate: true,
          child: IgnorePointer(
            child: _TeePinMarker(accentColor: colorScheme.primary),
          ),
        ),
      if (greenPos != null)
        Marker(
          key: const ValueKey('hole-map-green-marker'),
          point: greenPos,
          width: 44,
          height: 48,
          alignment: Alignment.topCenter,
          rotate: true,
          child: IgnorePointer(
            child: _GreenPinMarker(flagColor: scratchColors.pinFlag),
          ),
        ),
      if (_playerPosition != null)
        Marker(
          key: const ValueKey('hole-map-player-marker'),
          point: _playerPosition!,
          width: 30,
          height: 30,
          child: IgnorePointer(
            child: _PlayerPositionMarker(gpsColor: scratchColors.playerGps),
          ),
        ),
      // Inline measurement yardage badges along Origin -> Target and Target -> Green
      if (measurement != null &&
          measurement.hasOriginSegment &&
          measurement.carryLabel != null)
        Marker(
          key: const ValueKey('hole-map-carry-badge'),
          point: measurement.originSegmentMidpoint!,
          width: 168,
          height: 30,
          rotate: true,
          child: IgnorePointer(
            child: Center(
              child: _InlineMeasurementBadge(
                label: measurement.carryLabel!,
                accentColor: colorScheme.primary,
                showCarryDot: true,
              ),
            ),
          ),
        ),
      if (measurement != null &&
          measurement.hasGreenSegment &&
          measurement.approachLabel != null)
        Marker(
          key: const ValueKey('hole-map-approach-badge'),
          point: measurement.greenSegmentMidpoint!,
          width: 168,
          height: 30,
          rotate: true,
          child: IgnorePointer(
            child: Center(
              child: _InlineMeasurementBadge(
                label: measurement.approachLabel!,
                accentColor: scratchColors.pinFlag,
                icon: Icons.flag_rounded,
              ),
            ),
          ),
        ),
    ];

    // Topmost interactive draggable Target Reticle (minimum 56x56 touch target)
    final Marker? reticleMarker = measurement != null
        ? Marker(
            key: const ValueKey('hole-map-target-reticle'),
            point: measurement.target,
            width: 64,
            height: 64,
            rotate: true,
            child: RawGestureDetector(
              behavior: HitTestBehavior.opaque,
              gestures: <Type, GestureRecognizerFactory>{
                TapGestureRecognizer:
                    GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
                      () => TapGestureRecognizer(),
                      (recognizer) {
                        recognizer.onTap = _clearTarget;
                      },
                    ),
                _ReticlePanGestureRecognizer:
                    GestureRecognizerFactoryWithHandlers<
                      _ReticlePanGestureRecognizer
                    >(_ReticlePanGestureRecognizer.new, (recognizer) {
                      recognizer
                        ..onStart = _handleTargetDragStart
                        ..onUpdate = _handleTargetDragUpdate
                        ..onEnd = _handleTargetDragEnd
                        ..onCancel = _handleTargetDragEnd;
                    }),
              },
              child: Tooltip(
                message: 'Drag to measure or tap to clear',
                child: _TargetReticleMarker(
                  accentColor: colorScheme.primary,
                  isDragging: _isDraggingTarget,
                ),
              ),
            ),
          )
        : null;

    final showGpsChip = _gpsStatusMessage != null && !_gpsWarningDismissed;
    final showClearTargetChip =
        _targetPosition != null && _placementMode == _PinPlacementMode.none;
    final showAutoMappedToast =
        _showAutoMappedToast &&
        (pinSource == HolePinSource.osmAutoImport ||
            pinSource == HolePinSource.mixed) &&
        _placementMode == _PinPlacementMode.none;
    final showRetryImportChip =
        osmImportStatus == OsmHoleImportStatus.networkFailure &&
        !_retryImportDismissed &&
        (pin == null || (!pin.hasTee && !pin.hasGreen)) &&
        _placementMode == _PinPlacementMode.none;
    final topSafePadding = MediaQuery.paddingOf(context).top;

    final double windArrowDeg = weather != null
        ? PlaysLikeCalculator.computeWindArrowRotationDeg(
            windFromDeg: weather.windDirectionDeg,
            holeBearingDeg: holeBearingDeg,
          )
        : 0.0;

    return Stack(
      children: [
        // 100% edge-to-edge satellite map behind status bar and overlays
        Positioned.fill(
          child: FlutterMap(
            key: _mapKey,
            mapController: _mapController,
            options: MapOptions(
              initialCenter: initialPlan.center,
              initialZoom: initialPlan.zoom,
              initialRotation: initialPlan.rotationDegrees,
              minZoom: 3.0,
              maxZoom: holeMapMaxZoom,
              interactionOptions: InteractionOptions(
                flags: _isDraggingTarget
                    ? InteractiveFlag.none
                    : InteractiveFlag.all,
              ),
              onMapReady: () {
                _isMapReady = true;
                final currentPin = ref.read(
                  holePinProvider((
                    courseKey: widget.courseKey,
                    holeNumber: widget.holeNumber,
                  )),
                );
                _frameHole(currentPin, animate: false);
              },
              onTap: _handleMapTap,
            ),
            children: [
              TileLayer(
                urlTemplate: esriWorldImageryUrlTemplate,
                userAgentPackageName: 'com.scratch.golf',
                maxNativeZoom: holeMapTileMaxNativeZoom,
                tileProvider: tileProvider,
              ),
              if (polylines.isNotEmpty) PolylineLayer(polylines: polylines),
              if (markers.isNotEmpty) MarkerLayer(markers: markers),
              if (reticleMarker != null) MarkerLayer(markers: [reticleMarker]),
            ],
          ),
        ),

        // Floating Top Bar (inside SafeArea) — kept minimal so the green & flagstick stay clear
        Positioned(
          top: topSafePadding + 10,
          left: 12,
          right: 12,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                height: 52,
                child: Row(
                  children: [
                    if (widget.onBack != null)
                      _CircularGlassButton(
                        icon: Icons.arrow_back,
                        tooltip: 'Back',
                        onPressed: widget.onBack!,
                      )
                    else
                      const SizedBox(width: 44),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Center(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: _TopHolePill(
                            key: const ValueKey('hole-map-top-pill'),
                            holeNumber: widget.holeNumber,
                            holePar: widget.holePar,
                            holeYardage: widget.holeYardage,
                            onPreviousHole: widget.onPreviousHole,
                            onNextHole: widget.onNextHole,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    if (showClearTargetChip)
                      _ClearTargetChip(
                        key: const ValueKey('hole-map-clear-target-chip'),
                        onClear: _clearTarget,
                      )
                    else
                      const SizedBox(width: 44),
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

        // Hole-Oriented Wind & Temp Pill (tucked cleanly below top-left Back button)
        if (weather != null && _placementMode == _PinPlacementMode.none)
          Positioned(
            top: topSafePadding + 68,
            left: 12,
            child: _WindPill(
              key: const ValueKey('hole-map-wind-pill'),
              windSpeedMph: weather.windSpeedMph,
              temperatureF: weather.temperatureF,
              windArrowRotationDeg: windArrowDeg,
              onTap: () => _showPlaysLikeBreakdownSheet(
                context: context,
                playsLikeResult: holePlaysLike,
                weather: weather,
                actualYards: actualHoleYards,
              ),
            ),
          ),

        // Bottom-Center Non-Blocking Status & Toast Pills (tucked clear of the green & flagstick)
        if (!_showCaddieCard &&
            (showAutoMappedToast || showGpsChip || showRetryImportChip))
          Positioned(
            left: 124,
            right: 68,
            bottom: widget.bottomHudPadding + 8,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (showAutoMappedToast)
                  _AutoMappedToast(
                    key: const ValueKey('hole-map-auto-mapped-toast'),
                    onDismiss: _dismissAutoMappedToast,
                  ),
                if (showRetryImportChip) ...[
                  if (showAutoMappedToast) const SizedBox(height: 6),
                  _RetryImportPill(
                    key: const ValueKey('hole-map-retry-import-chip'),
                    isRetrying: _isRetryingImport,
                    onRetry: _handleRetryOsmImport,
                    onDismiss: () =>
                        setState(() => _retryImportDismissed = true),
                  ),
                ],
                if (showGpsChip) ...[
                  if (showAutoMappedToast || showRetryImportChip)
                    const SizedBox(height: 6),
                  _LocationOffPill(
                    key: const ValueKey('hole-map-gps-chip'),
                    showSettingsAction: !kIsWeb,
                    onOpenSettings: () => unawaited(
                      ref.read(locationServiceProvider).openAppSettings(),
                    ),
                    onDismiss: () =>
                        setState(() => _gpsWarningDismissed = true),
                  ),
                ],
              ],
            ),
          ),

        // Bottom-Left Stack: Toggleable Pocket Caddie Card directly above Live Yardage Card
        Positioned(
          left: 12,
          right: 68,
          bottom: widget.bottomHudPadding,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_showCaddieCard) ...[
                _CaddiePlanCard(
                  key: const ValueKey('hole-map-caddie-card'),
                  plan: caddiePlan,
                  hasGreenPin: greenPos != null,
                  onClose: () => setState(() => _showCaddieCard = false),
                  onSelectOption: (option) => _applyCaddiePlanOption(
                    option: option,
                    origin: lineOrigin,
                    green: greenPos,
                  ),
                ),
                const SizedBox(height: 8),
              ],
              _LiveYardageCard(
                liveDistanceToGreen: liveDistanceToGreen,
                teeToGreenDistance: teeToGreenDistance,
                playsLikeDistance: displayedPlaysLikeYards,
                isPlaysLikeEnabled: caddiePrefs.playsLikeEnabled,
                hasPlaysLikeData: hasPlaysLikeData,
                frontDistanceYards: frontDistanceYards,
                backDistanceYards: backDistanceYards,
                hasGreenPin: greenPos != null,
                onTap: greenPos == null
                    ? () => _togglePlacementMode(_PinPlacementMode.setGreen)
                    : () => _showPlaysLikeBreakdownSheet(
                        context: context,
                        playsLikeResult: holePlaysLike,
                        weather: weather,
                        actualYards: actualHoleYards,
                      ),
              ),
            ],
          ),
        ),

        // Right-Side Vertical Icon Rail
        Positioned(
          right: 12,
          bottom: widget.bottomHudPadding,
          child: _RightIconRail(
            isSetGreenActive: _placementMode == _PinPlacementMode.setGreen,
            isSetTeeActive: _placementMode == _PinPlacementMode.setTee,
            isDistanceArcsActive: _showDistanceArcs,
            isCaddieActive: _showCaddieCard,
            isKeepScreenAwake: widget.isKeepScreenAwake,
            hasGreenPin: greenPos != null,
            hasPlayerGps: _playerPosition != null,
            isBusy: _isSavingPin,
            onToggleSetGreen: () =>
                _togglePlacementMode(_PinPlacementMode.setGreen),
            onToggleSetTee: () =>
                _togglePlacementMode(_PinPlacementMode.setTee),
            onToggleDistanceArcs: _toggleDistanceArcs,
            onToggleCaddie: _toggleCaddieCard,
            onToggleKeepScreenAwake: widget.onToggleKeepScreenAwake,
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
    return GlassSurface(
      borderRadius: BorderRadius.circular(22),
      child: IconButton(
        tooltip: tooltip,
        icon: Icon(icon, color: Colors.white, size: 20),
        constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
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
    super.key,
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

    return GlassSurface(
      borderRadius: BorderRadius.circular(26),
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            icon: Icon(
              Icons.chevron_left,
              size: 20,
              color: onPreviousHole != null ? Colors.white : Colors.white30,
            ),
            style: IconButton.styleFrom(
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 32, minHeight: 34),
            tooltip: 'Previous hole',
            onPressed: onPreviousHole,
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Hole $holeNumber',
                  style: AppTheme.tabular(
                    const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                      height: 1.1,
                    ),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: AppTheme.tabular(
                    const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                      color: Colors.white70,
                      height: 1.1,
                    ),
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            icon: Icon(
              Icons.chevron_right,
              size: 20,
              color: onNextHole != null ? Colors.white : Colors.white30,
            ),
            style: IconButton.styleFrom(
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 32, minHeight: 34),
            tooltip: 'Next hole',
            onPressed: onNextHole,
          ),
        ],
      ),
    );
  }
}

class _AutoMappedToast extends StatelessWidget {
  final VoidCallback onDismiss;

  const _AutoMappedToast({super.key, required this.onDismiss});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return GlassSurface(
      borderRadius: BorderRadius.circular(16),
      borderColor: colorScheme.primary.withValues(alpha: 0.45),
      onTap: onDismiss,
      padding: const EdgeInsets.only(left: 10, right: 6, top: 4, bottom: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.auto_awesome, size: 12, color: colorScheme.primary),
          const SizedBox(width: 5),
          const Text(
            'Auto-mapped',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: Colors.white,
              letterSpacing: 0.2,
            ),
          ),
          const SizedBox(width: 4),
          const Icon(Icons.close, size: 12, color: Colors.white60),
        ],
      ),
    );
  }
}

class _LocationOffPill extends StatelessWidget {
  final bool showSettingsAction;
  final VoidCallback onOpenSettings;
  final VoidCallback onDismiss;

  const _LocationOffPill({
    super.key,
    required this.showSettingsAction,
    required this.onOpenSettings,
    required this.onDismiss,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final scratchColors = ScratchColors.of(context);
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: GlassSurface(
        borderRadius: BorderRadius.circular(18),
        borderColor: scratchColors.bogey.withValues(alpha: 0.55),
        padding: const EdgeInsets.only(left: 10, right: 4, top: 3, bottom: 3),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.location_off, size: 13, color: scratchColors.bogey),
            const SizedBox(width: 5),
            const Text(
              'Location off',
              maxLines: 1,
              softWrap: false,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: Colors.white,
              ),
            ),
            if (showSettingsAction) ...[
              Container(
                width: 1,
                height: 12,
                margin: const EdgeInsets.symmetric(horizontal: 7),
                color: const Color(0x33FFFFFF),
              ),
              GestureDetector(
                key: const ValueKey('hole-map-location-settings-btn'),
                behavior: HitTestBehavior.opaque,
                onTap: onOpenSettings,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 2,
                    vertical: 2,
                  ),
                  child: Text(
                    'Settings',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: colorScheme.primary,
                    ),
                  ),
                ),
              ),
            ],
            IconButton(
              tooltip: 'Dismiss GPS notice',
              icon: const Icon(Icons.close, size: 13, color: Colors.white70),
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

class _RetryImportPill extends StatelessWidget {
  final bool isRetrying;
  final VoidCallback onRetry;
  final VoidCallback onDismiss;

  const _RetryImportPill({
    super.key,
    required this.isRetrying,
    required this.onRetry,
    required this.onDismiss,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: GlassSurface(
        borderRadius: BorderRadius.circular(18),
        borderColor: Colors.white24,
        padding: const EdgeInsets.only(left: 10, right: 4, top: 3, bottom: 3),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (isRetrying)
              const SizedBox(
                width: 12,
                height: 12,
                child: CircularProgressIndicator(strokeWidth: 1.8),
              )
            else
              const Icon(
                Icons.cloud_off_rounded,
                size: 13,
                color: Colors.white70,
              ),
            const SizedBox(width: 6),
            GestureDetector(
              key: const ValueKey('hole-map-retry-import-btn'),
              behavior: HitTestBehavior.opaque,
              onTap: isRetrying ? null : onRetry,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
                child: Text(
                  isRetrying ? 'Retrying…' : 'Retry import',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: colorScheme.primary,
                  ),
                ),
              ),
            ),
            IconButton(
              tooltip: 'Dismiss import retry',
              icon: const Icon(Icons.close, size: 13, color: Colors.white70),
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

class _WindPill extends StatelessWidget {
  final double windSpeedMph;
  final double temperatureF;
  final double windArrowRotationDeg;
  final VoidCallback onTap;

  const _WindPill({
    super.key,
    required this.windSpeedMph,
    required this.temperatureF,
    required this.windArrowRotationDeg,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final speedLabel = '${windSpeedMph.round()} mph';
    final tempLabel = '${temperatureF.round()}°';

    return Tooltip(
      message: 'Wind & Plays Like details',
      child: GlassSurface(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Transform.rotate(
              key: const ValueKey('hole-map-wind-arrow'),
              angle: windArrowRotationDeg * math.pi / 180.0,
              child: Icon(
                Icons.navigation_rounded,
                size: 13,
                color: colorScheme.primary,
              ),
            ),
            const SizedBox(width: 5),
            Text(
              speedLabel,
              key: const ValueKey('hole-map-wind-speed'),
              style: AppTheme.tabular(
                const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
            ),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 5),
              child: Text(
                '·',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: Colors.white54,
                ),
              ),
            ),
            Text(
              tempLabel,
              key: const ValueKey('hole-map-wind-temp'),
              style: AppTheme.tabular(
                const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: Colors.white70,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CaddiePlanCard extends StatelessWidget {
  final CaddieHolePlan? plan;
  final bool hasGreenPin;
  final VoidCallback onClose;
  final ValueChanged<CaddiePlanOption> onSelectOption;

  const _CaddiePlanCard({
    super.key,
    required this.plan,
    required this.hasGreenPin,
    required this.onClose,
    required this.onSelectOption,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final currentPlan = plan;

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 280),
      child: GlassSurface(
        borderRadius: BorderRadius.circular(18),
        borderColor: colorScheme.primary.withValues(alpha: 0.45),
        padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.auto_awesome, size: 14, color: colorScheme.primary),
                const SizedBox(width: 6),
                const Expanded(
                  child: Text(
                    'Pocket Caddie',
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                      letterSpacing: 0.2,
                    ),
                  ),
                ),
                if (currentPlan != null && currentPlan.hasYardagedClubs)
                  Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: Text(
                      currentPlan.usesPlaysLike
                          ? 'Plays ${currentPlan.effectiveYards}y'
                          : '${currentPlan.effectiveYards}y',
                      style: AppTheme.tabular(
                        TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: colorScheme.primary,
                        ),
                      ),
                    ),
                  ),
                IconButton(
                  tooltip: 'Close Pocket Caddie',
                  icon: const Icon(
                    Icons.close,
                    size: 14,
                    color: Colors.white70,
                  ),
                  style: IconButton.styleFrom(
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  padding: EdgeInsets.zero,
                  visualDensity: VisualDensity.compact,
                  constraints: const BoxConstraints(
                    minWidth: 24,
                    minHeight: 24,
                  ),
                  onPressed: onClose,
                ),
              ],
            ),
            const SizedBox(height: 6),
            if (!hasGreenPin || currentPlan == null)
              const Text(
                'Set a Green pin on the map to get club and layup plans.',
                style: TextStyle(fontSize: 11, color: Colors.white70),
              )
            else if (!currentPlan.hasYardagedClubs)
              const Text(
                'Add club target yardages in My Bag to unlock Pocket Caddie.',
                style: TextStyle(fontSize: 11, color: Colors.white70),
              )
            else ...[
              for (var i = 0; i < currentPlan.options.length; i++) ...[
                if (i > 0) const SizedBox(height: 6),
                _CaddiePlanOptionRow(
                  option: currentPlan.options[i],
                  preferredApproachYards: currentPlan.preferredApproachYards,
                  onTap: () => onSelectOption(currentPlan.options[i]),
                ),
              ],
              if (currentPlan.options.any((o) => o.isTwoShotPlan)) ...[
                const SizedBox(height: 5),
                const Text(
                  'Tap a 2-shot plan to drop the layup reticle',
                  style: TextStyle(fontSize: 10, color: Colors.white54),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

class _CaddiePlanOptionRow extends StatelessWidget {
  final CaddiePlanOption option;
  final int preferredApproachYards;
  final VoidCallback onTap;

  const _CaddiePlanOptionRow({
    required this.option,
    required this.preferredApproachYards,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isSmart = option.type == CaddiePlanOptionType.smartLayup;
    final isDirect = option.type == CaddiePlanOptionType.direct;
    final accent = isSmart || isDirect ? colorScheme.primary : Colors.white;

    return Material(
      color: Colors.white.withValues(alpha: 0.06),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        key: ValueKey('hole-map-caddie-option-${option.type.name}'),
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isSmart || isDirect
                  ? colorScheme.primary.withValues(alpha: 0.4)
                  : const Color(0x22FFFFFF),
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            option.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: accent,
                            ),
                          ),
                        ),
                        if (isSmart) ...[
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              'Pref ${preferredApproachYards}y',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTheme.tabular(
                                const TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.white54,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      option.summary,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTheme.tabular(
                        const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (option.isTwoShotPlan) ...[
                const SizedBox(width: 6),
                Icon(
                  Icons.gps_fixed_rounded,
                  size: 14,
                  color: accent.withValues(alpha: 0.9),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _PlaysLikeBreakdownSheet extends ConsumerWidget {
  final PlaysLikeResult? playsLikeResult;
  final CourseWeather? weather;
  final int? actualYards;

  const _PlaysLikeBreakdownSheet({
    required this.playsLikeResult,
    required this.weather,
    required this.actualYards,
  });

  String _formatSignedYards(double delta) {
    final rounded = delta.round();
    if (rounded > 0) return '+${rounded}y';
    if (rounded < 0) return '${rounded}y';
    return '0y';
  }

  String _formatWindDetail(PlaysLikeResult result, CourseWeather weather) {
    final head = result.headwindMph;
    final cross = result.crosswindMph;
    final parts = <String>[];
    if (head.abs() >= 1.5) {
      parts.add('${head.abs().round()} mph ${head > 0 ? 'head' : 'tail'}');
    }
    if (cross.abs() >= 2.0) {
      parts.add('${cross.abs().round()} mph ${cross > 0 ? 'R→L' : 'L→R'}');
    }
    if (parts.isEmpty) {
      return '${weather.windSpeedMph.round()} mph calm';
    }
    return parts.join(', ');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;
    final prefs = ref.watch(caddiePreferencesProvider);
    final result = playsLikeResult;
    final rawYards = actualYards ?? result?.actualYards;

    return Padding(
      key: const ValueKey('plays-like-breakdown-sheet'),
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.air_rounded, size: 20, color: colorScheme.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Plays Like Yardage',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: colorScheme.onSurface,
                      ),
                    ),
                    Text(
                      prefs.playsLikeEnabled
                          ? 'Slope, wind & air density active'
                          : 'Tournament mode — flat GPS only',
                      style: TextStyle(
                        fontSize: 12,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Switch(
                key: const ValueKey('plays-like-toggle-switch'),
                value: prefs.playsLikeEnabled,
                onChanged: (enabled) => ref
                    .read(caddiePreferencesProvider.notifier)
                    .setPlaysLikeEnabled(enabled),
              ),
            ],
          ),
          const SizedBox(height: 14),
          const Divider(height: 1),
          const SizedBox(height: 12),
          _BreakdownRow(
            label: 'Actual GPS',
            detail: 'Straight-line distance',
            value: rawYards != null ? '${rawYards}y' : '--',
            valueColor: colorScheme.onSurface,
          ),
          const SizedBox(height: 10),
          _BreakdownRow(
            label: 'Slope',
            detail: result?.elevationDiffFeet != null
                ? (result!.elevationDiffFeet!.round() == 0
                      ? 'Level'
                      : '${result.elevationDiffFeet! > 0 ? '+' : ''}${result.elevationDiffFeet!.round()} ft ${result.elevationDiffFeet! > 0 ? 'uphill' : 'downhill'}')
                : 'Unavailable',
            value: result?.elevationDiffFeet != null
                ? _formatSignedYards(result!.slopeDeltaYards)
                : '—',
            valueColor: result?.elevationDiffFeet != null
                ? colorScheme.onSurface
                : colorScheme.onSurfaceVariant,
          ),
          const SizedBox(height: 10),
          _BreakdownRow(
            label: 'Wind',
            detail: (weather != null && result != null)
                ? _formatWindDetail(result, weather!)
                : 'Unavailable',
            value: (weather != null && result != null)
                ? _formatSignedYards(result.windDeltaYards)
                : '—',
            valueColor: weather != null
                ? colorScheme.onSurface
                : colorScheme.onSurfaceVariant,
          ),
          const SizedBox(height: 10),
          _BreakdownRow(
            label: 'Temperature',
            detail: weather != null
                ? '${weather!.temperatureF.round()}°F air density'
                : 'Unavailable',
            value: (weather != null && result != null)
                ? _formatSignedYards(result.tempDeltaYards)
                : '—',
            valueColor: weather != null
                ? colorScheme.onSurface
                : colorScheme.onSurfaceVariant,
          ),
          if (result != null && result.hasAdjustments) ...[
            const SizedBox(height: 12),
            const Divider(height: 1),
            const SizedBox(height: 12),
            Row(
              children: [
                Text(
                  prefs.playsLikeEnabled ? 'Plays Like' : 'Tournament Flat',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: colorScheme.onSurface,
                  ),
                ),
                const Spacer(),
                Text(
                  prefs.playsLikeEnabled
                      ? '${result.playsLikeYards}y'
                      : '${result.actualYards}y',
                  key: const ValueKey('plays-like-sheet-total'),
                  style: AppTheme.tabular(
                    TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      color: prefs.playsLikeEnabled
                          ? colorScheme.primary
                          : colorScheme.onSurface,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _BreakdownRow extends StatelessWidget {
  final String label;
  final String detail;
  final String value;
  final Color valueColor;

  const _BreakdownRow({
    required this.label,
    required this.detail,
    required this.value,
    required this.valueColor,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: colorScheme.onSurface,
                ),
              ),
              Text(
                detail,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        Text(
          value,
          style: AppTheme.tabular(
            TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: valueColor,
            ),
          ),
        ),
      ],
    );
  }
}

class _LiveYardageCard extends StatelessWidget {
  final int? liveDistanceToGreen;
  final int? teeToGreenDistance;
  final int? playsLikeDistance;
  final bool isPlaysLikeEnabled;
  final bool hasPlaysLikeData;
  final int? frontDistanceYards;
  final int? backDistanceYards;
  final bool hasGreenPin;
  final VoidCallback? onTap;

  const _LiveYardageCard({
    required this.liveDistanceToGreen,
    required this.teeToGreenDistance,
    this.playsLikeDistance,
    this.isPlaysLikeEnabled = true,
    this.hasPlaysLikeData = false,
    this.frontDistanceYards,
    this.backDistanceYards,
    required this.hasGreenPin,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final scratchColors = ScratchColors.of(context);
    final String valueText;
    final String labelText;
    final Color labelColor;

    if (liveDistanceToGreen != null) {
      valueText = '${liveDistanceToGreen}y';
      labelText = 'TO GREEN';
      labelColor = scratchColors.birdie;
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

    final showFrontBack =
        frontDistanceYards != null &&
        backDistanceYards != null &&
        (liveDistanceToGreen != null || teeToGreenDistance != null) &&
        (backDistanceYards! - frontDistanceYards!).abs() >= 2;

    return GlassSurface(
      borderRadius: BorderRadius.circular(20),
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 96),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                valueText,
                key: const ValueKey('hole-map-distance-hud'),
                style: AppTheme.tabular(
                  const TextStyle(
                    fontSize: 34,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                    height: 1.0,
                    letterSpacing: -0.8,
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (!hasGreenPin) ...[
                    Icon(
                      Icons.flag_outlined,
                      size: 12,
                      color: scratchColors.pinFlag,
                    ),
                    const SizedBox(width: 4),
                  ],
                  Text(
                    labelText,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.8,
                      color: labelColor,
                    ),
                  ),
                ],
              ),
              if (playsLikeDistance != null) ...[
                const SizedBox(height: 4),
                Text(
                  'PLAYS ${playsLikeDistance}y',
                  key: const ValueKey('hole-map-plays-like-value'),
                  style: AppTheme.tabular(
                    TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.4,
                      color: colorScheme.primary,
                    ),
                  ),
                ),
              ] else if (!isPlaysLikeEnabled && hasPlaysLikeData) ...[
                const SizedBox(height: 4),
                const Text(
                  'PLAYS OFF',
                  key: ValueKey('hole-map-plays-like-off'),
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.5,
                    color: Colors.white54,
                  ),
                ),
              ],
              if (showFrontBack) ...[
                const SizedBox(height: 4),
                Text(
                  'F ${frontDistanceYards}y · B ${backDistanceYards}y',
                  key: const ValueKey('hole-map-front-back-hud'),
                  style: AppTheme.tabular(
                    const TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      color: Colors.white60,
                      letterSpacing: 0.2,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _RightIconRail extends StatelessWidget {
  final bool isSetGreenActive;
  final bool isSetTeeActive;
  final bool isDistanceArcsActive;
  final bool isCaddieActive;
  final bool? isKeepScreenAwake;
  final bool hasGreenPin;
  final bool hasPlayerGps;
  final bool isBusy;
  final VoidCallback onToggleSetGreen;
  final VoidCallback onToggleSetTee;
  final VoidCallback onToggleDistanceArcs;
  final VoidCallback onToggleCaddie;
  final VoidCallback? onToggleKeepScreenAwake;
  final VoidCallback onRecenter;
  final VoidCallback? onOpenFullScorecard;

  const _RightIconRail({
    required this.isSetGreenActive,
    required this.isSetTeeActive,
    required this.isDistanceArcsActive,
    required this.isCaddieActive,
    this.isKeepScreenAwake,
    required this.hasGreenPin,
    required this.hasPlayerGps,
    required this.isBusy,
    required this.onToggleSetGreen,
    required this.onToggleSetTee,
    required this.onToggleDistanceArcs,
    required this.onToggleCaddie,
    this.onToggleKeepScreenAwake,
    required this.onRecenter,
    required this.onOpenFullScorecard,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final scratchColors = ScratchColors.of(context);
    final awakeOn = isKeepScreenAwake ?? false;

    return GlassSurface(
      key: const ValueKey('hole-map-icon-rail'),
      borderRadius: BorderRadius.circular(26),
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _RailIconButton(
            icon: Icons.flag_rounded,
            tooltip: 'Set Green',
            isActive: isSetGreenActive,
            activeColor: scratchColors.pinFlag,
            iconColor: scratchColors.pinFlag,
            onPressed: isBusy ? null : onToggleSetGreen,
          ),
          const _RailDivider(),
          _RailIconButton(
            icon: Icons.sports_golf,
            tooltip: 'Set Tee',
            isActive: isSetTeeActive,
            activeColor: colorScheme.primary,
            iconColor: colorScheme.primary,
            onPressed: isBusy ? null : onToggleSetTee,
          ),
          const _RailDivider(),
          _RailIconButton(
            key: const ValueKey('hole-map-arcs-toggle'),
            icon: Icons.track_changes,
            tooltip: 'Distance Arcs',
            isActive: isDistanceArcsActive,
            activeColor: colorScheme.primary,
            iconColor: hasGreenPin ? Colors.white70 : Colors.white30,
            onPressed: onToggleDistanceArcs,
          ),
          const _RailDivider(),
          _RailIconButton(
            key: const ValueKey('hole-map-caddie-toggle'),
            icon: Icons.auto_awesome,
            tooltip: 'Pocket Caddie',
            isActive: isCaddieActive,
            activeColor: colorScheme.primary,
            iconColor: hasGreenPin ? colorScheme.primary : Colors.white54,
            onPressed: onToggleCaddie,
          ),
          if (onToggleKeepScreenAwake != null) ...[
            const _RailDivider(),
            _RailIconButton(
              key: const ValueKey('hole-map-wakelock-toggle'),
              icon: awakeOn
                  ? Icons.light_mode_rounded
                  : Icons.light_mode_outlined,
              tooltip: awakeOn
                  ? 'Keep Screen Awake: On'
                  : 'Keep Screen Awake: Off',
              isActive: awakeOn,
              activeColor: scratchColors.eagle,
              iconColor: Colors.white70,
              onPressed: onToggleKeepScreenAwake,
            ),
          ],
          const _RailDivider(),
          _RailIconButton(
            icon: Icons.my_location,
            tooltip: 'Center map',
            iconColor: hasPlayerGps ? scratchColors.playerGps : Colors.white70,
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
    return Container(width: 22, height: 1, color: const Color(0x1FFFFFFF));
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
    super.key,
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
      padding: const EdgeInsets.all(2),
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: isActive ? activeColor : Colors.transparent,
        ),
        child: IconButton(
          tooltip: tooltip,
          icon: Icon(
            icon,
            size: 19,
            color: isActive ? Colors.white : iconColor,
          ),
          style: IconButton.styleFrom(
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          constraints: const BoxConstraints(minWidth: 38, minHeight: 38),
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
    final colorScheme = Theme.of(context).colorScheme;
    final scratchColors = ScratchColors.of(context);
    final isGreen = mode == _PinPlacementMode.setGreen;
    final accent = isGreen ? scratchColors.pinFlag : colorScheme.primary;

    return GlassSurface(
      borderRadius: BorderRadius.circular(20),
      borderColor: accent,
      borderWidth: 1.5,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            isGreen ? Icons.flag_rounded : Icons.sports_golf,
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
      child: GlassSurface(
        borderRadius: BorderRadius.circular(18),
        borderColor: accentColor.withValues(alpha: 0.6),
        padding: const EdgeInsets.only(left: 10, right: 4, top: 4, bottom: 4),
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
  final Color gpsColor;

  const _PlayerPositionMarker({required this.gpsColor});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: gpsColor.withValues(alpha: 0.24),
        border: Border.all(color: gpsColor.withValues(alpha: 0.5), width: 1),
      ),
      alignment: Alignment.center,
      child: Container(
        width: 14,
        height: 14,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: gpsColor,
          border: Border.all(color: Colors.white, width: 2.5),
          boxShadow: const [BoxShadow(color: Color(0x88000000), blurRadius: 5)],
        ),
      ),
    );
  }
}

class _TeePinMarker extends StatelessWidget {
  final Color accentColor;

  const _TeePinMarker({required this.accentColor});

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: const Size(36, 36),
      painter: _TeeVectorPainter(accentColor: accentColor),
    );
  }
}

class _TeeVectorPainter extends CustomPainter {
  final Color accentColor;

  const _TeeVectorPainter({required this.accentColor});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width * 0.38;

    // Ground shadow
    canvas.drawCircle(
      center.translate(0, 2),
      radius + 1,
      Paint()
        ..color = const Color(0x73000000)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
    );

    // Dark carbon base medallion
    canvas.drawCircle(center, radius, Paint()..color = const Color(0xFF0B0D0F));

    // Emerald inner accent ring
    canvas.drawCircle(center, radius - 2.2, Paint()..color = accentColor);

    // Crisp white outer border
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0,
    );

    // Vector golf tee icon in center
    final teePath = Path()
      ..moveTo(center.dx - 5.2, center.dy - 4.2)
      ..quadraticBezierTo(
        center.dx,
        center.dy - 2.6,
        center.dx + 5.2,
        center.dy - 4.2,
      )
      ..lineTo(center.dx + 2.0, center.dy - 1.2)
      ..lineTo(center.dx + 1.1, center.dy + 5.6)
      ..lineTo(center.dx, center.dy + 7.2)
      ..lineTo(center.dx - 1.1, center.dy + 5.6)
      ..lineTo(center.dx - 2.0, center.dy - 1.2)
      ..close();

    canvas.drawPath(teePath, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(covariant _TeeVectorPainter oldDelegate) =>
      oldDelegate.accentColor != accentColor;
}

class _GreenPinMarker extends StatelessWidget {
  final Color flagColor;

  const _GreenPinMarker({required this.flagColor});

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: const Size(44, 48),
      painter: _GreenFlagVectorPainter(flagColor: flagColor),
    );
  }
}

class _GreenFlagVectorPainter extends CustomPainter {
  final Color flagColor;

  const _GreenFlagVectorPainter({required this.flagColor});

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cupY = size.height - 6.0;

    // Ground cup shadow
    canvas.drawOval(
      Rect.fromCenter(center: Offset(cx, cupY + 1), width: 16, height: 7),
      Paint()
        ..color = const Color(0x80000000)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.5),
    );

    // Cup ring (exact green pin anchor)
    canvas.drawOval(
      Rect.fromCenter(center: Offset(cx, cupY), width: 12, height: 5.5),
      Paint()..color = const Color(0xFF0B0D0F),
    );
    canvas.drawOval(
      Rect.fromCenter(center: Offset(cx, cupY), width: 12, height: 5.5),
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8,
    );

    // Flagstick shadow
    final poleTop = Offset(cx, 7.0);
    final poleBottom = Offset(cx, cupY);
    canvas.drawLine(
      poleTop.translate(1.2, 1),
      poleBottom.translate(1.2, 0),
      Paint()
        ..color = const Color(0x66000000)
        ..strokeWidth = 3.0
        ..strokeCap = StrokeCap.round,
    );

    // Pennant flag (waving sleek triangle)
    final flagPath = Path()
      ..moveTo(cx + 0.5, 8.0)
      ..quadraticBezierTo(cx + 10.0, 10.5, cx + 17.5, 14.5)
      ..quadraticBezierTo(cx + 9.5, 18.0, cx + 0.5, 22.0)
      ..close();

    canvas.drawPath(
      flagPath.shift(const Offset(1, 1.5)),
      Paint()
        ..color = const Color(0x66000000)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2),
    );
    canvas.drawPath(flagPath, Paint()..color = flagColor);
    canvas.drawPath(
      flagPath,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.9)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..strokeJoin = StrokeJoin.round,
    );

    // Flagstick shaft + top finial
    canvas.drawLine(
      poleTop,
      poleBottom,
      Paint()
        ..color = Colors.white
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawCircle(poleTop, 2.2, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(covariant _GreenFlagVectorPainter oldDelegate) =>
      oldDelegate.flagColor != flagColor;
}

class _ClearTargetChip extends StatelessWidget {
  final VoidCallback onClear;

  const _ClearTargetChip({super.key, required this.onClear});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: 'Clear Target',
      child: GlassSurface(
        borderRadius: BorderRadius.circular(20),
        borderColor: colorScheme.primary.withValues(alpha: 0.72),
        borderWidth: 1.2,
        onTap: onClear,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.gps_fixed_rounded, color: colorScheme.primary, size: 13),
            const SizedBox(width: 4),
            const Text(
              'Clear',
              maxLines: 1,
              softWrap: false,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: Colors.white,
                height: 1.0,
              ),
            ),
            const SizedBox(width: 3),
            const Icon(Icons.close, size: 13, color: Colors.white70),
          ],
        ),
      ),
    );
  }
}

class _InlineMeasurementBadge extends StatelessWidget {
  final String label;
  final Color accentColor;
  final IconData? icon;
  final bool showCarryDot;

  const _InlineMeasurementBadge({
    required this.label,
    required this.accentColor,
    this.icon,
    this.showCarryDot = false,
  });

  @override
  Widget build(BuildContext context) {
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: GlassSurface(
        borderRadius: BorderRadius.circular(14),
        borderColor: accentColor.withValues(alpha: 0.55),
        borderWidth: 1.0,
        blurSigma: 10.0,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (showCarryDot) ...[
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: accentColor,
                ),
              ),
              const SizedBox(width: 5),
            ] else if (icon != null) ...[
              Icon(icon, size: 11, color: accentColor),
              const SizedBox(width: 4),
            ],
            Text(
              label,
              maxLines: 1,
              softWrap: false,
              style: AppTheme.tabular(
                const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                  height: 1.1,
                  letterSpacing: 0.1,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DistanceArcLabel extends StatelessWidget {
  final int yards;
  final Color accentColor;

  const _DistanceArcLabel({required this.yards, required this.accentColor});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: const Color(0xBF090B0E),
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: accentColor.withValues(alpha: 0.5), width: 1),
      ),
      child: Text(
        '${yards}y',
        maxLines: 1,
        softWrap: false,
        style: AppTheme.tabular(
          TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w700,
            color: accentColor,
            height: 1.0,
          ),
        ),
      ),
    );
  }
}

class _TargetReticleMarker extends StatelessWidget {
  final Color accentColor;
  final bool isDragging;

  const _TargetReticleMarker({
    required this.accentColor,
    this.isDragging = false,
  });

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: const Size(64, 64),
      painter: _TargetReticlePainter(
        accentColor: accentColor,
        isDragging: isDragging,
      ),
    );
  }
}

class _TargetReticlePainter extends CustomPainter {
  final Color accentColor;
  final bool isDragging;

  const _TargetReticlePainter({
    required this.accentColor,
    this.isDragging = false,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final outerRadius = isDragging ? 20.0 : 16.0;
    final innerRadius = isDragging ? 8.0 : 6.5;

    // Expanded glowing emerald halo while dragging so target remains visible around thumb
    if (isDragging) {
      canvas.drawCircle(
        center,
        outerRadius + 9.0,
        Paint()
          ..color = accentColor.withValues(alpha: 0.34)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7.0),
      );
      canvas.drawCircle(
        center,
        outerRadius + 6.5,
        Paint()
          ..color = accentColor.withValues(alpha: 0.85)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6,
      );
    }

    // Soft dark halo for high legibility over sunlit fairways & bunkers
    canvas.drawCircle(
      center,
      outerRadius + 2.5,
      Paint()
        ..color = const Color(0x73000000)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3.5),
    );

    // Translucent carbon glass fill inside reticle ring
    canvas.drawCircle(
      center,
      outerRadius,
      Paint()..color = const Color(0x66090B0E),
    );

    // Crisp white outer precision ring (emerald-tinted when actively dragging)
    canvas.drawCircle(
      center,
      outerRadius,
      Paint()
        ..color = isDragging ? accentColor : Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = isDragging ? 2.4 : 2.0,
    );

    // Four cardinal crosshair ticks (outer ring -> inner ring)
    final tickShadowPaint = Paint()
      ..color = const Color(0x88000000)
      ..strokeWidth = 3.2
      ..strokeCap = StrokeCap.round;
    final tickPaint = Paint()
      ..color = Colors.white
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round;

    final outerTick = outerRadius + 4.5;
    final innerTick = innerRadius + 2.5;
    final ticks = <(Offset, Offset)>[
      (
        Offset(center.dx, center.dy - outerTick),
        Offset(center.dx, center.dy - innerTick),
      ),
      (
        Offset(center.dx, center.dy + innerTick),
        Offset(center.dx, center.dy + outerTick),
      ),
      (
        Offset(center.dx - outerTick, center.dy),
        Offset(center.dx - innerTick, center.dy),
      ),
      (
        Offset(center.dx + innerTick, center.dy),
        Offset(center.dx + outerTick, center.dy),
      ),
    ];

    for (final (start, end) in ticks) {
      canvas.drawLine(start, end, tickShadowPaint);
      canvas.drawLine(start, end, tickPaint);
    }

    // Inner emerald accent ring + center pinpoint dot
    canvas.drawCircle(
      center,
      innerRadius,
      Paint()
        ..color = accentColor.withValues(alpha: 0.9)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );
    canvas.drawCircle(
      center,
      isDragging ? 3.5 : 3.0,
      Paint()..color = accentColor,
    );
    canvas.drawCircle(
      center,
      isDragging ? 3.5 : 3.0,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1,
    );
  }

  @override
  bool shouldRepaint(covariant _TargetReticlePainter oldDelegate) =>
      oldDelegate.accentColor != accentColor ||
      oldDelegate.isDragging != isDragging;
}

/// Eager [PanGestureRecognizer] for the draggable Target Reticle whose
/// acceptance threshold sits below `FlutterMap`'s 18px vertical/horizontal
/// drag recognizers so dragging the reticle never fights map panning, while
/// stationary taps still cleanly dismiss the target.
class _ReticlePanGestureRecognizer extends PanGestureRecognizer {
  @override
  bool hasSufficientGlobalDistanceToAccept(
    PointerDeviceKind pointerDeviceKind,
    double? deviceTouchSlop,
  ) {
    final touchSlop = deviceTouchSlop ?? kTouchSlop;
    return globalDistanceMoved.abs() > touchSlop * 0.35;
  }
}
