import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';

import 'package:scratch/data/hole_pin_repository.dart';
import 'package:scratch/data/round_repository.dart';
import 'package:scratch/data/user_club_repository.dart';
import 'package:scratch/main.dart';
import 'package:scratch/models/course_hole_pin.dart';
import 'package:scratch/models/hole.dart';
import 'package:scratch/models/round.dart';
import 'package:scratch/models/user_club.dart';
import 'package:scratch/providers/caddie_preferences_provider.dart';
import 'package:scratch/screens/my_bag_screen.dart';
import 'package:scratch/services/course_api_service.dart';
import 'package:scratch/services/elevation_service.dart';
import 'package:scratch/services/location_course_search_service.dart';
import 'package:scratch/services/location_service.dart';
import 'package:scratch/services/osm_hole_import_service.dart';
import 'package:scratch/services/wakelock_service.dart';
import 'package:scratch/services/weather_service.dart';
import 'package:scratch/theme/app_theme.dart';
import 'package:scratch/widgets/hole_map_view.dart';
import 'package:scratch/widgets/ui/glass_surface.dart';
import 'package:scratch/widgets/ui/score_badge.dart';
import 'package:scratch/widgets/ui/scratch_logo.dart';

class _OfflineTileProvider extends TileProvider {
  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) {
    return MemoryImage(TileProvider.transparentImage);
  }
}

class _FakeWakelockService extends WakelockService {
  int enableCount = 0;
  int disableCount = 0;
  bool isEnabled = false;

  @override
  Future<void> enable() async {
    enableCount++;
    isEnabled = true;
  }

  @override
  Future<void> disable() async {
    disableCount++;
    isEnabled = false;
  }
}

class _FakeLocationService extends LocationService {
  final List<GpsCoordinate> positions;
  final LocationException? errorToThrow;
  int _index = 0;
  int openAppSettingsCalls = 0;

  _FakeLocationService({this.positions = const [], this.errorToThrow});

  @override
  Future<GpsCoordinate> getCurrentPosition() async {
    if (errorToThrow != null) throw errorToThrow!;
    final coord = positions[_index % positions.length];
    _index++;
    return coord;
  }

  @override
  Stream<GpsCoordinate> watchPosition() {
    if (errorToThrow != null) {
      return Stream<GpsCoordinate>.error(errorToThrow!);
    }
    if (positions.isEmpty) {
      return const Stream<GpsCoordinate>.empty();
    }
    return Stream<GpsCoordinate>.value(positions.first);
  }

