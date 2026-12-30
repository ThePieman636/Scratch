import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:scratch/data/hole_pin_repository.dart';
import 'package:scratch/models/course_hole_pin.dart';
import 'package:scratch/models/round.dart';
import 'package:scratch/providers/hole_pins_provider.dart';
import 'package:scratch/providers/round_provider.dart';
import 'package:scratch/services/osm_hole_import_service.dart';

void main() {
  group('CourseHolePinsNotifier', () {
    late InMemoryHolePinRepository repository;
    late ProviderContainer container;

    setUp(() {
      repository = InMemoryHolePinRepository(
        initialPins: [
          CourseHolePin(
            id: 'pin-1',
            courseKey: 'pebble beach',
            holeNumber: 1,
            teeLat: 36.5680,
            teeLng: -121.9490,
          ),
        ],
      );
      container = ProviderContainer(
        overrides: [holePinRepositoryProvider.overrideWithValue(repository)],
      );
    });

    tearDown(() {
      container.dispose();
    });

    test('fetches existing pins keyed by holeNumber', () async {
      final pins = await container.read(
        courseHolePinsProvider('pebble beach').future,
      );

      expect(pins.length, 1);
      expect(pins[1]?.teeLat, 36.5680);
      expect(
        container
            .read(holePinProvider((courseKey: 'pebble beach', holeNumber: 1)))
            ?.id,
        'pin-1',
      );
    });

    test(
      'setGreenPin and setTeePin upsert while preserving opposite pin',
      () async {
        await container.read(courseHolePinsProvider('pebble beach').future);
        final notifier = container.read(
          courseHolePinsProvider('pebble beach').notifier,
        );

        // Adding green pin to hole 1 preserves the existing tee pin.
        await notifier.setGreenPin(holeNumber: 1, lat: 36.5700, lng: -121.9485);
        final hole1 = container
            .read(courseHolePinsProvider('pebble beach'))
            .requireValue[1]!;
        expect(hole1.id, 'pin-1');
        expect(hole1.teeLat, 36.5680);
        expect(hole1.greenLat, 36.5700);
        expect(hole1.greenLng, -121.9485);

        // Setting tee pin on hole 2 creates a new row, then setting green preserves it.
        await notifier.setTeePin(holeNumber: 2, lat: 36.5710, lng: -121.9480);
        await notifier.setGreenPin(holeNumber: 2, lat: 36.5725, lng: -121.9475);

        final persisted = await repository.fetchPinsForCourse('pebble beach');
        expect(persisted.length, 2);
        expect(persisted[2]?.teeLat, 36.5710);
        expect(persisted[2]?.greenLat, 36.5725);
      },
    );
  });

  group('mergeHolePinsWithOsm', () {
    test(
      'never overwrites saved tee/green pins and fills only missing coordinates',
      () {
        const courseKey = 'pebble beach';
        final savedPins = <int, CourseHolePin>{
          // Hole 1: user saved BOTH tee and green
          1: CourseHolePin(
            id: 'pin-1',
            courseKey: courseKey,
            holeNumber: 1,
            teeLat: 36.5670,
            teeLng: -121.9500,
            greenLat: 36.5695,
            greenLng: -121.9500,
          ),
          // Hole 2: user saved ONLY tee
          2: CourseHolePin(
            id: 'pin-2',
            courseKey: courseKey,
            holeNumber: 2,
            teeLat: 36.5700,
            teeLng: -121.9490,
          ),
        };

        final importedHoles = <int, ImportedOsmHole>{
          1: const ImportedOsmHole(
            holeNumber: 1,
            teePosition: LatLng(36.5600, -121.9600),
            greenPosition: LatLng(36.5610, -121.9600),
          ),
          2: const ImportedOsmHole(
            holeNumber: 2,
            teePosition: LatLng(36.5705, -121.9495),
            greenPosition: LatLng(36.5730, -121.9490),
            greenFrontPosition: LatLng(36.5728, -121.9490),
            greenBackPosition: LatLng(36.5732, -121.9490),
            snappedToGreenPolygon: true,
          ),
          3: const ImportedOsmHole(
            holeNumber: 3,
            teePosition: LatLng(36.5740, -121.9480),
            greenPosition: LatLng(36.5760, -121.9480),
            snappedToGreenPolygon: false,
          ),
        };

        final merged = mergeHolePinsWithOsm(
          courseKey: courseKey,
          savedPins: savedPins,
          importedHoles: importedHoles,
        );

        // Hole 1: completely untouched
        final hole1 = merged[1]!;
        expect(hole1.teeLat, 36.5670);
        expect(hole1.greenLat, 36.5695);
        expect(hole1.pinSource, HolePinSource.manual);
        expect(hole1.isAutoImported, isFalse);

        // Hole 2: saved tee preserved, green filled from OSM -> mixed
        final hole2 = merged[2]!;
        expect(hole2.teeLat, 36.5700);
        expect(hole2.greenLat, 36.5730);
        expect(hole2.isTeeAutoImported, isFalse);
        expect(hole2.isGreenAutoImported, isTrue);
        expect(hole2.pinSource, HolePinSource.mixed);
        expect(hole2.greenFrontPosition, const LatLng(36.5728, -121.9490));
        expect(hole2.greenBackPosition, const LatLng(36.5732, -121.9490));

        // Hole 3: fully auto-imported from OSM
        final hole3 = merged[3]!;
        expect(hole3.teeLat, 36.5740);
        expect(hole3.greenLat, 36.5760);
        expect(hole3.pinSource, HolePinSource.osmAutoImport);
        expect(hole3.isAutoImported, isTrue);
      },
    );
  });

  group('CourseHolePinsNotifier OSM auto-import integration', () {
    test(
      'merges OSM pins on build, preserves Supabase pins, and switches to manual on edit',
      () async {
        const courseName = 'Betty Allison Golf Course';
        final courseKey = normalizeCourseKey(courseName: courseName);

        // Pre-seed Hole 1 as saved in repository (Supabase)
        final repo = InMemoryHolePinRepository(
          initialPins: [
            CourseHolePin(
              id: 'saved-1',
              courseKey: courseKey,
              holeNumber: 1,
              teeLat: 37.1400,
              teeLng: -93.3100,
              greenLat: 37.1425,
              greenLng: -93.3100,
            ),
          ],
        );

        final overpassPayload = {
          'elements': [
            // OSM Hole 1 (must NOT overwrite saved Hole 1)
            {
              'type': 'way',
              'id': 1,
              'tags': {'golf': 'hole', 'ref': '1'},
              'geometry': [
                {'lat': 37.1390, 'lon': -93.3110},
                {'lat': 37.1410, 'lon': -93.3110},
              ],
            },
            // OSM Hole 2 (missing from repo -> should auto-import)
            {
              'type': 'way',
              'id': 2,
              'tags': {'golf': 'hole', 'ref': '2'},
              'geometry': [
                {'lat': 37.1430, 'lon': -93.3090},
                {'lat': 37.1455, 'lon': -93.3090},
              ],
            },
          ],
        };

        var osmCalls = 0;
        final osmService = OsmHoleImportService(
          client: MockClient((_) async {
            osmCalls++;
            return http.Response(jsonEncode(overpassPayload), 200);
          }),
        );

        final container = ProviderContainer(
          overrides: [
            holePinRepositoryProvider.overrideWithValue(repo),
            osmHoleImportServiceProvider.overrideWithValue(osmService),
          ],
        );
        addTearDown(container.dispose);

        // Start an active round with course coordinates
        container
            .read(roundProvider.notifier)
            .startNewRound(
              courseName: courseName,
              length: RoundLength.nine,
              courseLatitude: 37.1420,
              courseLongitude: -93.3100,
            );

        final pins = await container.read(
          courseHolePinsProvider(courseKey).future,
        );
        expect(osmCalls, 1);

        // Hole 1 stayed manual with saved Supabase coordinates
        expect(pins[1]!.teeLat, 37.1400);
        expect(pins[1]!.greenLat, 37.1425);
        expect(
          container.read(
            holePinSourceProvider((courseKey: courseKey, holeNumber: 1)),
          ),
          HolePinSource.manual,
        );

        // Hole 2 was auto-imported from OSM
        expect(pins[2]!.teeLat, 37.1430);
        expect(pins[2]!.greenLat, 37.1455);
        expect(
          container.read(
            holePinSourceProvider((courseKey: courseKey, holeNumber: 2)),
          ),
          HolePinSource.osmAutoImport,
        );

        // Calling importOsmPinsIfNeeded again for same coordinates is a no-op
        await container
            .read(courseHolePinsProvider(courseKey).notifier)
            .importOsmPinsIfNeeded(
              latitude: 37.1420,
              longitude: -93.3100,
              expectedHoles: 9,
            );
        expect(osmCalls, 1);

        // Editing Hole 2's green pin persists to repository and marks it manual
        final updated = await container
            .read(courseHolePinsProvider(courseKey).notifier)
            .setGreenPin(holeNumber: 2, lat: 37.1460, lng: -93.3088);
        expect(updated.greenLat, 37.1460);
        expect(updated.pinSource, HolePinSource.manual);
        expect(
          container.read(
            holePinSourceProvider((courseKey: courseKey, holeNumber: 2)),
          ),
          HolePinSource.manual,
        );

        final persisted = await repo.fetchPinsForCourse(courseKey);
        expect(persisted[2]!.greenLat, closeTo(37.1460, 1e-6));
        expect(persisted[2]!.teeLat, closeTo(37.1430, 1e-6));
      },
    );

    test('silently preserves saved pins when Overpass times out', () async {
      const courseKey = 'silent course';
      final repo = InMemoryHolePinRepository(
        initialPins: [
          CourseHolePin(
            id: 'saved-1',
            courseKey: courseKey,
            holeNumber: 1,
            teeLat: 37.1400,
            teeLng: -93.3100,
          ),
        ],
      );
      final failingOsm = OsmHoleImportService(
        client: MockClient((_) async => throw TimeoutException('timeout')),
      );

      final container = ProviderContainer(
        overrides: [
          holePinRepositoryProvider.overrideWithValue(repo),
          osmHoleImportServiceProvider.overrideWithValue(failingOsm),
        ],
      );
      addTearDown(container.dispose);

      final initialPins = await container.read(
        courseHolePinsProvider(courseKey).future,
      );
      expect(initialPins.length, 1);

      await container
          .read(courseHolePinsProvider(courseKey).notifier)
          .importOsmPinsIfNeeded(
            latitude: 37.1400,
            longitude: -93.3100,
            expectedHoles: 9,
          );

      final state = container.read(courseHolePinsProvider(courseKey));
      expect(state.hasError, isFalse);
      expect(state.value?[1]?.teeLat, 37.1400);
      expect(
        container.read(courseOsmImportStatusProvider(courseKey)),
        OsmHoleImportStatus.networkFailure,
      );
    });

    test(
      'forceRetry recovers after networkFailure without overwriting saved Supabase pins',
      () async {
        const courseKey = 'retry links';
        final repo = InMemoryHolePinRepository(
          initialPins: [
            CourseHolePin(
              id: 'saved-1',
              courseKey: courseKey,
              holeNumber: 1,
              teeLat: 37.1400,
              teeLng: -93.3100,
              greenLat: 37.1425,
              greenLng: -93.3100,
            ),
          ],
        );

        var shouldFail = true;
        final osmService = OsmHoleImportService(
          fallbackOverpassUrls: const <String>[],
          client: MockClient((_) async {
            if (shouldFail) {
              throw TimeoutException('temporary outage');
            }
            return http.Response(
              jsonEncode({
                'elements': [
                  {
                    'type': 'way',
                    'id': 11,
                    'tags': {'golf': 'hole', 'ref': '1'},
                    'geometry': [
                      {'lat': 37.1300, 'lon': -93.3200},
                      {'lat': 37.1320, 'lon': -93.3200},
                    ],
                  },
                  {
                    'type': 'way',
                    'id': 12,
                    'tags': {'golf': 'hole', 'ref': '2'},
                    'geometry': [
                      {'lat': 37.1430, 'lon': -93.3095},
                      {'lat': 37.1455, 'lon': -93.3095},
                    ],
                  },
                ],
              }),
              200,
            );
          }),
        );

        final container = ProviderContainer(
          overrides: [
            holePinRepositoryProvider.overrideWithValue(repo),
            osmHoleImportServiceProvider.overrideWithValue(osmService),
          ],
        );
        addTearDown(container.dispose);

        await container.read(courseHolePinsProvider(courseKey).future);
        final firstStatus = await container
            .read(courseHolePinsProvider(courseKey).notifier)
            .importOsmPinsIfNeeded(
              latitude: 37.1420,
              longitude: -93.3100,
              expectedHoles: 9,
            );
        expect(firstStatus, OsmHoleImportStatus.networkFailure);
        expect(
          container.read(courseOsmImportStatusProvider(courseKey)),
          OsmHoleImportStatus.networkFailure,
        );

        // Retry after outage resolves -> imports Hole 2 while keeping saved Hole 1 untouched
        shouldFail = false;
        final retryStatus = await container
            .read(courseHolePinsProvider(courseKey).notifier)
            .importOsmPinsIfNeeded(
              latitude: 37.1420,
              longitude: -93.3100,
              expectedHoles: 9,
              forceRetry: true,
            );
        expect(retryStatus, OsmHoleImportStatus.success);
        expect(
          container.read(courseOsmImportStatusProvider(courseKey)),
          OsmHoleImportStatus.success,
        );

        final pins = container
            .read(courseHolePinsProvider(courseKey))
            .requireValue;
        expect(pins[1]!.teeLat, 37.1400);
        expect(pins[1]!.pinSource, HolePinSource.manual);
        expect(pins[2]!.teeLat, 37.1430);
        expect(pins[2]!.pinSource, HolePinSource.osmAutoImport);
      },
    );
  });
}
