import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';

enum LocationOutcomeStatus {
  success,
  serviceDisabled,
  permissionDenied,
  permissionDeniedForever,
  timeout,
  error,
}

class LocationResult {
  const LocationResult({
    required this.status,
    this.latitude,
    this.longitude,
    this.errorMessageAr,
    this.errorMessageEn,
  });

  final LocationOutcomeStatus status;
  final double? latitude;
  final double? longitude;
  final String? errorMessageAr;
  final String? errorMessageEn;

  bool get isSuccess =>
      status == LocationOutcomeStatus.success &&
      latitude != null &&
      longitude != null;
}

class LocationService {
  static const double defaultCairoLat = 30.0444;
  static const double defaultCairoLng = 31.2357;

  Future<LocationResult> getCurrentPosition() async {
    try {
      final enabled = await Geolocator.isLocationServiceEnabled();
      if (!enabled) {
        return const LocationResult(
          status: LocationOutcomeStatus.serviceDisabled,
          errorMessageAr: 'يرجى تفعيل خدمة تحديد المواقع (GPS) من الإعدادات',
          errorMessageEn: 'Please enable GPS location services',
        );
      }

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
        if (permission == LocationPermission.denied) {
          return const LocationResult(
            status: LocationOutcomeStatus.permissionDenied,
            errorMessageAr: 'تم رفض إذن الوصول للموقع الجغرافي',
            errorMessageEn: 'Location permission was denied',
          );
        }
      }

      if (permission == LocationPermission.deniedForever) {
        return const LocationResult(
          status: LocationOutcomeStatus.permissionDeniedForever,
          errorMessageAr:
              'إذن الموقع محظور نهائياً. يمكنك تفعيله من إعدادات التطبيق',
          errorMessageEn:
              'Location permission is permanently denied. Enable it in app settings.',
        );
      }

      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 12),
        ),
      );
      return LocationResult(
        status: LocationOutcomeStatus.success,
        latitude: pos.latitude,
        longitude: pos.longitude,
      );
    } on TimeoutException {
      return const LocationResult(
        status: LocationOutcomeStatus.timeout,
        errorMessageAr: 'انتهت مهلة تحديد الموقع، يمكنك تحديد النقطة يدوياً على الخريطة',
        errorMessageEn: 'Location request timed out. Pick your spot on the map.',
      );
    } catch (e) {
      return LocationResult(
        status: LocationOutcomeStatus.error,
        errorMessageAr: 'تعذر قراءة موقعك الحالي: $e',
        errorMessageEn: 'Could not read current location: $e',
      );
    }
  }

  Future<bool> openLocationSettings() => Geolocator.openLocationSettings();

  /// Haversine great-circle distance in kilometers.
  double distanceKm(double lat1, double lng1, double lat2, double lng2) {
    const earthRadiusKm = 6371.0;
    final dLat = _toRad(lat2 - lat1);
    final dLng = _toRad(lng2 - lng1);
    final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(_toRad(lat1)) *
            math.cos(_toRad(lat2)) *
            math.sin(dLng / 2) *
            math.sin(dLng / 2);
    final c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
    return double.parse((earthRadiusKm * c).toStringAsFixed(2));
  }

  int estimateDeliveryMinutes(double distKm) {
    return math.max(20, (20 + distKm * 3.5).round());
  }

  bool isWithinCoverage({
    required double vendorLat,
    required double vendorLng,
    required double customerLat,
    required double customerLng,
    double radiusKm = 15.0,
  }) {
    return distanceKm(vendorLat, vendorLng, customerLat, customerLng) <=
        radiusKm;
  }

  double _toRad(double deg) => deg * (math.pi / 180.0);
}

final locationServiceProvider = Provider<LocationService>((ref) {
  return LocationService();
});