  @override
  Future<bool> openAppSettings() async {
    openAppSettingsCalls++;
    return true;
  }
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  testWidgets(
    'Custom course flow: start round, score hole, save to history, view read-only summary, and delete',
    (WidgetTester tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            roundRepositoryProvider.overrideWithValue(
              InMemoryRoundRepository(),
            ),
            userClubRepositoryProvider.overrideWithValue(
              InMemoryUserClubRepository(),
            ),
            holePinRepositoryProvider.overrideWithValue(
              InMemoryHolePinRepository(),
            ),
            holeMapTileProviderProvider.overrideWithValue(
              _OfflineTileProvider(),
            ),
            locationServiceProvider.overrideWithValue(_FakeLocationService()),
          ],
          child: const MyApp(),
        ),
      );
      await tester.pumpAndSettle();

      // Starts on HomeScreen with ScratchLogo in AppBar and empty state watermark.
      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.byType(ScratchLogo),
        ),
        findsOneWidget,
      );
      expect(find.text('No rounds yet'), findsOneWidget);
      expect(find.text('Start New Round'), findsOneWidget);

      // Navigate to NewRoundScreen and switch to Custom Course mode.
      await tester.tap(find.text('Start New Round'));
      await tester.pumpAndSettle();
      expect(find.text('New Round'), findsOneWidget);
      await tester.tap(find.text('Custom Course'));
      await tester.pumpAndSettle();

      // Empty course name triggers validation error.
      await tester.tap(find.text('Start Round'));
      await tester.pump();
      expect(find.text('Please enter a course name'), findsOneWidget);

      // Enter course name, choose 9 Holes, and start round.
      await tester.enterText(find.byType(TextFormField), 'Pebble Beach');
      await tester.tap(find.text('9 Holes'));
      await tester.pump();
      await tester.tap(find.text('Start Round'));
      await tester.pumpAndSettle();

      // Now on edge-to-edge Pro Golf HUD ScorecardScreen for Hole 1 (Par 4).
      expect(find.byType(AppBar), findsNothing);
      expect(find.byType(FlutterMap), findsOneWidget);
      expect(find.text('Hole 1'), findsOneWidget);
      expect(find.text('Par 4'), findsOneWidget);
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('hud-hole-strokes')))
            .data,
        '–',
      );
      expect(find.byKey(const ValueKey('hud-hole-to-par-badge')), findsNothing);

      // Open Hole Details modal sheet via the compact Stats button.
      await tester.tap(find.text('Stats'));
      await tester.pumpAndSettle();

      // Decrementing at 0 stays clamped at 0.
      await tester.tap(find.byIcon(Icons.remove_circle_outline));
      await tester.pump();
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('scorecard-strokes-value')))
            .data,
        '0',
      );

      // Enter a score of 5 (+1 on Par 4) and tap Finish Round.
      for (var i = 0; i < 5; i++) {
        await tester.tap(find.byIcon(Icons.add_circle_outline));
        await tester.pump();
      }
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('scorecard-strokes-value')))
            .data,
        '5',
      );

      await tester.ensureVisible(find.text('Finish Round'));
      await tester.tap(find.text('Finish Round'));
      await tester.pumpAndSettle();
      expect(find.text('Round Summary'), findsOneWidget);
      expect(find.text('Total: 5 (+1)'), findsOneWidget);
      expect(find.text('Save & Done'), findsOneWidget);

      // Save & Done returns to HomeScreen and displays the saved round.
      await tester.tap(find.text('Save & Done'));
      await tester.pumpAndSettle();
      expect(find.text('No rounds yet'), findsNothing);
      expect(find.text('Pebble Beach'), findsOneWidget);
      expect(find.text('5'), findsOneWidget);
      expect(find.text('+1'), findsOneWidget);

      // Tapping the saved round opens SummaryScreen in read-only mode.
      await tester.tap(find.text('Pebble Beach'));
      await tester.pumpAndSettle();
      expect(find.text('Round Summary'), findsOneWidget);
      expect(find.text('Total: 5 (+1)'), findsOneWidget);
      expect(find.text('Save & Done'), findsNothing);

      // Return to HomeScreen and delete the saved round.
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.delete_outline));
      await tester.pumpAndSettle();
      expect(find.text('Pebble Beach'), findsNothing);
      expect(find.text('No rounds yet'), findsOneWidget);
    },
  );

  testWidgets(
    'Course search flow (OpenGolfAPI): explicit Search button, tee selection, and pre-filled par/yardage',
    (WidgetTester tester) async {
      var searchCalls = 0;
      var detailCalls = 0;

      final mockClient = MockClient((request) async {
        if (request.url.path == '/api/v1/courses/search') {
          searchCalls++;
          return http.Response(
            jsonEncode({
              'courses': [
                {
                  'id': '40977ee8-33ee-4195-b6a2-99a4ca83c2bc',
                  'club_name': 'Pinehurst Resort',
                  'course_name': 'Course No. 2',
                  'city': 'Pinehurst',
                  'state': 'NC',
                },
              ],
            }),
            200,
          );
        }
        if (request.url.path ==
            '/api/v1/courses/40977ee8-33ee-4195-b6a2-99a4ca83c2bc') {
          detailCalls++;
          return http.Response(
            jsonEncode({
              'id': '40977ee8-33ee-4195-b6a2-99a4ca83c2bc',
              'club_name': 'Pinehurst Resort',
              'course_name': 'Course No. 2',
              'city': 'Pinehurst',
              'state': 'NC',
              'tees': [
                {
                  'tee_key': 'blue-male',
                  'tee_name': 'Blue',
                  'tee_color': 'blue',
                  'gender': 'Male',
                  'yardage': 6950,
                  'par': 70,
                },
                {
                  'tee_key': 'white-male',
                  'tee_name': 'White',
                  'tee_color': 'white',
                  'gender': 'Male',
                  'yardage': 6320,
                  'par': 70,
                },
              ],
              'holes_data': List.generate(
                18,
                (i) => {
                  'number': i + 1,
                  'par': i == 0 ? 4 : 4,
                  'yardages': {'blue': 445 - i, 'white': 395 - i},
                },
              ),
            }),
            200,
          );
        }
        return http.Response('Not found', 404);
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            roundRepositoryProvider.overrideWithValue(
              InMemoryRoundRepository(),
            ),
            userClubRepositoryProvider.overrideWithValue(
              InMemoryUserClubRepository(),
            ),
            holePinRepositoryProvider.overrideWithValue(
              InMemoryHolePinRepository(),
            ),
            holeMapTileProviderProvider.overrideWithValue(
              _OfflineTileProvider(),
            ),
            locationServiceProvider.overrideWithValue(_FakeLocationService()),
            courseApiServiceProvider.overrideWithValue(
              CourseApiService(client: mockClient),
            ),
            locationCourseSearchServiceProvider.overrideWithValue(
              LocationCourseSearchService(
                client: MockClient(
                  (_) async => throw StateError('Unexpected OSM call'),
                ),
              ),
            ),
          ],
          child: const MyApp(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Start New Round'));
      await tester.pumpAndSettle();

      // Typing does NOT fire API calls automatically.
      await tester.enterText(find.byType(TextField), 'Pinehurst');
      await tester.pump();
      expect(searchCalls, 0);

      // Tapping explicit Search button triggers one API call.
      await tester.tap(find.text('Search'));
      await tester.pumpAndSettle();
      expect(searchCalls, 1);
      expect(find.text('Pinehurst Resort - Course No. 2'), findsOneWidget);
      expect(find.text('Pinehurst, NC'), findsOneWidget);
      // Distance radius chips stay hidden for API course-name matches.
      expect(find.text('15 mi'), findsNothing);
      expect(find.text('30 mi'), findsNothing);
      expect(find.text('50 mi'), findsNothing);

      // Selecting the course fetches tee boxes.
      await tester.tap(find.text('Pinehurst Resort - Course No. 2'));
      await tester.pumpAndSettle();
      expect(detailCalls, 1);
      expect(find.textContaining('Blue'), findsOneWidget);
      expect(find.textContaining('White'), findsOneWidget);

      // Pick White tees and 9 Holes, then start round.
      await tester.tap(find.textContaining('White'));
      await tester.pump();
      await tester.tap(find.text('9 Holes'));
      await tester.pump();
      await tester.tap(find.text('Start Round'));
      await tester.pumpAndSettle();

      // Edge-to-edge Pro HUD displays hole pill with White tee yardage and full scorecard shows course name.
      expect(find.byType(FlutterMap), findsOneWidget);
      expect(find.text('Hole 1'), findsOneWidget);
      expect(find.text('Par 4 • 395 yds'), findsOneWidget);

      await tester.tap(find.byTooltip('Full Scorecard'));
      await tester.pumpAndSettle();
      expect(find.text('Pinehurst Resort - Course No. 2'), findsOneWidget);
      expect(find.text('H9'), findsOneWidget);
      expect(find.text('H10'), findsNothing);
    },
  );

  testWidgets(
    'GPS shot tracking logs distance, shows on summary, deletes shot, and handles denied permissions',
    (WidgetTester tester) async {
      final fakeLocation = _FakeLocationService(
        positions: const [
          GpsCoordinate(latitude: 36.5685, longitude: -121.9490),
          GpsCoordinate(latitude: 36.5705, longitude: -121.9490),
        ],
      );
      final expectedYards = fakeLocation.distanceInYards(
        startLat: 36.5685,
        startLng: -121.9490,
        endLat: 36.5705,
        endLng: -121.9490,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            roundRepositoryProvider.overrideWithValue(
              InMemoryRoundRepository(),
            ),
            userClubRepositoryProvider.overrideWithValue(
              InMemoryUserClubRepository(),
            ),
            holePinRepositoryProvider.overrideWithValue(
              InMemoryHolePinRepository(),
            ),
            holeMapTileProviderProvider.overrideWithValue(
              _OfflineTileProvider(),
            ),
            locationServiceProvider.overrideWithValue(fakeLocation),
          ],
          child: const MyApp(),
        ),
      );
      await tester.pumpAndSettle();

      // Start a custom 9-hole round.
      await tester.tap(find.text('Start New Round'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Custom Course'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), 'GPS Course');
      await tester.tap(find.text('Start Round'));
      await tester.pumpAndSettle();

      // Tap Track Shot on slim bottom bar -> pick Driver -> tap End Shot.
      await tester.tap(find.text('Track Shot'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Driver'));
      await tester.pumpAndSettle();

      expect(find.text('End Shot'), findsOneWidget);
      await tester.tap(find.text('End Shot'));
      await tester.pumpAndSettle();

      // Open Hole Details modal to inspect shot list and finish round.
      await tester.tap(find.text('Stats'));
      await tester.pumpAndSettle();
      expect(find.text('#1 Driver — $expectedYards yds'), findsOneWidget);

      await tester.ensureVisible(find.text('Finish Round'));
      await tester.tap(find.text('Finish Round'));
      await tester.pumpAndSettle();
      expect(find.text('Shots Tracked (1)'), findsOneWidget);
      expect(
        find.text('Hole 1 • #1 Driver — $expectedYards yds'),
        findsOneWidget,
      );

      // Go back to ScorecardScreen, reopen Hole Details sheet, and delete the shot.
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Stats'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byIcon(Icons.delete_outline));
      await tester.tap(find.byIcon(Icons.delete_outline));
      await tester.pumpAndSettle();
      expect(find.text('#1 Driver — $expectedYards yds'), findsNothing);
    },
  );

  testWidgets('GPS shot tracking displays graceful error when permission denied', (
    WidgetTester tester,
  ) async {
    final deniedLocation = _FakeLocationService(
      errorToThrow: const LocationException(
        'Location permission denied. Allow location access to measure GPS shot distances.',
        type: LocationErrorType.permissionDenied,
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          roundRepositoryProvider.overrideWithValue(InMemoryRoundRepository()),
          userClubRepositoryProvider.overrideWithValue(
            InMemoryUserClubRepository(),
          ),
          holePinRepositoryProvider.overrideWithValue(
            InMemoryHolePinRepository(),
          ),
          holeMapTileProviderProvider.overrideWithValue(_OfflineTileProvider()),
          locationServiceProvider.overrideWithValue(deniedLocation),
        ],
        child: const MyApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Start New Round'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Custom Course'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), 'Denied Course');
    await tester.tap(find.text('Start Round'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Track Shot'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Driver'));
    await tester.pumpAndSettle();

    expect(
      find.descendant(
        of: find.byKey(const ValueKey('scorecard-bottom-bar')),
        matching: find.text(
          'Location permission denied. Allow location access to measure GPS shot distances.',
        ),
      ),
      findsOneWidget,
    );
    expect(find.text('Track Shot'), findsOneWidget);
  });

  testWidgets(
    'MainShell opens on center Home tab, switches between Rounds/Home/My Bag, and hides NavigationBar during active round',
    (WidgetTester tester) async {
      final seededRepo = InMemoryRoundRepository(
        initialRounds: [
          Round(
            id: 'r-old',
            courseName: 'Old Course',
            datePlayed: DateTime.utc(2026, 8, 1),
            length: RoundLength.nine,
            holes: const [Hole(number: 1, par: 4, score: 4)],
          ),
          Round(
            id: 'r-latest',
            courseName: 'Latest Links',
            datePlayed: DateTime.utc(2026, 9, 10),
            length: RoundLength.eighteen,
            holes: const [Hole(number: 1, par: 4, score: 3)],
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            roundRepositoryProvider.overrideWithValue(seededRepo),
            userClubRepositoryProvider.overrideWithValue(
              InMemoryUserClubRepository(),
            ),
            holePinRepositoryProvider.overrideWithValue(
              InMemoryHolePinRepository(),
            ),
            holeMapTileProviderProvider.overrideWithValue(
              _OfflineTileProvider(),
            ),
            locationServiceProvider.overrideWithValue(_FakeLocationService()),
          ],
          child: const MyApp(),
        ),
      );
      await tester.pumpAndSettle();

      // Opens on center Home tab (index 1).
      final navBar = tester.widget<NavigationBar>(find.byType(NavigationBar));
      expect(navBar.selectedIndex, 1);
      expect(find.text('Ready to tee off?'), findsOneWidget);
      expect(find.text('Start New Round'), findsOneWidget);
      expect(find.text('Most Recent Round'), findsOneWidget);
      // Shows only the most recent round preview on Home.
      expect(find.text('Latest Links'), findsOneWidget);
      expect(find.text('Old Course'), findsNothing);

      // Switch to Tab 0 (Rounds): shows full Past Rounds history list.
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('Rounds'),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
        0,
      );
      expect(find.text('Past Rounds'), findsOneWidget);
      expect(find.text('Latest Links'), findsOneWidget);
      expect(find.text('Old Course'), findsOneWidget);

      // Switch to Tab 2 (My Bag): shows My Bag manager empty state.
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('My Bag'),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
        2,
      );
      expect(find.text('Your bag is empty'), findsOneWidget);
      expect(find.text('Add Clubs'), findsOneWidget);

      // Switch back to Tab 1 (Home).
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('Home'),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
        1,
      );
      expect(find.text('Ready to tee off?'), findsOneWidget);

      // Starting a new round pushes on top of MainShell, hiding NavigationBar.
      await tester.tap(find.text('Start New Round'));
      await tester.pumpAndSettle();
      expect(find.byType(NavigationBar), findsNothing);

      await tester.tap(find.text('Custom Course'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), 'Active Links');
      await tester.tap(find.text('Start Round'));
      await tester.pumpAndSettle();
      expect(find.byType(FlutterMap), findsOneWidget);
      expect(find.text('Hole 1'), findsOneWidget);
      expect(find.byType(NavigationBar), findsNothing);
    },
  );

  testWidgets(
    'MyBagScreen toggles presets, edits target yardage, adds custom club, and feeds ScorecardScreen shot picker',
    (WidgetTester tester) async {
      final clubRepo = InMemoryUserClubRepository();
      final fakeLocation = _FakeLocationService(
        positions: const [
          GpsCoordinate(latitude: 36.5685, longitude: -121.9490),
          GpsCoordinate(latitude: 36.5705, longitude: -121.9490),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            roundRepositoryProvider.overrideWithValue(
              InMemoryRoundRepository(),
            ),
            userClubRepositoryProvider.overrideWithValue(clubRepo),
            holePinRepositoryProvider.overrideWithValue(
              InMemoryHolePinRepository(),
            ),
            holeMapTileProviderProvider.overrideWithValue(
              _OfflineTileProvider(),
            ),
            locationServiceProvider.overrideWithValue(fakeLocation),
          ],
          child: const MyApp(),
        ),
      );
      await tester.pumpAndSettle();

      // Switch to My Bag tab.
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('My Bag'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Your bag is empty'), findsOneWidget);

      // Open Add Clubs sheet and toggle Driver + Putter presets.
      await tester.tap(find.text('Add Clubs'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilterChip, 'Driver'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilterChip, 'Putter'));
      await tester.pumpAndSettle();

      // Add a custom club with target yardage.
      await tester.ensureVisible(find.text('Add Custom Club').last);
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Club Name'),
        '56° Wedge',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Target yds (opt.)'),
        '105',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Add Custom Club'));
      await tester.pumpAndSettle();

      // Close sheet and verify grouped clubs render on MyBagScreen.
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();

      expect(find.text('Woods'), findsOneWidget);
      expect(find.text('Driver'), findsOneWidget);
      expect(find.text('56° Wedge'), findsOneWidget);
      expect(find.text('105 yds'), findsOneWidget);
      // Both the 'Putter' section header and the 'Putter' club card render.
      expect(find.text('Putter'), findsNWidgets(2));

      // Edit Driver's target yardage to 265 yds.
      await tester.tap(find.text('Driver'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '265');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('265 yds'), findsOneWidget);

      // Delete Putter and verify both the card and its empty section disappear.
      await tester.drag(find.byType(ListView), const Offset(0, -160));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Delete club').last);
      await tester.pumpAndSettle();
      expect(find.text('Putter'), findsNothing);

      // Start a round and verify ScorecardScreen shot picker uses the custom bag!
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('Home'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Start New Round'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Custom Course'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), 'Bag Test Links');
      await tester.tap(find.text('Start Round'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Track Shot'));
      await tester.pumpAndSettle();

      expect(find.text('Select Club from Bag'), findsOneWidget);
      expect(find.text('Driver (265 yds)'), findsOneWidget);
      expect(find.text('56° Wedge (105 yds)'), findsOneWidget);

      // Select Driver from the custom bag and log the shot.
      await tester.tap(find.text('Driver (265 yds)'));
      await tester.pumpAndSettle();
      expect(find.text('End Shot'), findsOneWidget);
    },
  );

  testWidgets(
    'ScorecardScreen renders edge-to-edge Pro Golf HUD with yardage card, right icon rail, pin placement, Add Score modal, and Full Scorecard modal without live tile requests',
    (WidgetTester tester) async {
      final pinRepo = InMemoryHolePinRepository(
        initialPins: [
          CourseHolePin(
            id: 'pin-h1',
            courseKey: 'map test links',
            holeNumber: 1,
            teeLat: 36.5680,
            teeLng: -121.9490,
            greenLat: 36.5700,
            greenLng: -121.9490,
          ),
        ],
      );
      final fakeLocation = _FakeLocationService(
        positions: const [
          GpsCoordinate(latitude: 36.5690, longitude: -121.9490),
        ],
      );
      final expectedYards = calculateYardageBetween(
        startLat: 36.5690,
        startLng: -121.9490,
        endLat: 36.5700,
        endLng: -121.9490,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            roundRepositoryProvider.overrideWithValue(
              InMemoryRoundRepository(),
            ),
            userClubRepositoryProvider.overrideWithValue(
              InMemoryUserClubRepository(),
            ),
            holePinRepositoryProvider.overrideWithValue(pinRepo),
            holeMapTileProviderProvider.overrideWithValue(
              _OfflineTileProvider(),
            ),
            locationServiceProvider.overrideWithValue(fakeLocation),
          ],
          child: const MyApp(),
        ),
      );
      await tester.pumpAndSettle();

      // Start a custom round.
      await tester.tap(find.text('Start New Round'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Custom Course'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), 'Map Test Links');
      await tester.tap(find.text('Start Round'));
      await tester.pumpAndSettle();

      // No solid AppBar and no SegmentedButton toggle; map fills 100% edge-to-edge.
      expect(find.byType(AppBar), findsNothing);
      expect(find.byType(SegmentedButton), findsNothing);
      expect(find.byType(FlutterMap), findsOneWidget);
      expect(find.byType(HoleMapView), findsOneWidget);
      expect(
        tester.getSize(find.byType(FlutterMap)),
        tester.getSize(find.byType(Scaffold)),
      );

      // Verify Esri World Imagery URL template is configured.
      final tileLayer = tester.widget<TileLayer>(find.byType(TileLayer));
      expect(tileLayer.urlTemplate, esriWorldImageryUrlTemplate);

      // Verify floating top bar, markers, bottom-left yardage card, right icon rail, and slim bottom bar.
      expect(find.byTooltip('Back'), findsOneWidget);
      expect(find.text('Hole 1'), findsOneWidget);
      expect(find.text('Par 4'), findsOneWidget);
      expect(find.byKey(const ValueKey('hole-map-tee-marker')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('hole-map-green-marker')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('hole-map-player-marker')),
        findsOneWidget,
      );
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('hole-map-distance-hud')))
            .data,
        '${expectedYards}y',
      );
      expect(find.text('TO GREEN'), findsOneWidget);
      expect(find.byKey(const ValueKey('hole-map-icon-rail')), findsOneWidget);
      expect(find.byTooltip('Set Green'), findsOneWidget);
      expect(find.byTooltip('Set Tee'), findsOneWidget);
      expect(find.byTooltip('Center map'), findsOneWidget);
      expect(find.byTooltip('Full Scorecard'), findsOneWidget);
      expect(find.text('Track Shot'), findsOneWidget);
      expect(find.text('Stats'), findsOneWidget);
      expect(find.text('Add Score'), findsNothing);
      expect(
        find.byKey(const ValueKey('hud-stroke-stepper-pill')),
        findsOneWidget,
      );

      // Yardage card & right icon rail float cleanly above the slim bottom bar without overlap.
      final bottomBarTop = tester
          .getTopLeft(find.byKey(const ValueKey('scorecard-bottom-bar')))
          .dy;
      final railBottom = tester
          .getBottomRight(find.byKey(const ValueKey('hole-map-icon-rail')))
          .dy;
      final yardageBottom = tester
          .getBottomRight(find.byKey(const ValueKey('hole-map-distance-hud')))
          .dy;
      expect(railBottom, lessThanOrEqualTo(bottomBarTop));
      expect(yardageBottom, lessThanOrEqualTo(bottomBarTop));

      // Tap Set Green icon on vertical rail, verify chip, tap map to move Green pin.
      await tester.tap(find.byTooltip('Set Green'));
      await tester.pumpAndSettle();
      expect(find.text('Tap map to place Green pin'), findsOneWidget);

      final mapRect = tester.getRect(find.byType(FlutterMap));
      await tester.tapAt(Offset(mapRect.center.dx, mapRect.top + 220));
      // Advance past flutter_map's double-tap disambiguation timeout so onTap fires.
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();

      expect(find.text('Tap map to place Green pin'), findsNothing);
      final savedPins = await pinRepo.fetchPinsForCourse('map test links');
      expect(savedPins[1]?.hasGreen, isTrue);
      expect(savedPins[1]?.hasTee, isTrue);

      // Tap Stats to open Hole Details modal sheet, record a birdie (3 on Par 4), 1 putt, Fairway & GIR.
      await tester.tap(find.text('Stats'));
      await tester.pumpAndSettle();

      for (var i = 0; i < 3; i++) {
        await tester.tap(find.byIcon(Icons.add_circle_outline));
        await tester.pump();
      }
      await tester.tap(find.byTooltip('Increase putts'));
      await tester.tap(find.text('Fairway'));
      await tester.tap(find.text('GIR'));
      await tester.pump();
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('scorecard-putts-value')))
            .data,
        '1',
      );
      expect(find.byIcon(Icons.check_circle), findsNWidgets(2));

      // Close Hole Details sheet and verify inline stepper pill reflects strokes (3) and hole-to-par (-1).
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('hud-hole-strokes')))
            .data,
        '3',
      );
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('hud-hole-to-par-badge')))
            .data,
        '-1',
      );

      // Open Full Scorecard sheet from right rail and jump to Hole 2 (no green pin -> shows '--' + 'Set Flag').
      await tester.tap(find.byTooltip('Full Scorecard'));
      await tester.pumpAndSettle();
      expect(find.text('Map Test Links'), findsOneWidget);
      await tester.tap(find.text('H2'));
      await tester.pumpAndSettle();

      expect(find.text('Hole 2'), findsOneWidget);
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('hole-map-distance-hud')))
            .data,
        '--',
      );
      expect(find.text('Set Flag'), findsOneWidget);
    },
  );

  testWidgets(
    'HoleMapView handles denied GPS permissions gracefully with a dismissible chip',
    (WidgetTester tester) async {
      final pinRepo = InMemoryHolePinRepository(
        initialPins: [
          CourseHolePin(
            id: 'pin-h1',
            courseKey: 'offline links',
            holeNumber: 1,
            teeLat: 36.5680,
            teeLng: -121.9490,
            greenLat: 36.5700,
            greenLng: -121.9490,
          ),
        ],
      );
      final deniedLocation = _FakeLocationService(
        errorToThrow: const LocationException(
          'Location permission denied.',
          type: LocationErrorType.permissionDenied,
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            holePinRepositoryProvider.overrideWithValue(pinRepo),
            holeMapTileProviderProvider.overrideWithValue(
              _OfflineTileProvider(),
            ),
            locationServiceProvider.overrideWithValue(deniedLocation),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: HoleMapView(
                courseKey: 'offline links',
                holeNumber: 1,
                holePar: 4,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(FlutterMap), findsOneWidget);
      expect(find.byKey(const ValueKey('hole-map-gps-chip')), findsOneWidget);
      expect(find.text('Location off'), findsOneWidget);
      expect(find.text('Settings'), findsOneWidget);
      expect(find.text('TEE → GREEN'), findsOneWidget);

      // Compact Location off pill sits tucked at bottom, well clear of the green flagstick.
      final gpsPillRect = tester.getRect(
        find.byKey(const ValueKey('hole-map-gps-chip')),
      );
      final greenRect = tester.getRect(
        find.byKey(const ValueKey('hole-map-green-marker')),
      );
      expect(gpsPillRect.top, greaterThan(greenRect.bottom));

      // Tapping Settings invokes LocationService.openAppSettings() on non-web.
      await tester.tap(
        find.byKey(const ValueKey('hole-map-location-settings-btn')),
      );
      await tester.pump();
      expect(deniedLocation.openAppSettingsCalls, 1);

      // Dismiss compact GPS warning chip cleanly.
      await tester.tap(find.byTooltip('Dismiss GPS notice'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('hole-map-gps-chip')), findsNothing);
    },
  );

  testWidgets(
    'HoleMapView auto-frames and rotates fairway vertically on load, hole switch, and recenter',
    (WidgetTester tester) async {
      final pinRepo = InMemoryHolePinRepository(
        initialPins: [
          // Hole 1: Eastbound fairway (bearing ~90° -> map rotates ~ -90°)
          CourseHolePin(
            id: 'pin-east',
            courseKey: 'rotation links',
            holeNumber: 1,
            teeLat: 36.5680,
            teeLng: -121.9505,
            greenLat: 36.5680,
            greenLng: -121.9475,
          ),
          // Hole 2: Southbound fairway (bearing 180° -> map rotates 180°)
          CourseHolePin(
            id: 'pin-south',
            courseKey: 'rotation links',
            holeNumber: 2,
            teeLat: 36.5710,
            teeLng: -121.9490,
            greenLat: 36.5685,
            greenLng: -121.9490,
          ),
        ],
      );
      final fakeLocation = _FakeLocationService(
        positions: const [
          GpsCoordinate(latitude: 36.5675, longitude: -121.9475),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            roundRepositoryProvider.overrideWithValue(
              InMemoryRoundRepository(),
            ),
            userClubRepositoryProvider.overrideWithValue(
              InMemoryUserClubRepository(),
            ),
            holePinRepositoryProvider.overrideWithValue(pinRepo),
            holeMapTileProviderProvider.overrideWithValue(
              _OfflineTileProvider(),
            ),
            locationServiceProvider.overrideWithValue(fakeLocation),
          ],
          child: const MyApp(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Start New Round'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Custom Course'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), 'Rotation Links');
      await tester.tap(find.text('Start Round'));
      await tester.pumpAndSettle();

      // Hole 1 (Eastbound): rotated so Green marker is vertically above Tee marker.
      final h1GreenCenter = tester.getCenter(
        find.byKey(const ValueKey('hole-map-green-marker')),
      );
      final h1TeeCenter = tester.getCenter(
        find.byKey(const ValueKey('hole-map-tee-marker')),
      );
      expect(h1GreenCenter.dy, lessThan(h1TeeCenter.dy));

      // Switch to Hole 2 (Southbound) -> animates smoothly so Green is still vertically above Tee.
      await tester.tap(find.byTooltip('Next hole'));
      await tester.pumpAndSettle();
      expect(find.text('Hole 2'), findsOneWidget);

      final h2GreenCenter = tester.getCenter(
        find.byKey(const ValueKey('hole-map-green-marker')),
      );
      final h2TeeCenter = tester.getCenter(
        find.byKey(const ValueKey('hole-map-tee-marker')),
      );
      expect(h2GreenCenter.dy, lessThan(h2TeeCenter.dy));

      // Tapping right-rail crosshair recenter frames player -> green cleanly.
      await tester.tap(find.byTooltip('Center map'));
      await tester.pumpAndSettle();
      final recenteredGreen = tester.getCenter(
        find.byKey(const ValueKey('hole-map-green-marker')),
      );
      final recenteredPlayer = tester.getCenter(
        find.byKey(const ValueKey('hole-map-player-marker')),
      );
      expect(recenteredGreen.dy, lessThan(recenteredPlayer.dy));
    },
  );

  testWidgets(
    'NewRoundScreen unified search bar routes location queries, falls back on 0 API results, shows Near Me & radius chips, and launches OSM fallback round',
    (WidgetTester tester) async {
      var courseApiCalls = 0;
      var overpassCalls = 0;

      final osmClient = MockClient((request) async {
        if (request.url.host == 'nominatim.openstreetmap.org') {
          final query = (request.url.queryParameters['q'] ?? '').toLowerCase();
          if (query == 'missouri') {
            return http.Response(
              jsonEncode([
                {
                  'display_name': 'Missouri, United States',
                  'lat': '38.7604815',
                  'lon': '-92.5617875',
                  'osm_type': 'relation',
                  'osm_id': 161638,
                  'addresstype': 'state',
                  'address': {'state': 'Missouri', 'ISO3166-2-lvl4': 'US-MO'},
                },
              ]),
              200,
            );
          }
          return http.Response(
            jsonEncode([
              {
                'display_name': 'Springfield, Missouri, USA',
                'lat': '37.2090',
                'lon': '-93.2923',
                'address': {'state': 'Missouri', 'ISO3166-2-lvl4': 'US-MO'},
              },
            ]),
            200,
          );
        }
        overpassCalls++;
        return http.Response(
          jsonEncode({
            'elements': [
              {
                'type': 'way',
                'id': 501,
                'center': {'lat': 37.1300, 'lon': -93.3300},
                'tags': {
                  'leisure': 'golf_course',
                  'name': 'Rivercut Golf Course',
                  'addr:city': 'Springfield',
                  'addr:state': 'MO',
                },
              },
              {
                'type': 'node',
                'id': 502,
                'lat': 37.2200,
                'lon': -93.2900,
                'tags': {
                  'leisure': 'golf_course',
                  'name': 'Horton Smith Golf Course',
                  'addr:city': 'Springfield',
                  'addr:state': 'MO',
                },
              },
            ],
          }),
          200,
        );
      });

      // Return 0 results for bare city "Springfield" (testing fallback) and
      // HTTP 429 during hydration for "Rivercut Golf Course" (testing fallback launch).
      final courseApi = CourseApiService(
        client: MockClient((request) async {
          courseApiCalls++;
          final q = (request.url.queryParameters['q'] ?? '').toLowerCase();
          if (q == 'springfield') {
            return http.Response(jsonEncode({'courses': []}), 200);
          }
          return http.Response('Rate limited', 429);
        }),
      );
      final fakeLocation = _FakeLocationService(
        positions: const [
          GpsCoordinate(latitude: 37.2090, longitude: -93.2923),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            roundRepositoryProvider.overrideWithValue(
              InMemoryRoundRepository(),
            ),
            userClubRepositoryProvider.overrideWithValue(
              InMemoryUserClubRepository(),
            ),
            holePinRepositoryProvider.overrideWithValue(
              InMemoryHolePinRepository(),
            ),
            holeMapTileProviderProvider.overrideWithValue(
              _OfflineTileProvider(),
            ),
            locationServiceProvider.overrideWithValue(fakeLocation),
            courseApiServiceProvider.overrideWithValue(courseApi),
            locationCourseSearchServiceProvider.overrideWithValue(
              LocationCourseSearchService(client: osmClient),
            ),
          ],
          child: const MyApp(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Start New Round'));
      await tester.pumpAndSettle();

      // Separate Course Name / Location toggle is removed; single unified bar + Near Me icon shown.
      expect(find.text('Course Name'), findsNothing);
      expect(find.text('Location'), findsNothing);
      expect(
        find.text('Search course, city, state, or ZIP...'),
        findsOneWidget,
      );
      expect(find.byTooltip('Near Me'), findsOneWidget);
      expect(find.text('15 mi'), findsNothing);
      expect(find.text('Statewide'), findsNothing);

      // Typing does NOT fire network requests.
      await tester.enterText(
        find.byKey(const ValueKey('unified-course-search-field')),
        'Springfield, MO',
      );
      await tester.pump();
      expect(courseApiCalls, 0);
      expect(overpassCalls, 0);

      // Submitting a City, ST query routes directly to OSM (skipping CourseApiService) and reveals radius chips.
      await tester.tap(find.text('Search'));
      await tester.pumpAndSettle();
      expect(courseApiCalls, 0);
      expect(overpassCalls, 1);
      expect(find.text('15 mi'), findsOneWidget);
      expect(find.text('30 mi'), findsOneWidget);
      expect(find.text('50 mi'), findsOneWidget);
      expect(find.text('Statewide'), findsNothing);
      expect(find.text('Horton Smith Golf Course'), findsOneWidget);
      expect(find.text('Rivercut Golf Course'), findsOneWidget);

      // Submitting a US state query routes directly to OSM and reveals the Statewide chip.
      await tester.enterText(
        find.byKey(const ValueKey('unified-course-search-field')),
        'Missouri',
      );
      await tester.tap(find.text('Search'));
      await tester.pumpAndSettle();
      expect(courseApiCalls, 0);
      expect(overpassCalls, 2);
      expect(find.text('Statewide'), findsOneWidget);

      // Submitting a bare city name ("Springfield") queries CourseApiService first (0 results)
      // and automatically falls back to OSM location search with radius chips shown.
      await tester.enterText(
        find.byKey(const ValueKey('unified-course-search-field')),
        'Springfield',
      );
      await tester.tap(find.text('Search'));
      await tester.pumpAndSettle();
      expect(courseApiCalls, 1);
      expect(find.text('15 mi'), findsOneWidget);
      expect(find.text('30 mi'), findsOneWidget);
      expect(find.text('50 mi'), findsOneWidget);
      expect(find.text('Statewide'), findsNothing);
      expect(find.text('Horton Smith Golf Course'), findsOneWidget);

      // Tapping Near Me GPS icon reuses cached OSM results for the same coords/radius (15 mi).
      await tester.tap(find.text('15 mi'));
      await tester.pumpAndSettle();
      final overpassCountBeforeNearMe = overpassCalls;
      await tester.tap(find.byTooltip('Near Me'));
      await tester.pumpAndSettle();
      expect(overpassCalls, overpassCountBeforeNearMe);
      expect(find.text('Horton Smith Golf Course'), findsOneWidget);

      // Select Rivercut -> rate-limited hydration smoothly falls back to OSM course + lat/lng.
      await tester.tap(find.text('Rivercut Golf Course'));
      await tester.pumpAndSettle();
      expect(find.text('Rivercut Golf Course'), findsOneWidget);
      expect(find.textContaining('rate-limited'), findsOneWidget);

      // Start standard 9-hole round and confirm satellite map centers on OSM lat/lng.
      await tester.tap(find.text('9 Holes'));
      await tester.pump();
      await tester.tap(find.text('Start Round'));
      await tester.pumpAndSettle();

      final mapWidget = tester.widget<HoleMapView>(find.byType(HoleMapView));
      expect(mapWidget.fallbackLatitude, closeTo(37.1300, 1e-4));
      expect(mapWidget.fallbackLongitude, closeTo(-93.3300, 1e-4));
      expect(mapWidget.totalHoles, 9);
    },
  );

  testWidgets(
    'Carbon & White design system: ThemeMode.dark tokens, ScratchColors, ScoreBadge, ScratchLogo, and GlassSurface HUD',
    (WidgetTester tester) async {
      final seededRepo = InMemoryRoundRepository(
        initialRounds: [
          Round(
            id: 'r-brand',
            courseName: 'Carbon Links',
            datePlayed: DateTime.utc(2026, 12, 22),
            length: RoundLength.nine,
            holes: const [
              Hole(number: 1, par: 5, score: 3), // Eagle
              Hole(number: 2, par: 4, score: 3), // Birdie
              Hole(number: 3, par: 4, score: 4), // Par
              Hole(number: 4, par: 4, score: 5), // Bogey
              Hole(number: 5, par: 4, score: 6), // Double+
            ],
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            roundRepositoryProvider.overrideWithValue(seededRepo),
            userClubRepositoryProvider.overrideWithValue(
              InMemoryUserClubRepository(),
            ),
            holePinRepositoryProvider.overrideWithValue(
              InMemoryHolePinRepository(),
            ),
            holeMapTileProviderProvider.overrideWithValue(
              _OfflineTileProvider(),
            ),
            locationServiceProvider.overrideWithValue(_FakeLocationService()),
          ],
          child: const MyApp(),
        ),
      );
      await tester.pumpAndSettle();

      // App defaults to Carbon & White dark theme with exact semantic tokens.
      final materialApp = tester.widget<MaterialApp>(find.byType(MaterialApp));
      expect(materialApp.themeMode, ThemeMode.dark);
      expect(AppTheme.dark.scaffoldBackgroundColor, const Color(0xFF060708));
      expect(AppTheme.dark.colorScheme.surface, const Color(0xFF111315));
      expect(
        AppTheme.dark.colorScheme.surfaceContainerHigh,
        const Color(0xFF1A1D21),
      );
      expect(AppTheme.dark.colorScheme.outline, const Color(0xFF24282E));
      expect(AppTheme.dark.colorScheme.primary, const Color(0xFF10B981));
      expect(AppTheme.dark.colorScheme.secondary, const Color(0xFFE5B84B));
      expect(AppTheme.light.scaffoldBackgroundColor, const Color(0xFFF6F6F4));
      expect(AppTheme.light.colorScheme.primary, const Color(0xFF0D8A5E));

      final ext = AppTheme.dark.extension<ScratchColors>();
      expect(ext, isNotNull);
      expect(ext!.eagle, const Color(0xFFE5B84B));
      expect(ext.birdie, const Color(0xFF10B981));

      // HomeScreen header uses ScratchLogo.
      expect(find.byType(ScratchLogo), findsOneWidget);

      // SummaryScreen displays ScratchLogo header and ScoreBadge for all holes.
      await tester.tap(find.text('Carbon Links'));
      await tester.pumpAndSettle();
      expect(find.byType(ScratchLogo), findsOneWidget);
      expect(find.byType(ScoreBadge), findsNWidgets(5));

      // Return Home and launch an active round to verify GlassSurface HUD & floating dock.
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Start New Round'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Custom Course'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), 'Glass HUD Links');
      await tester.tap(find.text('Start Round'));
      await tester.pumpAndSettle();

      expect(find.byType(GlassSurface), findsAtLeastNWidgets(4));
      expect(
        find.byKey(const ValueKey('scorecard-bottom-bar')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'NewRoundScreen falls back to OSM course-name search on CourseApiService timeout with subtle notice and instant non-hanging round launch',
    (WidgetTester tester) async {
      var courseApiCalls = 0;
      var overpassCalls = 0;

      final timingOutCourseApi = CourseApiService(
        client: MockClient((_) {
          courseApiCalls++;
          throw TimeoutException('Course lookup timed out');
        }),
      );

      final osmClient = MockClient((request) async {
        if (request.url.host == 'nominatim.openstreetmap.org') {
          return http.Response(
            jsonEncode([
              {
                'osm_type': 'way',
                'osm_id': 8801,
                'class': 'leisure',
                'type': 'golf_course',
                'name': 'Betty Allison Golf Course',
                'display_name':
                    'Betty Allison Golf Course, Springfield, Missouri, USA',
                'lat': '37.1520',
                'lon': '-93.2550',
                'address': {
                  'city': 'Springfield',
                  'state': 'Missouri',
                  'ISO3166-2-lvl4': 'US-MO',
                },
              },
            ]),
            200,
          );
        }
        overpassCalls++;
        return http.Response(jsonEncode({'elements': []}), 200);
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            roundRepositoryProvider.overrideWithValue(
              InMemoryRoundRepository(),
            ),
            userClubRepositoryProvider.overrideWithValue(
              InMemoryUserClubRepository(),
            ),
            holePinRepositoryProvider.overrideWithValue(
              InMemoryHolePinRepository(),
            ),
            holeMapTileProviderProvider.overrideWithValue(
              _OfflineTileProvider(),
            ),
            locationServiceProvider.overrideWithValue(_FakeLocationService()),
            courseApiServiceProvider.overrideWithValue(timingOutCourseApi),
            locationCourseSearchServiceProvider.overrideWithValue(
              LocationCourseSearchService(client: osmClient),
            ),
          ],
          child: const MyApp(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Start New Round'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const ValueKey('unified-course-search-field')),
        'betty allison',
      );
      await tester.tap(find.text('Search'));
      await tester.pumpAndSettle();

      // Does not dead-end on a red error card; falls back directly to OSM POI match.
      expect(courseApiCalls, 1);
      expect(overpassCalls, 0);
      expect(find.text('Enter a custom course instead'), findsNothing);
      expect(
        find.byKey(const ValueKey('search-fallback-notice')),
        findsOneWidget,
      );
      expect(find.text('Showing map search results'), findsOneWidget);
      expect(find.text('Betty Allison Golf Course'), findsOneWidget);
      expect(find.text('Springfield, MO'), findsOneWidget);
      // Direct course-name POI results do not show irrelevant radius chips.
      expect(find.text('15 mi'), findsNothing);

      // Tapping the result selects immediately without calling the timed-out API again.
      await tester.tap(find.text('Betty Allison Golf Course'));
      await tester.pumpAndSettle();
      expect(courseApiCalls, 1);
      expect(find.text('Betty Allison Golf Course'), findsOneWidget);
      expect(find.textContaining('standard pars'), findsOneWidget);

      // Launch 9-hole round centered on Betty Allison's OSM coordinates.
      await tester.tap(find.text('9 Holes'));
      await tester.pump();
      await tester.tap(find.text('Start Round'));
      await tester.pumpAndSettle();

      final mapWidget = tester.widget<HoleMapView>(find.byType(HoleMapView));
      expect(mapWidget.fallbackLatitude, closeTo(37.1520, 1e-4));
      expect(mapWidget.fallbackLongitude, closeTo(-93.2550, 1e-4));
      expect(mapWidget.totalHoles, 9);
    },
  );

  testWidgets(
    'NewRoundScreen shows error card only when both CourseApiService and OpenStreetMap fail',
    (WidgetTester tester) async {
      final failingCourseApi = CourseApiService(
        client: MockClient((_) => throw TimeoutException('API timed out')),
      );
      final failingOsm = LocationCourseSearchService(
        client: MockClient((_) => throw http.ClientException('Offline')),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            roundRepositoryProvider.overrideWithValue(
              InMemoryRoundRepository(),
            ),
            userClubRepositoryProvider.overrideWithValue(
              InMemoryUserClubRepository(),
            ),
            holePinRepositoryProvider.overrideWithValue(
              InMemoryHolePinRepository(),
            ),
            holeMapTileProviderProvider.overrideWithValue(
              _OfflineTileProvider(),
            ),
            locationServiceProvider.overrideWithValue(_FakeLocationService()),
            courseApiServiceProvider.overrideWithValue(failingCourseApi),
            locationCourseSearchServiceProvider.overrideWithValue(failingOsm),
          ],
          child: const MyApp(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Start New Round'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const ValueKey('unified-course-search-field')),
        'betty allison',
      );
      await tester.tap(find.text('Search'));
      await tester.pumpAndSettle();

      expect(find.text('Enter a custom course instead'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('search-fallback-notice')),
        findsNothing,
      );
    },
  );

  testWidgets(
    'HoleMapView unlocks overzoom (maxZoom 22, maxNativeZoom 19) and tightly frames short rotated Par 3 holes offline',
    (WidgetTester tester) async {
      // ~105-yard diagonal Par 3 (NE bearing ~45°)
      final pinRepo = InMemoryHolePinRepository(
        initialPins: [
          CourseHolePin(
            id: 'pin-short-par3',
            courseKey: 'short par 3 club',
            holeNumber: 1,
            teeLat: 36.56800,
            teeLng: -121.94900,
            greenLat: 36.56862,
            greenLng: -121.94825,
          ),
        ],
      );
      // On-hole player standing near the tee box
      final fakeLocation = _FakeLocationService(
        positions: const [
          GpsCoordinate(latitude: 36.56808, longitude: -121.94892),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            holePinRepositoryProvider.overrideWithValue(pinRepo),
            holeMapTileProviderProvider.overrideWithValue(
              _OfflineTileProvider(),
            ),
            locationServiceProvider.overrideWithValue(fakeLocation),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: HoleMapView(
                courseKey: 'short par 3 club',
                holeNumber: 1,
                holePar: 3,
                holeYardage: 105,
                bottomHudPadding: 96.0,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Verify unlocked MapOptions.maxZoom and TileLayer.maxNativeZoom.
      final mapWidget = tester.widget<FlutterMap>(find.byType(FlutterMap));
      expect(mapWidget.options.maxZoom, 22.0);
      final tileLayer = tester.widget<TileLayer>(find.byType(TileLayer));
      expect(tileLayer.maxNativeZoom, 19);

      // Verify tight rotated framing: green sits vertically above tee and zooms past 18.5.
      final camera = mapWidget.mapController!.camera;
      expect(camera.zoom, greaterThan(18.5));
      expect(camera.zoom, lessThanOrEqualTo(21.5));

      final greenCenter = tester.getCenter(
        find.byKey(const ValueKey('hole-map-green-marker')),
      );
      final teeCenter = tester.getCenter(
        find.byKey(const ValueKey('hole-map-tee-marker')),
      );
      final playerCenter = tester.getCenter(
        find.byKey(const ValueKey('hole-map-player-marker')),
      );
      expect(greenCenter.dy, lessThan(teeCenter.dy));
      // Green and Tee markers are cleanly separated vertically inside the viewport.
      expect(teeCenter.dy - greenCenter.dy, greaterThan(160.0));
      expect(playerCenter.dy, greaterThan(greenCenter.dy));
    },
  );

  testWidgets(
    'HoleMapView auto-imports OSM tee & green pins with Auto-mapped badge and allows manual pin override offline',
    (WidgetTester tester) async {
      final pinRepo = InMemoryHolePinRepository();
      final osmPayload = {
        'elements': [
          {
            'type': 'way',
            'id': 901,
            'tags': {'golf': 'hole', 'ref': '1', 'par': '4'},
            'geometry': [
              {'lat': 37.1975, 'lon': -93.3000},
              {'lat': 37.2001, 'lon': -93.2999},
            ],
          },
          {
            'type': 'way',
            'id': 902,
            'tags': {'golf': 'green'},
            'geometry': [
              {'lat': 37.2000, 'lon': -93.3002},
              {'lat': 37.2000, 'lon': -93.2996},
              {'lat': 37.2004, 'lon': -93.2996},
              {'lat': 37.2004, 'lon': -93.3002},
              {'lat': 37.2000, 'lon': -93.3002},
            ],
          },
        ],
      };

      final osmService = OsmHoleImportService(
        client: MockClient(
          (_) async => http.Response(jsonEncode(osmPayload), 200),
        ),
      );
      final fakeLocation = _FakeLocationService(
        positions: const [
          GpsCoordinate(latitude: 37.1982, longitude: -93.2999),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            holePinRepositoryProvider.overrideWithValue(pinRepo),
            osmHoleImportServiceProvider.overrideWithValue(osmService),
            holeMapTileProviderProvider.overrideWithValue(
              _OfflineTileProvider(),
            ),
            locationServiceProvider.overrideWithValue(fakeLocation),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: HoleMapView(
                courseKey: 'osm auto links',
                holeNumber: 1,
                holePar: 4,
                totalHoles: 9,
                fallbackLatitude: 37.1990,
                fallbackLongitude: -93.3000,
                bottomHudPadding: 96.0,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Auto-imported tee & green pins render alongside a brief non-overlapping Auto-mapped toast.
      expect(find.byKey(const ValueKey('hole-map-tee-marker')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('hole-map-green-marker')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('hole-map-auto-mapped-toast')),
        findsOneWidget,
      );
      expect(find.text('Auto-mapped'), findsOneWidget);

      // Verify Auto-mapped toast sits well clear of the red green flagstick.
      final toastRect = tester.getRect(
        find.byKey(const ValueKey('hole-map-auto-mapped-toast')),
      );
      final greenFlagRect = tester.getRect(
        find.byKey(const ValueKey('hole-map-green-marker')),
      );
      expect(toastRect.top, greaterThan(greenFlagRect.bottom));

      expect(
        find.byKey(const ValueKey('hole-map-front-back-hud')),
        findsOneWidget,
      );
      expect(find.text('TO GREEN'), findsOneWidget);

      // Auto-mapped toast auto-dismisses cleanly after its brief display window.
      await tester.pump(const Duration(seconds: 4));
      expect(
        find.byKey(const ValueKey('hole-map-auto-mapped-toast')),
        findsNothing,
      );

      // Manually placing the green pin persists to HolePinRepository.
      await tester.tap(find.byTooltip('Set Green'));
      await tester.pumpAndSettle();
      expect(find.text('Tap map to place Green pin'), findsOneWidget);

      final mapRect = tester.getRect(find.byType(FlutterMap));
      await tester.tapAt(Offset(mapRect.center.dx, mapRect.top + 220));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();

      expect(find.text('Tap map to place Green pin'), findsNothing);
      expect(
        find.byKey(const ValueKey('hole-map-auto-mapped-toast')),
        findsNothing,
      );
      final savedPins = await pinRepo.fetchPinsForCourse('osm auto links');
      expect(savedPins.containsKey(1), isTrue);
      expect(savedPins[1]!.hasGreen, isTrue);
      expect(savedPins[1]!.hasTee, isTrue);
    },
  );

  testWidgets(
    'HoleMapView tap-to-measure reticle moves/clears with My Bag club badge and toggles distance arcs without breaking manual pin placement',
    (WidgetTester tester) async {
      // ~380-yard Northbound Par 4 (tee at 36.5660 -> green at 36.56913)
      final pinRepo = InMemoryHolePinRepository(
        initialPins: [
          CourseHolePin(
            id: 'reticle-pin-1',
            courseKey: 'reticle links',
            holeNumber: 1,
            teeLat: 36.5660,
            teeLng: -121.9490,
            greenLat: 36.56913,
            greenLng: -121.9490,
          ),
        ],
      );
      // Seed My Bag with closely spaced yardages so any fairway tap matches a club
      final clubRepo = InMemoryUserClubRepository(
        initialClubs: [
          UserClub(
            id: 'bag-pw',
            name: 'PW',
            category: ClubCategory.wedge,
            sortOrder: 150,
            targetYardage: 130,
          ),
          UserClub(
            id: 'bag-8i',
            name: '8i',
            category: ClubCategory.iron,
            sortOrder: 130,
            targetYardage: 155,
          ),
          UserClub(
            id: 'bag-6i',
            name: '6i',
            category: ClubCategory.iron,
            sortOrder: 110,
            targetYardage: 180,
          ),
          UserClub(
            id: 'bag-4h',
            name: '4H',
            category: ClubCategory.hybrid,
            sortOrder: 60,
            targetYardage: 205,
          ),
          UserClub(
            id: 'bag-3w',
            name: '3W',
            category: ClubCategory.wood,
            sortOrder: 20,
            targetYardage: 230,
          ),
        ],
      );
      // Player standing near tee box (on-hole)
      final fakeLocation = _FakeLocationService(
        positions: const [
          GpsCoordinate(latitude: 36.5661, longitude: -121.9490),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            holePinRepositoryProvider.overrideWithValue(pinRepo),
            userClubRepositoryProvider.overrideWithValue(clubRepo),
            holeMapTileProviderProvider.overrideWithValue(
              _OfflineTileProvider(),
            ),
            locationServiceProvider.overrideWithValue(fakeLocation),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: HoleMapView(
                courseKey: 'reticle links',
                holeNumber: 1,
                holePar: 4,
                holeYardage: 380,
                bottomHudPadding: 96.0,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Initially: no reticle, no distance arcs.
      expect(
        find.byKey(const ValueKey('hole-map-target-reticle')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('hole-map-clear-target-chip')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('hole-map-arc-label-100')),
        findsNothing,
      );

      // Tap center of fairway -> places Target Reticle, inline carry + approach badges, and Clear Target chip.
      final mapRect = tester.getRect(find.byType(FlutterMap));
      final firstTap = Offset(mapRect.center.dx, mapRect.center.dy);
      await tester.tapAt(firstTap);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('hole-map-target-reticle')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('hole-map-carry-badge')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('hole-map-approach-badge')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('hole-map-clear-target-chip')),
        findsOneWidget,
      );
      expect(find.text('Clear'), findsOneWidget);
      expect(find.byTooltip('Clear Target'), findsOneWidget);

      // Verify carry badge displays yardage + matched club from My Bag (e.g. "180y · 6i").
      final carryTextWidget = tester.widget<Text>(
        find.descendant(
          of: find.byKey(const ValueKey('hole-map-carry-badge')),
          matching: find.byType(Text),
        ),
      );
      expect(carryTextWidget.data, contains('y · '));

      final firstReticleCenter = tester.getCenter(
        find.byKey(const ValueKey('hole-map-target-reticle')),
      );

      // Tapping a new fairway spot moves the Target Reticle smoothly.
      await tester.tapAt(Offset(mapRect.center.dx, mapRect.center.dy - 60));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();

      final movedReticleCenter = tester.getCenter(
        find.byKey(const ValueKey('hole-map-target-reticle')),
      );
      expect(movedReticleCenter.dy, lessThan(firstReticleCenter.dy - 20));

      // Tapping "Clear Target" dismisses the reticle and inline measurement badges.
      await tester.tap(
        find.byKey(const ValueKey('hole-map-clear-target-chip')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('hole-map-target-reticle')),
        findsNothing,
      );
      expect(find.byKey(const ValueKey('hole-map-carry-badge')), findsNothing);
      expect(
        find.byKey(const ValueKey('hole-map-approach-badge')),
        findsNothing,
      );

      // Tap map again, then tap directly on reticle to dismiss.
      await tester.tapAt(firstTap);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('hole-map-target-reticle')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('hole-map-target-reticle')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('hole-map-target-reticle')),
        findsNothing,
      );

      // Toggle concentric Distance Arcs ON -> renders 100y, 150y, 200y labels.
      await tester.tap(find.byKey(const ValueKey('hole-map-arcs-toggle')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('hole-map-arc-label-100')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('hole-map-arc-label-150')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('hole-map-arc-label-200')),
        findsOneWidget,
      );
      expect(find.text('100y'), findsOneWidget);
      expect(find.text('150y'), findsOneWidget);
      expect(find.text('200y'), findsOneWidget);

      // Toggle Distance Arcs OFF -> hides all arc labels cleanly.
      await tester.tap(find.byKey(const ValueKey('hole-map-arcs-toggle')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('hole-map-arc-label-100')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('hole-map-arc-label-150')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('hole-map-arc-label-200')),
        findsNothing,
      );

      // Manual Set Green placement still works cleanly (clears reticle and saves new green pin).
      await tester.tapAt(firstTap);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('hole-map-target-reticle')),
        findsOneWidget,
      );

      final beforePin = (await pinRepo.fetchPinsForCourse('reticle links'))[1]!;
      await tester.tap(find.byTooltip('Set Green'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('hole-map-target-reticle')),
        findsNothing,
      );
      expect(find.text('Tap map to place Green pin'), findsOneWidget);

      await tester.tapAt(Offset(mapRect.center.dx + 25, mapRect.top + 200));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();

      expect(find.text('Tap map to place Green pin'), findsNothing);
      expect(
        find.byKey(const ValueKey('hole-map-target-reticle')),
        findsNothing,
      );
      final afterPin = (await pinRepo.fetchPinsForCourse('reticle links'))[1]!;
      expect(afterPin.greenLat, isNot(equals(beforePin.greenLat)));
    },
  );

  testWidgets(
    'HoleMapView Target Reticle drags smoothly on a rotated fairway map without panning the map and updates yardage live',
    (WidgetTester tester) async {
      // Eastbound ~380-yard Par 4 -> rotated -90° so East points straight up.
      final pinRepo = InMemoryHolePinRepository(
        initialPins: [
          CourseHolePin(
            id: 'drag-pin-1',
            courseKey: 'rotated drag links',
            holeNumber: 1,
            teeLat: 36.5680,
            teeLng: -121.9520,
            greenLat: 36.5680,
            greenLng: -121.9480,
          ),
        ],
      );
      final fakeLocation = _FakeLocationService(
        positions: const [
          GpsCoordinate(latitude: 36.5680, longitude: -121.9518),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            holePinRepositoryProvider.overrideWithValue(pinRepo),
            userClubRepositoryProvider.overrideWithValue(
              InMemoryUserClubRepository(),
            ),
            holeMapTileProviderProvider.overrideWithValue(
              _OfflineTileProvider(),
            ),
            locationServiceProvider.overrideWithValue(fakeLocation),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: HoleMapView(
                courseKey: 'rotated drag links',
                holeNumber: 1,
                holePar: 4,
                bottomHudPadding: 96.0,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final mapWidget = tester.widget<FlutterMap>(find.byType(FlutterMap));
      final cameraBefore = mapWidget.mapController!.camera;
      expect(cameraBefore.rotation, closeTo(-90.0, 2.0));

      // Place reticle near center of rotated fairway.
      final mapRect = tester.getRect(find.byType(FlutterMap));
      await tester.tapAt(mapRect.center);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();

      final reticleFinder = find.byKey(
        const ValueKey('hole-map-target-reticle'),
      );
      expect(reticleFinder, findsOneWidget);

      // Verify >= 56x56 touch target.
      final reticleSize = tester.getSize(reticleFinder);
      expect(reticleSize.width, greaterThanOrEqualTo(56.0));
      expect(reticleSize.height, greaterThanOrEqualTo(56.0));

      final beforeCenter = tester.getCenter(reticleFinder);
      final approachBefore = tester
          .widget<Text>(
            find.descendant(
              of: find.byKey(const ValueKey('hole-map-approach-badge')),
              matching: find.byType(Text),
            ),
          )
          .data!;

      // Drag reticle upward toward the green (East on the rotated map) by 90px.
      await tester.drag(reticleFinder, const Offset(0, -90));
      await tester.pumpAndSettle();

      final afterCenter = tester.getCenter(reticleFinder);
      final approachAfter = tester
          .widget<Text>(
            find.descendant(
              of: find.byKey(const ValueKey('hole-map-approach-badge')),
              matching: find.byType(Text),
            ),
          )
          .data!;
      final cameraAfter = mapWidget.mapController!.camera;

      // Reticle tracked the drag toward the green, approach yardage dropped,
      // and the map camera did not pan away.
      expect(afterCenter.dy, lessThan(beforeCenter.dy - 50));
      expect(approachAfter, isNot(equals(approachBefore)));
      expect(
        cameraAfter.center.latitude,
        closeTo(cameraBefore.center.latitude, 1e-6),
      );
      expect(
        cameraAfter.center.longitude,
        closeTo(cameraBefore.center.longitude, 1e-6),
      );
    },
  );

  testWidgets(
    'ScorecardScreen enables wakelock by default, toggles it from HUD rail, and disables on dispose',
    (WidgetTester tester) async {
      final fakeWakelock = _FakeWakelockService();
      final fakeLocation = _FakeLocationService(
        positions: const [
          GpsCoordinate(latitude: 36.5680, longitude: -121.9490),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            roundRepositoryProvider.overrideWithValue(
              InMemoryRoundRepository(),
            ),
            userClubRepositoryProvider.overrideWithValue(
              InMemoryUserClubRepository(),
            ),
            holePinRepositoryProvider.overrideWithValue(
              InMemoryHolePinRepository(),
            ),
            osmHoleImportServiceProvider.overrideWithValue(
              OsmHoleImportService(
                fallbackOverpassUrls: const <String>[],
                client: MockClient(
                  (_) async => http.Response(jsonEncode({'elements': []}), 200),
                ),
              ),
            ),
            holeMapTileProviderProvider.overrideWithValue(
              _OfflineTileProvider(),
            ),
            locationServiceProvider.overrideWithValue(fakeLocation),
            wakelockServiceProvider.overrideWithValue(fakeWakelock),
          ],
          child: const MyApp(),
        ),
      );
      await tester.pumpAndSettle();

      // Wakelock is not enabled on Home screen.
      expect(fakeWakelock.enableCount, 0);

      // Start a custom round -> enters ScorecardScreen -> wakelock enabled by default.
      await tester.tap(find.text('Start New Round'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Custom Course'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), 'Wakelock Links');
      await tester.tap(find.text('Start Round'));
      await tester.pumpAndSettle();

      expect(fakeWakelock.enableCount, 1);
      expect(fakeWakelock.isEnabled, isTrue);

      // Toggle Keep Screen Awake OFF then ON from the right HUD icon rail.
      final toggleFinder = find.byKey(
        const ValueKey('hole-map-wakelock-toggle'),
      );
      expect(toggleFinder, findsOneWidget);

      await tester.tap(toggleFinder);
      await tester.pumpAndSettle();
      expect(fakeWakelock.disableCount, 1);
      expect(fakeWakelock.isEnabled, isFalse);

      await tester.tap(toggleFinder);
      await tester.pumpAndSettle();
      expect(fakeWakelock.enableCount, 2);
      expect(fakeWakelock.isEnabled, isTrue);

      // Leave ScorecardScreen -> dispose() always disables wakelock.
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(fakeWakelock.disableCount, 2);
      expect(fakeWakelock.isEnabled, isFalse);
    },
  );

  testWidgets(
    'HoleMapView shows compact Retry import pill on OSM network failure and recovers on tap',
    (WidgetTester tester) async {
      var shouldFail = true;
      final pinRepo = InMemoryHolePinRepository();
      final osmService = OsmHoleImportService(
        fallbackOverpassUrls: const <String>[],
        client: MockClient((_) async {
          if (shouldFail) {
            throw TimeoutException('Overpass unreachable');
          }
          return http.Response(
            jsonEncode({
              'elements': [
                {
                  'type': 'way',
                  'id': 911,
                  'tags': {'golf': 'hole', 'ref': '1', 'par': '4'},
                  'geometry': [
                    {'lat': 37.1975, 'lon': -93.3000},
                    {'lat': 37.2002, 'lon': -93.3000},
                  ],
                },
              ],
            }),
            200,
          );
        }),
      );
      final fakeLocation = _FakeLocationService(
        positions: const [
          GpsCoordinate(latitude: 37.1980, longitude: -93.3000),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            holePinRepositoryProvider.overrideWithValue(pinRepo),
            osmHoleImportServiceProvider.overrideWithValue(osmService),
            holeMapTileProviderProvider.overrideWithValue(
              _OfflineTileProvider(),
            ),
            locationServiceProvider.overrideWithValue(fakeLocation),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: HoleMapView(
                courseKey: 'retry ui links',
                courseName: 'Retry UI Links',
                holeNumber: 1,
                holePar: 4,
                totalHoles: 9,
                fallbackLatitude: 37.1990,
                fallbackLongitude: -93.3000,
                bottomHudPadding: 96.0,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Network failure displays compact Retry import chip cleanly.
      expect(
        find.byKey(const ValueKey('hole-map-retry-import-chip')),
        findsOneWidget,
      );
      expect(find.text('Retry import'), findsOneWidget);
      expect(find.byKey(const ValueKey('hole-map-green-marker')), findsNothing);

      // Tapping Retry import after network recovers imports Hole 1 pins & hides retry chip.
      shouldFail = false;
      await tester.tap(find.byKey(const ValueKey('hole-map-retry-import-btn')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('hole-map-retry-import-chip')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('hole-map-green-marker')),
        findsOneWidget,
      );
      // Clean up auto-mapped toast timer before test teardown.
      await tester.pump(const Duration(seconds: 4));
    },
  );

  testWidgets(
    'ScorecardScreen inline stroke stepper pill supports 1-tap Par/Birdie, zero overflow on 360px, live Hole Details sync, and final-hole Finish',
    (WidgetTester tester) async {
      // Simulate a narrow 360px mobile viewport to verify zero overflow/clipping.
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final fakeWakelock = _FakeWakelockService();
      final fakeLocation = _FakeLocationService(
        positions: const [
          GpsCoordinate(latitude: 36.5680, longitude: -121.9490),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            roundRepositoryProvider.overrideWithValue(
              InMemoryRoundRepository(),
            ),
            userClubRepositoryProvider.overrideWithValue(
              InMemoryUserClubRepository(),
            ),
            holePinRepositoryProvider.overrideWithValue(
              InMemoryHolePinRepository(),
            ),
            osmHoleImportServiceProvider.overrideWithValue(
              OsmHoleImportService(
                fallbackOverpassUrls: const <String>[],
                client: MockClient(
                  (_) async => http.Response(jsonEncode({'elements': []}), 200),
                ),
              ),
            ),
            holeMapTileProviderProvider.overrideWithValue(
              _OfflineTileProvider(),
            ),
            locationServiceProvider.overrideWithValue(fakeLocation),
            wakelockServiceProvider.overrideWithValue(fakeWakelock),
          ],
          child: const MyApp(),
        ),
      );
      await tester.pumpAndSettle();

      // Start a 9-hole custom round -> enters ScorecardScreen on Hole 1 (Par 4).
      await tester.tap(find.text('Start New Round'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Custom Course'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), 'Narrow Phone Links');
      await tester.tap(find.text('9 Holes'));
      await tester.pump();
      await tester.tap(find.text('Start Round'));
      await tester.pumpAndSettle();

      // Verify zero layout overflow on 360px screen.
      expect(tester.takeException(), isNull);

      // Unscored state: muted dash '–' and no misleading 'E' badge.
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('hud-hole-strokes')))
            .data,
        '–',
      );
      expect(find.byKey(const ValueKey('hud-hole-to-par-badge')), findsNothing);

      // Generous >= 40x40 touch targets on − and + buttons.
      final decSize = tester.getSize(
        find.byKey(const ValueKey('hud-strokes-decrement')),
      );
      final incSize = tester.getSize(
        find.byKey(const ValueKey('hud-strokes-increment')),
      );
      expect(decSize.width, greaterThanOrEqualTo(40.0));
      expect(decSize.height, greaterThanOrEqualTo(40.0));
      expect(incSize.width, greaterThanOrEqualTo(40.0));
      expect(incSize.height, greaterThanOrEqualTo(40.0));

      // Streamlined dock actions: Add Score is gone, Track Shot & Stats are shown on Hole 1.
      expect(find.text('Add Score'), findsNothing);
      expect(
        find.byKey(const ValueKey('hud-track-shot-button')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('hud-stats-button')), findsOneWidget);
      expect(find.byKey(const ValueKey('hud-finish-button')), findsNothing);

      // 1 tap on + from 0 jumps directly to Par (4, E).
      await tester.tap(find.byKey(const ValueKey('hud-strokes-increment')));
      await tester.pump();
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('hud-hole-strokes')))
            .data,
        '4',
      );
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('hud-hole-to-par-badge')))
            .data,
        'E',
      );

      // Subsequent + steps by +1 -> 5 (+1).
      await tester.tap(find.byKey(const ValueKey('hud-strokes-increment')));
      await tester.pump();
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('hud-hole-strokes')))
            .data,
        '5',
      );
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('hud-hole-to-par-badge')))
            .data,
        '+1',
      );

      // Stepping − five times clears back to 0 ('–' without badge).
      for (var i = 0; i < 5; i++) {
        await tester.tap(find.byKey(const ValueKey('hud-strokes-decrement')));
        await tester.pump();
      }
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('hud-hole-strokes')))
            .data,
        '–',
      );
      expect(find.byKey(const ValueKey('hud-hole-to-par-badge')), findsNothing);

      // 1 tap on − from 0 jumps directly to Birdie (3, -1).
      await tester.tap(find.byKey(const ValueKey('hud-strokes-decrement')));
      await tester.pump();
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('hud-hole-strokes')))
            .data,
        '3',
      );
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('hud-hole-to-par-badge')))
            .data,
        '-1',
      );

      // Tapping the center readout opens Hole Details modal synchronized with dock stepper.
      await tester.tap(find.byKey(const ValueKey('hud-stroke-pill-center')));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('scorecard-strokes-value')))
            .data,
        '3',
      );

      // Increment inside the sheet to 4 -> closes and stays live-synced on dock.
      await tester.tap(find.byIcon(Icons.add_circle_outline));
      await tester.pump();
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('hud-hole-strokes')))
            .data,
        '4',
      );
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('hud-hole-to-par-badge')))
            .data,
        'E',
      );

      // Jump to final hole (Hole 9 of 9) via Full Scorecard -> emerald Finish button appears.
      await tester.tap(find.byTooltip('Full Scorecard'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('H9'));
      await tester.pumpAndSettle();

      expect(find.text('Hole 9'), findsOneWidget);
      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey('hud-stats-button')), findsNothing);
      expect(find.byKey(const ValueKey('hud-finish-button')), findsOneWidget);

      // Hole Details (Stats) remains reachable on Hole 9 by tapping the center of the stepper pill.
      await tester.tap(find.byKey(const ValueKey('hud-stroke-pill-center')));
      await tester.pumpAndSettle();
      expect(find.text('Putts'), findsOneWidget);
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();

      // Tapping Finish on the final hole navigates directly to SummaryScreen.
      await tester.tap(find.byKey(const ValueKey('hud-finish-button')));
      await tester.pumpAndSettle();
      expect(find.text('Round Summary'), findsOneWidget);
    },
  );

  testWidgets(
    'HoleMapView places Clear Target chip in top-right without overlapping Hole pill or flagstick and falls back to TEE -> GREEN when off-course on 360px viewport',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      // ~390-yard Northbound Par 4 with front/back green bounds.
      final pinRepo = InMemoryHolePinRepository(
        initialPins: [
          CourseHolePin(
            id: 'offcourse-pin-1',
            courseKey: 'clear green links',
            holeNumber: 1,
            teeLat: 36.5660,
            teeLng: -121.9500,
            greenLat: 36.5692,
            greenLng: -121.9500,
            greenFrontPosition: const LatLng(36.56905, -121.9500),
            greenBackPosition: const LatLng(36.56935, -121.9500),
          ),
        ],
      );
      // Player GPS is ~26 miles away (~45,800+ yards) — clearly off-course.
      final offCourseLocation = _FakeLocationService(
        positions: const [
          GpsCoordinate(latitude: 36.9450, longitude: -121.9500),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            holePinRepositoryProvider.overrideWithValue(pinRepo),
            userClubRepositoryProvider.overrideWithValue(
              InMemoryUserClubRepository(),
            ),
            holeMapTileProviderProvider.overrideWithValue(
              _OfflineTileProvider(),
            ),
            locationServiceProvider.overrideWithValue(offCourseLocation),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: HoleMapView(
                courseKey: 'clear green links',
                holeNumber: 1,
                holePar: 4,
                holeYardage: 390,
                totalHoles: 18,
                onBack: () {},
                onPreviousHole: () {},
                onNextHole: () {},
                bottomHudPadding: 96.0,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);

      // Off-course GPS falls back to TEE -> GREEN (~390y) with Front/Back, never 45,000y+.
      expect(find.text('TEE → GREEN'), findsOneWidget);
      expect(find.text('TO GREEN'), findsNothing);
      final yardageText = tester
          .widget<Text>(find.byKey(const ValueKey('hole-map-distance-hud')))
          .data!;
      final parsedYards = int.parse(yardageText.replaceAll('y', ''));
      expect(parsedYards, inInclusiveRange(350, 420));
      expect(
        find.byKey(const ValueKey('hole-map-front-back-hud')),
        findsOneWidget,
      );

      // Green flagstick renders comfortably below the top Hole pill with zero overlap.
      final topPillRect = tester.getRect(
        find.byKey(const ValueKey('hole-map-top-pill')),
      );
      final greenMarkerRect = tester.getRect(
        find.byKey(const ValueKey('hole-map-green-marker')),
      );
      expect(greenMarkerRect.top, greaterThan(topPillRect.bottom));

      // Place target reticle -> Clear Target chip sits in top-right without colliding with top Hole pill or green marker.
      final mapRect = tester.getRect(find.byType(FlutterMap));
      await tester.tapAt(mapRect.center);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();

      final clearChipFinder = find.byKey(
        const ValueKey('hole-map-clear-target-chip'),
      );
      expect(clearChipFinder, findsOneWidget);

      final topPillRectAfter = tester.getRect(
        find.byKey(const ValueKey('hole-map-top-pill')),
      );
      final clearRect = tester.getRect(clearChipFinder);
      expect(clearRect.left, greaterThanOrEqualTo(topPillRectAfter.right));
      expect(clearRect.top, lessThan(topPillRectAfter.bottom));
      expect(clearRect.overlaps(topPillRectAfter), isFalse);
      expect(clearRect.overlaps(greenMarkerRect), isFalse);
    },
  );

  testWidgets(
    'HoleMapView renders Wind pill, PLAYS ___y breakdown/toggle, dual-club reticle badges, and Pocket Caddie 2-shot layup drop without overflow on 360px',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      // ~292-yard flat (~331y Plays Like into 11 mph headwind + 18 ft uphill) Par 4
      final pinRepo = InMemoryHolePinRepository(
        initialPins: [
          CourseHolePin(
            id: 'caddie-pin-1',
            courseKey: 'caddie links',
            holeNumber: 1,
            teeLat: 36.5660,
            teeLng: -121.9500,
            greenLat: 36.56840,
            greenLng: -121.9500,
          ),
        ],
      );
      final bagRepo = InMemoryUserClubRepository(
        initialClubs: [
          UserClub(
            id: 'd',
            name: 'Driver',
            category: ClubCategory.wood,
            sortOrder: 10,
            targetYardage: 250,
          ),
          UserClub(
            id: '5w',
            name: '5W',
            category: ClubCategory.wood,
            sortOrder: 30,
            targetYardage: 215,
          ),
          UserClub(
            id: '5i',
            name: '5i',
            category: ClubCategory.iron,
            sortOrder: 100,
            targetYardage: 185,
          ),
          UserClub(
            id: '7i',
            name: '7i',
            category: ClubCategory.iron,
            sortOrder: 120,
            targetYardage: 160,
          ),
          UserClub(
            id: '9i',
            name: '9i',
            category: ClubCategory.iron,
            sortOrder: 140,
            targetYardage: 135,
          ),
          UserClub(
            id: 'pw',
            name: 'PW',
            category: ClubCategory.wedge,
            sortOrder: 150,
            targetYardage: 110,
          ),
          UserClub(
            id: 'sw',
            name: 'SW',
            category: ClubCategory.wedge,
            sortOrder: 170,
            targetYardage: 85,
          ),
        ],
      );
      final prefsRepo = InMemoryCaddiePreferencesRepository();
      final mockWeather = WeatherService(
        client: MockClient(
          (_) async => http.Response(
            jsonEncode({
              'current': {
                'temperature_2m': 68.0,
                'wind_speed_10m': 11.0,
                'wind_direction_10m':
                    0.0, // Straight headwind on Northbound hole
              },
            }),
            200,
          ),
        ),
      );
      final mockElevation = ElevationService(
        client: MockClient((request) async {
          final y =
              double.tryParse(request.url.queryParameters['y'] ?? '') ?? 0;
          // Green sits +18 ft uphill from Tee (+6y slope).
          final elevFt = y > 36.5680 ? 118.0 : 100.0;
          return http.Response(jsonEncode({'value': elevFt}), 200);
        }),
      );
      final fakeLocation = _FakeLocationService(
        positions: const [
          GpsCoordinate(latitude: 36.5660, longitude: -121.9500),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            holePinRepositoryProvider.overrideWithValue(pinRepo),
            userClubRepositoryProvider.overrideWithValue(bagRepo),
            caddiePreferencesRepositoryProvider.overrideWithValue(prefsRepo),
            weatherServiceProvider.overrideWithValue(mockWeather),
            elevationServiceProvider.overrideWithValue(mockElevation),
            holeMapTileProviderProvider.overrideWithValue(
              _OfflineTileProvider(),
            ),
            locationServiceProvider.overrideWithValue(fakeLocation),
          ],
          child: MaterialApp(
            theme: AppTheme.dark,
            home: Scaffold(
              body: HoleMapView(
                courseKey: 'caddie links',
                holeNumber: 1,
                holePar: 4,
                holeYardage: 335,
                totalHoles: 18,
                onBack: () {},
                onPreviousHole: () {},
                onNextHole: () {},
                bottomHudPadding: 96.0,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Zero layout overflow on 360px screen.
      expect(tester.takeException(), isNull);

      // 1. Hole-oriented Wind pill displays wind speed + temp below top-left Back button,
      //    completely clear of the top Hole pill and red flagstick.
      expect(find.byKey(const ValueKey('hole-map-wind-pill')), findsOneWidget);
      expect(find.text('11 mph'), findsOneWidget);
      expect(find.text('68°'), findsOneWidget);
      final windRect = tester.getRect(
        find.byKey(const ValueKey('hole-map-wind-pill')),
      );
      final topPillRect = tester.getRect(
        find.byKey(const ValueKey('hole-map-top-pill')),
      );
      final greenRect = tester.getRect(
        find.byKey(const ValueKey('hole-map-green-marker')),
      );
      expect(windRect.top, greaterThanOrEqualTo(topPillRect.bottom));
      expect(windRect.overlaps(topPillRect), isFalse);
      expect(windRect.overlaps(greenRect), isFalse);

      // 2. Bottom-left yardage card shows emerald PLAYS ___y > actual yardage.
      final actualText = tester
          .widget<Text>(find.byKey(const ValueKey('hole-map-distance-hud')))
          .data!;
      final actualYards = int.parse(actualText.replaceAll('y', ''));
      final playsLikeFinder = find.byKey(
        const ValueKey('hole-map-plays-like-value'),
      );
      expect(playsLikeFinder, findsOneWidget);
      final playsLikeText = tester.widget<Text>(playsLikeFinder).data!;
      expect(playsLikeText, startsWith('PLAYS '));
      final playsLikeYards = int.parse(
        playsLikeText.replaceAll('PLAYS ', '').replaceAll('y', ''),
      );
      expect(playsLikeYards, greaterThan(actualYards));

      // 3. Open Pocket Caddie card from right icon rail -> shows Aggressive & Smart Layup cleanly.
      await tester.tap(find.byKey(const ValueKey('hole-map-caddie-toggle')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(
        find.byKey(const ValueKey('hole-map-caddie-card')),
        findsOneWidget,
      );
      expect(find.text('Pocket Caddie'), findsOneWidget);
      expect(find.text('Aggressive'), findsOneWidget);
      expect(find.text('Smart Layup'), findsOneWidget);

      // 4. Tap Smart Layup -> drops target reticle on fairway and shows dual-club badges!
      await tester.tap(
        find.byKey(const ValueKey('hole-map-caddie-option-smartLayup')),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('hole-map-caddie-card')), findsNothing);
      expect(
        find.byKey(const ValueKey('hole-map-target-reticle')),
        findsOneWidget,
      );
      final carryLabel = tester
          .widget<Text>(
            find.descendant(
              of: find.byKey(const ValueKey('hole-map-carry-badge')),
              matching: find.byType(Text),
            ),
          )
          .data!;
      final approachLabel = tester
          .widget<Text>(
            find.descendant(
              of: find.byKey(const ValueKey('hole-map-approach-badge')),
              matching: find.byType(Text),
            ),
          )
          .data!;
      expect(carryLabel, contains('y · '));
      expect(approachLabel, contains('y · '));

      // 5. Tap yardage card -> opens Plays Like Breakdown sheet, toggle OFF -> hides PLAYS ___y.
      await tester.tap(find.byKey(const ValueKey('hole-map-distance-hud')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('plays-like-breakdown-sheet')),
        findsOneWidget,
      );
      expect(find.text('Actual GPS'), findsOneWidget);
      expect(find.text('Slope'), findsOneWidget);
      expect(find.text('Wind'), findsOneWidget);
      expect(find.text('Temperature'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('plays-like-toggle-switch')));
      await tester.pumpAndSettle();
      expect(prefsRepo.stored.playsLikeEnabled, isFalse);

      // Close sheet -> HUD reflects PLAYS OFF.
      Navigator.of(
        tester.element(
          find.byKey(const ValueKey('plays-like-breakdown-sheet')),
        ),
      ).pop();
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('hole-map-plays-like-value')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('hole-map-plays-like-off')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'MyBagScreen displays Preferred Approach Distance selector (default 100y) and persists selection on 360px viewport',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final prefsRepo = InMemoryCaddiePreferencesRepository();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            userClubRepositoryProvider.overrideWithValue(
              InMemoryUserClubRepository(),
            ),
            caddiePreferencesRepositoryProvider.overrideWithValue(prefsRepo),
          ],
          child: MaterialApp(theme: AppTheme.dark, home: const MyBagScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(
        find.byKey(const ValueKey('my-bag-preferred-approach-card')),
        findsOneWidget,
      );
      expect(
        tester
            .widget<Text>(
              find.byKey(const ValueKey('my-bag-preferred-approach-value')),
            )
            .data,
        '100y',
      );

      await tester.tap(find.byKey(const ValueKey('my-bag-approach-chip-120')));
      await tester.pumpAndSettle();

      expect(
        tester
            .widget<Text>(
              find.byKey(const ValueKey('my-bag-preferred-approach-value')),
            )
            .data,
        '120y',
      );
      expect(prefsRepo.stored.preferredApproachYards, 120);
    },
  );
}
