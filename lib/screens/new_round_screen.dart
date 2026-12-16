import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/course.dart';
import '../models/round.dart';
import '../providers/round_provider.dart';
import '../services/course_api_service.dart';
import '../services/location_course_search_service.dart';
import '../services/location_service.dart';
import 'scorecard_screen.dart';

enum _NewRoundMode { search, custom }

enum _CourseSearchMode { courseName, location }

class NewRoundScreen extends ConsumerStatefulWidget {
  const NewRoundScreen({super.key});

  @override
  ConsumerState<NewRoundScreen> createState() => _NewRoundScreenState();
}

class _NewRoundScreenState extends ConsumerState<NewRoundScreen> {
  final _customFormKey = GlobalKey<FormState>();
  final _searchController = TextEditingController();
  final _locationController = TextEditingController();
  final _customCourseController = TextEditingController();

  _NewRoundMode _mode = _NewRoundMode.search;
  _CourseSearchMode _searchMode = _CourseSearchMode.courseName;
  RoundLength _selectedLength = RoundLength.eighteen;

  // Course Name search state
  bool _isSearching = false;
  bool _hasSearched = false;
  String? _searchError;
  List<CourseSummary> _searchResults = const [];

  // Location search state
  SearchRadiusOption _selectedRadius = SearchRadiusOption.miles15;
  bool _isSearchingLocation = false;
  bool _hasSearchedLocation = false;
  bool _isStateInput = false;
  String? _locationError;
  String? _resolvedLocationHeader;
  GpsCoordinate? _lastNearMeCoords;
  List<NearbyGolfCourse> _locationResults = const [];

  // Selected course state (shared across Course Name & Location search)
  bool _isLoadingCourse = false;
  Course? _selectedCourse;
  TeeBox? _selectedTee;
  String? _selectedCourseNotice;

  @override
  void initState() {
    super.initState();
    _locationController.addListener(_onLocationInputChanged);
  }

  @override
  void dispose() {
    _locationController.removeListener(_onLocationInputChanged);
    _searchController.dispose();
    _locationController.dispose();
    _customCourseController.dispose();
    super.dispose();
  }

  void _onLocationInputChanged() {
    final isState = matchUsStateQuery(_locationController.text) != null;
    if (isState == _isStateInput) return;
    setState(() {
      _isStateInput = isState;
      if (!isState && _selectedRadius == SearchRadiusOption.statewide) {
        _selectedRadius = SearchRadiusOption.miles30;
      }
    });
  }

