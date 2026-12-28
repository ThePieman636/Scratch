import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/course.dart';
import '../models/round.dart';
import '../providers/round_provider.dart';
import '../services/course_api_service.dart';
import '../services/location_course_search_service.dart';
import '../services/location_service.dart';
import '../theme/app_theme.dart';
import '../widgets/ui/scratch_card.dart';
import '../widgets/ui/scratch_logo.dart';
import 'scorecard_screen.dart';

enum _NewRoundMode { search, custom }

class NewRoundScreen extends ConsumerStatefulWidget {
  const NewRoundScreen({super.key});

  @override
  ConsumerState<NewRoundScreen> createState() => _NewRoundScreenState();
}

class _NewRoundScreenState extends ConsumerState<NewRoundScreen> {
  final _customFormKey = GlobalKey<FormState>();
  final _searchController = TextEditingController();
  final _customCourseController = TextEditingController();

  _NewRoundMode _mode = _NewRoundMode.search;
  RoundLength _selectedLength = RoundLength.eighteen;

  // Unified search state
  bool _isSearching = false;
  bool _hasSearched = false;
  String? _searchError;
  String? _searchInfoNotice;
  UnifiedCourseSearchSource? _resultSource;
  List<CourseSummary> _apiResults = const [];
  List<NearbyGolfCourse> _locationResults = const [];
  SearchRadiusOption _selectedRadius = SearchRadiusOption.miles15;
  bool _isStateLocationResult = false;
  bool _isDirectNameLookupResult = false;
  bool _skipApiHydration = false;
  String? _resolvedLocationHeader;
  String? _lastLocationQuery;
  GpsCoordinate? _lastNearMeCoords;

  // Selected course state (shared across API & Location search)
  bool _isLoadingCourse = false;
  Course? _selectedCourse;
  TeeBox? _selectedTee;
  String? _selectedCourseNotice;

  @override
  void dispose() {
    _searchController.dispose();
    _customCourseController.dispose();
    super.dispose();
  }

