//The GPS Tracking function
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong2.dart';

class GolfGpsService {
  final LatLng targetGreenCenter = const LatLng(38.5767, -92.1736);

  Future<Position> getCurrentLocation() async {
    bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) return Future.error('Location services are disabled.');

    LocationPermission permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) {
        return Future.error('Location permissions are denied.');
      }
    }
    return await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(accuracy: LocationAccuracy.high),
    );
  }

  double calculateDistanceInYards(Position userPosition) {
    const Distance distance = Distance();
    double distanceInMeters = distance.as(
      LengthUnit.Meter,
      LatLng(userPosition.latitude, userPosition.longitude),
      targetGreenCenter,
    );
    return distanceInMeters * 1.09361;
  }
}