  Future<void> _performSearch() async {
    final query = _searchController.text.trim();
    if (query.isEmpty) {
      setState(() {
        _searchError = 'Enter a course name to search.';
      });
      return;
    }

    setState(() {
      _isSearching = true;
      _hasSearched = true;
      _searchError = null;
      _selectedCourse = null;
      _selectedTee = null;
      _selectedCourseNotice = null;
    });

    try {
      final results = await ref
          .read(courseApiServiceProvider)
          .searchCourses(query);
      if (!mounted) return;
      setState(() {
        _searchResults = results;
        _isSearching = false;
      });
    } on CourseApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _searchResults = const [];
        _searchError = error.message;
        _isSearching = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _searchResults = const [];
        _searchError = 'Could not search courses right now. Try Custom Course.';
        _isSearching = false;
      });
    }
  }

  Future<void> _performLocationSearch({
    SearchRadiusOption? radiusOverride,
  }) async {
    final query = _locationController.text.trim();
    if (query.isEmpty) {
      setState(() {
        _locationError = 'Enter a US city, state, or ZIP code, or tap Near Me.';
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
      _isStateInput = isStateQuery;
      _selectedRadius = effectiveRadius;
      _isSearchingLocation = true;
      _hasSearchedLocation = true;
      _locationError = null;
      _lastNearMeCoords = null;
      _selectedCourse = null;
      _selectedTee = null;
      _selectedCourseNotice = null;
    });

    try {
      final result = await ref
          .read(locationCourseSearchServiceProvider)
          .searchByLocationQuery(query: query, radius: effectiveRadius);
      if (!mounted) return;

      final resolvedName = result.resolvedLocation?.displayName;
      final headerPrefix = result.isStatewide
          ? 'Courses in ${result.resolvedLocation?.stateName ?? query}'
          : 'Within ${effectiveRadius.label} of ${resolvedName != null && resolvedName.isNotEmpty ? resolvedName : query}';

      setState(() {
        _locationResults = result.courses;
        _resolvedLocationHeader = headerPrefix;
        _isStateInput =
            isStateQuery || (result.resolvedLocation?.isState ?? false);
        _isSearchingLocation = false;
      });
    } on LocationCourseSearchException catch (error) {
      if (!mounted) return;
      setState(() {
        _locationResults = const [];
        _resolvedLocationHeader = null;
        _locationError = error.message;
        _isSearchingLocation = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _locationResults = const [];
        _resolvedLocationHeader = null;
        _locationError =
            'Could not search courses by location right now. Try Course Name or Custom Course.';
        _isSearchingLocation = false;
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
      _isSearchingLocation = true;
      _hasSearchedLocation = true;
      _locationError = null;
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
        _lastNearMeCoords = coords;
        _locationResults = result.courses;
        _resolvedLocationHeader =
            'Within ${effectiveRadius.label} of your location';
        _isSearchingLocation = false;
      });
    } on LocationException catch (error) {
      if (!mounted) return;
      setState(() {
        _locationResults = const [];
        _resolvedLocationHeader = null;
        _locationError = error.message;
        _isSearchingLocation = false;
      });
    } on LocationCourseSearchException catch (error) {
      if (!mounted) return;
      setState(() {
        _locationResults = const [];
        _resolvedLocationHeader = null;
        _locationError = error.message;
        _isSearchingLocation = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _locationResults = const [];
        _resolvedLocationHeader = null;
        _locationError =
            'Could not find courses near you right now. Try searching a city or ZIP.';
        _isSearchingLocation = false;
      });
    }
  }

  void _selectRadius(SearchRadiusOption radius) {
    if (_selectedRadius == radius) return;
    setState(() {
      _selectedRadius = radius;
    });

    if (!_hasSearchedLocation || _isSearchingLocation) return;

    if (_lastNearMeCoords != null && radius != SearchRadiusOption.statewide) {
      _performNearMeSearch(radiusOverride: radius, reuseCachedCoords: true);
    } else if (_locationController.text.trim().isNotEmpty) {
      _performLocationSearch(radiusOverride: radius);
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
      _locationError = null;
      _selectedCourseNotice = null;
    });

    final hydrated = await ref
        .read(locationCourseSearchServiceProvider)
        .hydrateNearbyCourse(
          nearby: nearby,
          courseApiService: ref.read(courseApiServiceProvider),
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
    if (_customCourseController.text.trim().isEmpty) {
      if (_searchMode == _CourseSearchMode.courseName &&
          _searchController.text.trim().isNotEmpty) {
        _customCourseController.text = _searchController.text.trim();
      }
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
      appBar: AppBar(
        title: const Text('New Round'),
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        foregroundColor: colorScheme.onSurface,
        elevation: 0,
      ),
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
              ElevatedButton(
                onPressed: canStart ? _startRound : null,
                style: ElevatedButton.styleFrom(
                  backgroundColor: colorScheme.primary,
                  foregroundColor: colorScheme.onPrimary,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  textStyle: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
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
                fontSize: 16,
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
              decoration: _inputDecoration(
                colorScheme,
                hintText: 'e.g. Pebble Beach',
              ),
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

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SegmentedButton<_CourseSearchMode>(
          segments: const [
            ButtonSegment<_CourseSearchMode>(
              value: _CourseSearchMode.courseName,
              icon: Icon(Icons.golf_course),
              label: Text('Course Name'),
            ),
            ButtonSegment<_CourseSearchMode>(
              value: _CourseSearchMode.location,
              icon: Icon(Icons.location_on_outlined),
              label: Text('Location'),
            ),
          ],
          selected: {_searchMode},
          onSelectionChanged: (selection) {
            setState(() {
              _searchMode = selection.first;
            });
          },
        ),
        const SizedBox(height: 12),
        Expanded(
          child: _searchMode == _CourseSearchMode.courseName
              ? _buildCourseNameSearchTab(colorScheme)
              : _buildLocationSearchTab(colorScheme),
        ),
      ],
    );
  }

  Widget _buildCourseNameSearchTab(ColorScheme colorScheme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: TextField(
                controller: _searchController,
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => _performSearch(),
                decoration: _inputDecoration(
                  colorScheme,
                  hintText: 'Search golf courses...',
                ),
              ),
            ),
            const SizedBox(width: 8),
            ElevatedButton(
              onPressed: _isSearching ? null : _performSearch,
              style: ElevatedButton.styleFrom(
                backgroundColor: colorScheme.primary,
                foregroundColor: colorScheme.onPrimary,
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 18,
                ),
              ),
              child: const Text('Search'),
            ),
          ],
        ),
        const SizedBox(height: 16),
        if (_searchError != null) ...[
          _buildErrorCard(colorScheme, _searchError!),
          const SizedBox(height: 12),
        ],
        Expanded(
          child: _isSearching || _isLoadingCourse
              ? const Center(child: CircularProgressIndicator())
              : !_hasSearched
              ? Center(
                  child: Text(
                    'Search for a course to pre-fill hole pars and yardages, or switch to Location or Custom Course.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: colorScheme.secondary,
                      fontSize: 14,
                    ),
                  ),
                )
              : _searchResults.isEmpty
              ? Center(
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
                )
              : ListView.separated(
                  itemCount: _searchResults.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final course = _searchResults[index];
                    final locationLabel = course.location?.displayLabel;
                    return Material(
                      color: colorScheme.surface,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: BorderSide(color: colorScheme.outline),
                      ),
                      child: ListTile(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        title: Text(
                          course.displayName,
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            color: colorScheme.onSurface,
                          ),
                        ),
                        subtitle: locationLabel != null
                            ? Text(
                                locationLabel,
                                style: TextStyle(color: colorScheme.secondary),
                              )
                            : null,
                        trailing: Icon(
                          Icons.chevron_right,
                          color: colorScheme.secondary,
                        ),
                        onTap: () => _selectCourse(course),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildLocationSearchTab(ColorScheme colorScheme) {
    final radiusOptions = <SearchRadiusOption>[
      SearchRadiusOption.miles15,
      SearchRadiusOption.miles30,
      SearchRadiusOption.miles50,
      if (_isStateInput) SearchRadiusOption.statewide,
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: TextField(
                key: const ValueKey('location-search-field'),
                controller: _locationController,
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => _performLocationSearch(),
                decoration: _inputDecoration(
                  colorScheme,
                  hintText: 'City, State, or ZIP (e.g. Springfield, MO)',
                ),
              ),
            ),
            const SizedBox(width: 8),
            ElevatedButton(
              onPressed: _isSearchingLocation ? null : _performLocationSearch,
              style: ElevatedButton.styleFrom(
                backgroundColor: colorScheme.primary,
                foregroundColor: colorScheme.onPrimary,
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 18,
                ),
              ),
              child: const Text('Search'),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            OutlinedButton.icon(
              onPressed: _isSearchingLocation ? null : _performNearMeSearch,
              icon: const Icon(Icons.my_location, size: 18),
              label: const Text('Near Me'),
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
              ),
            ),
            ...radiusOptions.map(
              (option) => ChoiceChip(
                label: Text(option.label),
                selected: _selectedRadius == option,
                onSelected: _isSearchingLocation
                    ? null
                    : (_) => _selectRadius(option),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (_locationError != null) ...[
          _buildErrorCard(colorScheme, _locationError!),
          const SizedBox(height: 12),
        ],
        if (_resolvedLocationHeader != null &&
            !_isSearchingLocation &&
            !_isLoadingCourse &&
            _locationResults.isNotEmpty) ...[
          Text(
            '$_resolvedLocationHeader • ${_locationResults.length} ${_locationResults.length == 1 ? 'course' : 'courses'}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: colorScheme.secondary,
            ),
          ),
          const SizedBox(height: 8),
        ],
        Expanded(
          child: _isSearchingLocation || _isLoadingCourse
              ? const Center(child: CircularProgressIndicator())
              : !_hasSearchedLocation
              ? Center(
                  child: Text(
                    'Search any US city, state, or ZIP code, or tap Near Me to discover nearby golf courses.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: colorScheme.secondary,
                      fontSize: 14,
                    ),
                  ),
                )
              : _locationResults.isEmpty
              ? Center(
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
                          color: colorScheme.secondary,
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextButton(
                        onPressed: _switchToCustomMode,
                        child: const Text('Use Custom Course'),
                      ),
                    ],
                  ),
                )
              : ListView.separated(
                  itemCount: _locationResults.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final course = _locationResults[index];
                    final locationLabel = course.locationLabel;
                    final distanceLabel = course.formattedDistance;
                    return Material(
                      color: colorScheme.surface,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: BorderSide(color: colorScheme.outline),
                      ),
                      child: ListTile(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        title: Text(
                          course.name,
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            color: colorScheme.onSurface,
                          ),
                        ),
                        subtitle: locationLabel != null
                            ? Text(
                                locationLabel,
                                style: TextStyle(color: colorScheme.secondary),
                              )
                            : null,
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (distanceLabel != null)
                              Text(
                                distanceLabel,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: colorScheme.primary,
                                ),
                              ),
                            const SizedBox(width: 4),
                            Icon(
                              Icons.chevron_right,
                              color: colorScheme.secondary,
                            ),
                          ],
                        ),
                        onTap: () => _selectNearbyCourse(course),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildErrorCard(ColorScheme colorScheme, String message) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colorScheme.error),
      ),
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
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: colorScheme.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: colorScheme.primary),
            ),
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
                          fontWeight: FontWeight.bold,
                          color: colorScheme.onSurface,
                        ),
                      ),
                      if (course.location?.displayLabel != null) ...[
                        const SizedBox(height: 4),
                        Text(
                          course.location!.displayLabel!,
                          style: TextStyle(
                            fontSize: 13,
                            color: colorScheme.secondary,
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
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: colorScheme.onSurface,
            ),
          ),
          const SizedBox(height: 8),
          if (tees.isEmpty)
            Text(
              _selectedCourseNotice ??
                  'No tee box data available. Default pars will be used.',
              style: TextStyle(color: colorScheme.secondary, fontSize: 14),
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
                  label: Text(label),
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
            fontSize: 16,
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

  InputDecoration _inputDecoration(
    ColorScheme colorScheme, {
    required String hintText,
  }) {
    return InputDecoration(
      hintText: hintText,
      filled: true,
      fillColor: colorScheme.surface,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: colorScheme.outline),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: colorScheme.outline),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: colorScheme.primary, width: 2),
      ),
    );
  }
}
