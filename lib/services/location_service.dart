import 'package:geolocator/geolocator.dart';

class LocationService {
  Future<Position> currentPosition() async {
    await _ensurePermission();
    return Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 0,
      ),
    );
  }

  Future<Stream<Position>> positionStream() async {
    await _ensurePermission();
    return Geolocator.getPositionStream(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 10,
      ),
    );
  }

  Future<void> _ensurePermission() async {
    final enabled = await Geolocator.isLocationServiceEnabled();
    if (!enabled) {
      throw StateError('El GPS esta desactivado.');
    }

    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied) {
      throw StateError('Permiso de ubicacion denegado.');
    }
    if (permission == LocationPermission.deniedForever) {
      throw StateError('Permiso de ubicacion bloqueado. Habilitalo en Ajustes.');
    }
  }
}