  Future<void> _performUnifiedSearch({
    SearchRadiusOption? radiusOverride,
  }) async {
    final query = _searchController.text.trim();
    if (query.isEmpty) {
      setState(() {
        _searchError =
            'Enter a course name, city, state, or ZIP code, or tap Near Me.';
      });
      return;
    }

    final isStateQuery = matchUsStateQuery(query) != null;
    var effectiveRadius = radiusOverride ?? _selectedRadius;
    if (isStateQuery && radiusOverride == null) {
      effectiveRadius = SearchRadiusOption.statewide;
    } else if (!isStateQuery &&
        effectiveRadius == SearchRadiusOption.statewide) {
      effectiveRadius = SearchRadiusOption.miles30;
    }

    setState(() {
      _selectedRadius = effectiveRadius;
      _isSearching = true;
      _hasSearched = true;
      _searchError = null;
      _searchInfoNotice = null;
      _skipApiHydration = false;
      _lastNearMeCoords = null;
      _selectedCourse = null;
      _selectedTee = null;
      _selectedCourseNotice = null;
    });

    try {
      final result = await ref
          .read(locationCourseSearchServiceProvider)
          .searchUnified(
            query: query,
            radius: effectiveRadius,
            courseApiService: ref.read(courseApiServiceProvider),
          );
      if (!mounted) return;

      if (result.source == UnifiedCourseSearchSource.location &&
          result.locationResult != null) {
        final locationResult = result.locationResult!;
        final resolvedName = locationResult.resolvedLocation?.displayName;
        final String? headerPrefix;
        if (result.isDirectNameLookup) {
          headerPrefix = null;
        } else {
          headerPrefix = locationResult.isStatewide
              ? 'Courses in ${locationResult.resolvedLocation?.stateName ?? query}'
              : 'Within ${effectiveRadius.label} of ${resolvedName != null && resolvedName.isNotEmpty ? resolvedName : query}';
        }

        setState(() {
          _resultSource = UnifiedCourseSearchSource.location;
          _apiResults = const [];
          _locationResults = locationResult.courses;
          _resolvedLocationHeader = headerPrefix;
          _lastLocationQuery = result.isDirectNameLookup ? null : query;
          _isDirectNameLookupResult = result.isDirectNameLookup;
          _isStateLocationResult =
              !result.isDirectNameLookup &&
              (isStateQuery ||
                  (locationResult.resolvedLocation?.isState ?? false));
          _skipApiHydration = result.courseApiUnavailable;
          _searchInfoNotice = result.fallbackNotice;
          _isSearching = false;
        });
      } else {
        setState(() {
          _resultSource = UnifiedCourseSearchSource.courseApi;
          _apiResults = result.apiCourses;
          _locationResults = const [];
          _resolvedLocationHeader = null;
          _lastLocationQuery = null;
          _isDirectNameLookupResult = false;
          _isStateLocationResult = false;
          _skipApiHydration = result.courseApiUnavailable;
          _searchInfoNotice = result.fallbackNotice;
          _isSearching = false;
        });
      }
    } on CourseApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _resultSource = null;
        _apiResults = const [];
        _locationResults = const [];
        _resolvedLocationHeader = null;
        _lastLocationQuery = null;
        _isDirectNameLookupResult = false;
        _isStateLocationResult = false;
        _skipApiHydration = false;
        _searchInfoNotice = null;
        _searchError = error.message;
        _isSearching = false;
      });
    } on LocationCourseSearchException catch (error) {
      if (!mounted) return;
      setState(() {
        _resultSource = null;
        _apiResults = const [];
        _locationResults = const [];
        _resolvedLocationHeader = null;
        _lastLocationQuery = null;
        _isDirectNameLookupResult = false;
        _isStateLocationResult = false;
        _skipApiHydration = false;
        _searchInfoNotice = null;
        _searchError = error.message;
        _isSearching = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _resultSource = null;
        _apiResults = const [];
        _locationResults = const [];
        _resolvedLocationHeader = null;
        _lastLocationQuery = null;
        _isDirectNameLookupResult = false;
        _isStateLocationResult = false;
        _skipApiHydration = false;
        _searchInfoNotice = null;
        _searchError = 'Could not search courses right now. Try Custom Course.';
        _isSearching = false;
      });
    }
  }

  Future<void> _performLocationRadiusRefresh(
    String query,
    SearchRadiusOption radius,
  ) async {
    setState(() {
      _selectedRadius = radius;
      _isSearching = true;
      _searchError = null;
      _selectedCourse = null;
      _selectedTee = null;
      _selectedCourseNotice = null;
    });

    try {
      final locationResult = await ref
          .read(locationCourseSearchServiceProvider)
          .searchByLocationQuery(query: query, radius: radius);
      if (!mounted) return;

      final resolvedName = locationResult.resolvedLocation?.displayName;
      final headerPrefix = locationResult.isStatewide
          ? 'Courses in ${locationResult.resolvedLocation?.stateName ?? query}'
          : 'Within ${radius.label} of ${resolvedName != null && resolvedName.isNotEmpty ? resolvedName : query}';

      setState(() {
        _resultSource = UnifiedCourseSearchSource.location;
        _apiResults = const [];
        _locationResults = locationResult.courses;
        _resolvedLocationHeader = headerPrefix;
        _isDirectNameLookupResult = false;
        _isStateLocationResult =
            matchUsStateQuery(query) != null ||
            (locationResult.resolvedLocation?.isState ?? false);
        _isSearching = false;
      });
    } on LocationCourseSearchException catch (error) {
      if (!mounted) return;
      setState(() {
        _locationResults = const [];
        _resolvedLocationHeader = null;
        _searchError = error.message;
        _isSearching = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _locationResults = const [];
        _resolvedLocationHeader = null;
        _searchError =
            'Could not update location search right now. Try Custom Course.';
        _isSearching = false;
      });
    }
  }

  Future<void> _performNearMeSearch({
    SearchRadiusOption? radiusOverride,
    bool reuseCachedCoords = false,
  }) async {
    var effectiveRadius = radiusOverride ?? _selectedRadius;
    if (effectiveRadius == SearchRadiusOption.statewide) {
      effectiveRadius = SearchRadiusOption.miles15;
    }

    setState(() {
      _selectedRadius = effectiveRadius;
      _isSearching = true;
      _hasSearched = true;
      _searchError = null;
      _searchInfoNotice = null;
      _skipApiHydration = false;
      _selectedCourse = null;
      _selectedTee = null;
      _selectedCourseNotice = null;
    });

    try {
      final coords = (reuseCachedCoords && _lastNearMeCoords != null)
          ? _lastNearMeCoords!
          : await ref.read(locationServiceProvider).getCurrentPosition();

      final result = await ref
          .read(locationCourseSearchServiceProvider)
          .searchNearCoordinates(
            latitude: coords.latitude,
            longitude: coords.longitude,
            radiusMiles: effectiveRadius.miles ?? 15,
          );
      if (!mounted) return;

      setState(() {
        _resultSource = UnifiedCourseSearchSource.location;
        _apiResults = const [];
        _lastNearMeCoords = coords;
        _lastLocationQuery = null;
        _isDirectNameLookupResult = false;
        _isStateLocationResult = false;
        _locationResults = result.courses;
        _resolvedLocationHeader =
            'Within ${effectiveRadius.label} of your location';
        _isSearching = false;
      });
    } on LocationException catch (error) {
      if (!mounted) return;
      setState(() {
        _resultSource = null;
        _apiResults = const [];
        _locationResults = const [];
        _resolvedLocationHeader = null;
        _searchError = error.message;
        _isSearching = false;
      });
    } on LocationCourseSearchException catch (error) {
      if (!mounted) return;
      setState(() {
        _resultSource = null;
        _apiResults = const [];
        _locationResults = const [];
        _resolvedLocationHeader = null;
        _searchError = error.message;
        _isSearching = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _resultSource = null;
        _apiResults = const [];
        _locationResults = const [];
        _resolvedLocationHeader = null;
        _searchError =
            'Could not find courses near you right now. Try searching a city or ZIP.';
        _isSearching = false;
      });
    }
  }

  void _selectRadius(SearchRadiusOption radius) {
    if (_selectedRadius == radius || _isSearching) return;
    setState(() {
      _selectedRadius = radius;
    });

    if (_resultSource != UnifiedCourseSearchSource.location) return;

    if (_lastNearMeCoords != null && radius != SearchRadiusOption.statewide) {
      _performNearMeSearch(radiusOverride: radius, reuseCachedCoords: true);
    } else if (_lastLocationQuery != null && _lastLocationQuery!.isNotEmpty) {
      _performLocationRadiusRefresh(_lastLocationQuery!, radius);
    }
  }

  Future<void> _selectCourse(CourseSummary summary) async {
    setState(() {
      _isLoadingCourse = true;
      _searchError = null;
      _selectedCourseNotice = null;
    });

    try {
      final course = await ref
          .read(courseApiServiceProvider)
          .getCourseById(summary.id);
      if (!mounted) return;
      final defaultTee = course.allTees.isNotEmpty
          ? course.allTees.first
          : null;
      setState(() {
        _selectedCourse = course;
        _selectedTee = defaultTee;
        if (defaultTee != null && defaultTee.holes.length <= 9) {
          _selectedLength = RoundLength.nine;
        }
        _isLoadingCourse = false;
      });
    } on CourseApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _searchError = error.message;
        _isLoadingCourse = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _searchError = 'Could not load course details. Please try again.';
        _isLoadingCourse = false;
      });
    }
  }

  Future<void> _selectNearbyCourse(NearbyGolfCourse nearby) async {
    setState(() {
      _isLoadingCourse = true;
      _searchError = null;
      _selectedCourseNotice = null;
    });

    final hydrated = await ref
        .read(locationCourseSearchServiceProvider)
        .hydrateNearbyCourse(
          nearby: nearby,
          courseApiService: ref.read(courseApiServiceProvider),
          skipApiLookup: _skipApiHydration,
        );
    if (!mounted) return;

    final course = hydrated.course;
    final defaultTee = course.allTees.isNotEmpty ? course.allTees.first : null;

    setState(() {
      _selectedCourse = course;
      _selectedTee = defaultTee;
      _selectedCourseNotice = hydrated.fallbackNotice;
      if (defaultTee != null && defaultTee.holes.length <= 9) {
        _selectedLength = RoundLength.nine;
      }
      _isLoadingCourse = false;
    });
  }

  void _selectTee(TeeBox tee) {
    setState(() {
      _selectedTee = tee;
      if (tee.holes.length <= 9) {
        _selectedLength = RoundLength.nine;
      }
    });
  }

  void _switchToCustomMode() {
    final currentQuery = _searchController.text.trim();
    if (_customCourseController.text.trim().isEmpty &&
        currentQuery.isNotEmpty &&
        !isLikelyLocationQuery(currentQuery)) {
      _customCourseController.text = currentQuery;
    }
    setState(() {
      _mode = _NewRoundMode.custom;
    });
  }

  void _startRound() {
    if (_mode == _NewRoundMode.custom) {
      if (!_customFormKey.currentState!.validate()) return;
      ref
          .read(roundProvider.notifier)
          .startNewRound(
            courseName: _customCourseController.text.trim(),
            length: _selectedLength,
          );
    } else {
      final course = _selectedCourse;
      if (course == null) return;
      final tee = _selectedTee;
      final holes = (tee != null && tee.holes.isNotEmpty)
          ? tee.toRoundHoles(_selectedLength)
          : null;
      ref
          .read(roundProvider.notifier)
          .startNewRound(
            courseId: course.id,
            courseName: course.displayName,
            courseLatitude: course.location?.latitude,
            courseLongitude: course.location?.longitude,
            length: _selectedLength,
            holes: holes,
          );
    }

    Navigator.push(
      context,
      MaterialPageRoute(builder: (context) => const ScorecardScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final canStart =
        _mode == _NewRoundMode.custom ||
        (_selectedCourse != null && !_isLoadingCourse);

    return Scaffold(
      appBar: AppBar(title: const Text('New Round')),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SegmentedButton<_NewRoundMode>(
                segments: const [
                  ButtonSegment<_NewRoundMode>(
                    value: _NewRoundMode.search,
                    icon: Icon(Icons.search),
                    label: Text('Search Course'),
                  ),
                  ButtonSegment<_NewRoundMode>(
                    value: _NewRoundMode.custom,
                    icon: Icon(Icons.edit),
                    label: Text('Custom Course'),
                  ),
                ],
                selected: {_mode},
                onSelectionChanged: (selection) {
                  setState(() {
                    _mode = selection.first;
                  });
                },
              ),
              const SizedBox(height: 16),
              Expanded(
                child: _mode == _NewRoundMode.custom
                    ? _buildCustomCourseForm(colorScheme)
                    : _buildCourseSearchSection(colorScheme),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: canStart ? _startRound : null,
                child: const Text('Start Round'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCustomCourseForm(ColorScheme colorScheme) {
    return Form(
      key: _customFormKey,
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Course Name',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: colorScheme.onSurface,
              ),
            ),
            const SizedBox(height: 8),
            TextFormField(
              controller: _customCourseController,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.done,
              onFieldSubmitted: (_) => _startRound(),
              decoration: const InputDecoration(hintText: 'e.g. Pebble Beach'),
              validator: (value) {
                if (value == null || value.trim().isEmpty) {
                  return 'Please enter a course name';
                }
                return null;
              },
            ),
            const SizedBox(height: 24),
            _buildRoundLengthSelector(colorScheme, allowEighteen: true),
          ],
        ),
      ),
    );
  }

  Widget _buildCourseSearchSection(ColorScheme colorScheme) {
    if (_selectedCourse != null) {
      return _buildSelectedCourseDetails(colorScheme, _selectedCourse!);
    }

    final showRadiusChips =
        _resultSource == UnifiedCourseSearchSource.location &&
        !_isDirectNameLookupResult;
    final radiusOptions = <SearchRadiusOption>[
      SearchRadiusOption.miles15,
      SearchRadiusOption.miles30,
      SearchRadiusOption.miles50,
      if (_isStateLocationResult) SearchRadiusOption.statewide,
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: TextField(
                key: const ValueKey('unified-course-search-field'),
                controller: _searchController,
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => _performUnifiedSearch(),
                decoration: const InputDecoration(
                  hintText: 'Search course, city, state, or ZIP...',
                ),
              ),
            ),
            const SizedBox(width: 8),
            IconButton.outlined(
              key: const ValueKey('near-me-button'),
              tooltip: 'Near Me',
              onPressed: _isSearching ? null : _performNearMeSearch,
              icon: const Icon(Icons.my_location),
              style: IconButton.styleFrom(
                foregroundColor: colorScheme.onSurface,
                backgroundColor: colorScheme.surface,
                side: BorderSide(color: colorScheme.outline),
                minimumSize: const Size(48, 52),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton(
              onPressed: _isSearching ? null : _performUnifiedSearch,
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 15,
                ),
              ),
              child: const Text('Search'),
            ),
          ],
        ),
        if (showRadiusChips) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: radiusOptions
                .map(
                  (option) => ChoiceChip(
                    label: Text(option.label),
                    selected: _selectedRadius == option,
                    onSelected: _isSearching
                        ? null
                        : (_) => _selectRadius(option),
                  ),
                )
                .toList(),
          ),
        ],
        const SizedBox(height: 12),
        if (_searchError != null) ...[
          _buildErrorCard(colorScheme, _searchError!),
          const SizedBox(height: 12),
        ],
        if (_searchInfoNotice != null &&
            !_isSearching &&
            !_isLoadingCourse) ...[
          Container(
            key: const ValueKey('search-fallback-notice'),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: colorScheme.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: colorScheme.outline),
            ),
            child: Row(
              children: [
                Icon(Icons.map_outlined, size: 16, color: colorScheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _searchInfoNotice!,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
        ],
        if (showRadiusChips &&
            _resolvedLocationHeader != null &&
            !_isSearching &&
            !_isLoadingCourse &&
            _locationResults.isNotEmpty) ...[
          Text(
            '$_resolvedLocationHeader • ${_locationResults.length} ${_locationResults.length == 1 ? 'course' : 'courses'}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 8),
        ],
        Expanded(child: _buildSearchResultsBody(colorScheme)),
      ],
    );
  }

  Widget _buildSearchResultsBody(ColorScheme colorScheme) {
    if (_isSearching || _isLoadingCourse) {
      return const Center(child: CircularProgressIndicator());
    }

    if (!_hasSearched) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const ScratchLogo(height: 36, opacity: 0.12),
              const SizedBox(height: 16),
              Text(
                'Search by course name, city, state, or ZIP code — or tap Near Me to find nearby golf courses.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: colorScheme.onSurfaceVariant,
                  fontSize: 14,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (_resultSource == UnifiedCourseSearchSource.location) {
      if (_locationResults.isEmpty) {
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'No golf courses found in this area.',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: colorScheme.onSurface,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Try a wider radius or enter a custom course.',
                style: TextStyle(
                  fontSize: 13,
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: _switchToCustomMode,
                child: const Text('Use Custom Course'),
              ),
            ],
          ),
        );
      }

      return ListView.separated(
        itemCount: _locationResults.length,
        separatorBuilder: (_, _) => const SizedBox(height: 8),
        itemBuilder: (context, index) {
          final course = _locationResults[index];
          final locationLabel = course.locationLabel;
          final distanceLabel = course.formattedDistance;
          return ScratchCard(
            borderRadius: 14,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            onTap: () => _selectNearbyCourse(course),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        course.name,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: colorScheme.onSurface,
                        ),
                      ),
                      if (locationLabel != null) ...[
                        const SizedBox(height: 2),
                        Text(
                          locationLabel,
                          style: TextStyle(
                            fontSize: 13,
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (distanceLabel != null) ...[
                  const SizedBox(width: 8),
                  Text(
                    distanceLabel,
                    style: AppTheme.tabular(
                      TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: colorScheme.primary,
                      ),
                    ),
                  ),
                ],
                const SizedBox(width: 4),
                Icon(Icons.chevron_right, color: colorScheme.onSurfaceVariant),
              ],
            ),
          );
        },
      );
    }

    if (_apiResults.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'No courses found.',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: colorScheme.onSurface,
              ),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: _switchToCustomMode,
              child: const Text('Use Custom Course'),
            ),
          ],
        ),
      );
    }

    return ListView.separated(
      itemCount: _apiResults.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final course = _apiResults[index];
        final locationLabel = course.location?.displayLabel;
        return ScratchCard(
          borderRadius: 14,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          onTap: () => _selectCourse(course),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      course.displayName,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: colorScheme.onSurface,
                      ),
                    ),
                    if (locationLabel != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        locationLabel,
                        style: TextStyle(
                          fontSize: 13,
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Icon(Icons.chevron_right, color: colorScheme.onSurfaceVariant),
            ],
          ),
        );
      },
    );
  }

  Widget _buildErrorCard(ColorScheme colorScheme, String message) {
    return ScratchCard(
      borderRadius: 12,
      padding: const EdgeInsets.all(12),
      borderColor: colorScheme.error.withValues(alpha: 0.7),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            message,
            style: TextStyle(color: colorScheme.error, fontSize: 14),
          ),
          const SizedBox(height: 8),
          TextButton(
            onPressed: _switchToCustomMode,
            style: TextButton.styleFrom(
              padding: EdgeInsets.zero,
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: const Text('Enter a custom course instead'),
          ),
        ],
      ),
    );
  }

  Widget _buildSelectedCourseDetails(ColorScheme colorScheme, Course course) {
    final tees = course.allTees;
    final hasBothGenders =
        course.maleTees.isNotEmpty && course.femaleTees.isNotEmpty;
    final allowEighteen =
        _selectedTee == null || _selectedTee!.holes.length > 9;

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ScratchCard(
            borderColor: colorScheme.primary,
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        course.displayName,
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: colorScheme.onSurface,
                        ),
                      ),
                      if (course.location?.displayLabel != null) ...[
                        const SizedBox(height: 4),
                        Text(
                          course.location!.displayLabel!,
                          style: TextStyle(
                            fontSize: 13,
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                TextButton(
                  onPressed: () {
                    setState(() {
                      _selectedCourse = null;
                      _selectedTee = null;
                      _selectedCourseNotice = null;
                    });
                  },
                  child: const Text('Change'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          Text(
            'Tee Box',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: colorScheme.onSurface,
            ),
          ),
          const SizedBox(height: 8),
          if (tees.isEmpty)
            Text(
              _selectedCourseNotice ??
                  'No tee box data available. Default pars will be used.',
              style: TextStyle(
                color: colorScheme.onSurfaceVariant,
                fontSize: 14,
              ),
            )
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: tees.map((tee) {
                final isSelected = identical(tee, _selectedTee);
                final genderSuffix = hasBothGenders
                    ? ' (${tee.gender == 'female' ? 'W' : 'M'})'
                    : '';
                final detailParts = <String>[
                  if (tee.totalYards != null) '${tee.totalYards} yds',
                  if (tee.parTotal != null) 'Par ${tee.parTotal}',
                ];
                final label = detailParts.isEmpty
                    ? '${tee.teeName}$genderSuffix'
                    : '${tee.teeName}$genderSuffix • ${detailParts.join(' · ')}';
                return ChoiceChip(
                  label: Text(
                    label,
                    style: AppTheme.tabular(const TextStyle()),
                  ),
                  selected: isSelected,
                  onSelected: (_) => _selectTee(tee),
                );
              }).toList(),
            ),
          const SizedBox(height: 24),
          _buildRoundLengthSelector(colorScheme, allowEighteen: allowEighteen),
        ],
      ),
    );
  }

  Widget _buildRoundLengthSelector(
    ColorScheme colorScheme, {
    required bool allowEighteen,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Round Length',
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            color: colorScheme.onSurface,
          ),
        ),
        const SizedBox(height: 8),
        SegmentedButton<RoundLength>(
          segments: [
            const ButtonSegment<RoundLength>(
              value: RoundLength.nine,
              label: Text('9 Holes'),
            ),
            ButtonSegment<RoundLength>(
              value: RoundLength.eighteen,
              label: const Text('18 Holes'),
              enabled: allowEighteen,
            ),
          ],
          selected: {_selectedLength},
          onSelectionChanged: (selection) {
            setState(() {
              _selectedLength = selection.first;
            });
          },
        ),
      ],
    );
  }
}
