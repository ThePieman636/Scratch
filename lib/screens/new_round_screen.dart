import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/course.dart';
import '../models/round.dart';
import '../providers/round_provider.dart';
import '../services/course_api_service.dart';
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

  bool _isSearching = false;
  bool _hasSearched = false;
  String? _searchError;
  List<CourseSummary> _searchResults = const [];

  bool _isLoadingCourse = false;
  Course? _selectedCourse;
  TeeBox? _selectedTee;

  @override
  void dispose() {
    _searchController.dispose();
    _customCourseController.dispose();
    super.dispose();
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

  Future<void> _selectCourse(CourseSummary summary) async {
    setState(() {
      _isLoadingCourse = true;
      _searchError = null;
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

  void _selectTee(TeeBox tee) {
    setState(() {
      _selectedTee = tee;
      if (tee.holes.length <= 9) {
        _selectedLength = RoundLength.nine;
      }
    });
  }

  void _switchToCustomMode() {
    if (_customCourseController.text.trim().isEmpty &&
        _searchController.text.trim().isNotEmpty) {
      _customCourseController.text = _searchController.text.trim();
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
              const SizedBox(height: 20),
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
          Container(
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
                  _searchError!,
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
          ),
          const SizedBox(height: 12),
        ],
        Expanded(
          child: _isSearching || _isLoadingCourse
              ? const Center(child: CircularProgressIndicator())
              : !_hasSearched
              ? Center(
                  child: Text(
                    'Search for a course to pre-fill hole pars and yardages, or switch to Custom Course.',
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
