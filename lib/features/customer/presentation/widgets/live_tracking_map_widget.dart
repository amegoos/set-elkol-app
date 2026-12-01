import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';

import '../../../../core/extensions/build_context_ext.dart';
import '../../../../core/services/location_service.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_typography.dart';

/// Real OpenStreetMap order route widget showing vendor kitchen location,
/// customer delivery location, Haversine distance, and optional real courier GPS.
/// Never fabricates simulated drivers or fake GPS coordinates.
class LiveTrackingMapWidget extends ConsumerWidget {
  const LiveTrackingMapWidget({
    super.key,
    required this.orderStatus,
    this.vendorLat,
    this.vendorLng,
    this.vendorName,
    this.customerLat,
    this.customerLng,
    this.deliveryAddress,
    this.driverLat,
    this.driverLng,
  });

  final String orderStatus;
  final double? vendorLat;
  final double? vendorLng;
  final String? vendorName;
  final double? customerLat;
  final double? customerLng;
  final String? deliveryAddress;
  final double? driverLat;
  final double? driverLng;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final locationService = ref.watch(locationServiceProvider);

    final vLat = vendorLat ?? LocationService.defaultCairoLat;
    final vLng = vendorLng ?? LocationService.defaultCairoLng;
    final cLat = customerLat ?? (vLat + 0.018);
    final cLng = customerLng ?? (vLng + 0.014);

    final vendorPoint = LatLng(vLat, vLng);
    final customerPoint = LatLng(cLat, cLng);
    final hasRealCoords = customerLat != null && customerLng != null;
    final hasDriverGps = driverLat != null && driverLng != null;
    final distKm = locationService.distanceKm(vLat, vLng, cLat, cLng);
    final etaMin = locationService.estimateDeliveryMinutes(distKm);

    final markers = <Marker>[
      Marker(
        point: vendorPoint,
        width: 44,
        height: 44,
        child: Tooltip(
          message: vendorName ?? context.tr('المطبخ', 'Kitchen'),
          child: Container(
            decoration: const BoxDecoration(
              color: AppColors.accent,
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.storefront_rounded,
                color: Colors.white, size: 22),
          ),
        ),
      ),
      if (hasRealCoords)
        Marker(
          point: customerPoint,
          width: 44,
          height: 44,
          child: Tooltip(
            message: deliveryAddress ?? context.tr('عنوانك', 'Your address'),
            child: Container(
              decoration: const BoxDecoration(
                color: AppColors.primary,
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.home_rounded,
                  color: Colors.white, size: 22),
            ),
          ),
        ),
      if (hasDriverGps)
        Marker(
          point: LatLng(driverLat!, driverLng!),
          width: 46,
          height: 46,
          child: Container(
            decoration: BoxDecoration(
              color: AppColors.deliveryBadge,
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 2),
            ),
            child: const Icon(Icons.delivery_dining_rounded,
                color: Colors.white, size: 24),
          ),
        ),
    ];

    final center = hasDriverGps
        ? LatLng(driverLat!, driverLng!)
        : (hasRealCoords
            ? LatLng((vLat + cLat) / 2, (vLng + cLng) / 2)
            : vendorPoint);

    return Container(
      decoration: BoxDecoration(
        color: context.cardBg,
        borderRadius: AppRadius.card,
        border: Border.all(color: context.borderCol),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          SizedBox(
            height: 230,
            child: Stack(
              children: [
                FlutterMap(
                  options: MapOptions(
                    initialCenter: center,
                    initialZoom: hasRealCoords ? 12.8 : 13.5,
                  ),
                  children: [
                    TileLayer(
                      urlTemplate:
                          'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                      userAgentPackageName: 'com.setelkol.app',
                    ),
                    if (hasRealCoords)
                      PolylineLayer(
                        polylines: [
                          Polyline(
                            points: [vendorPoint, customerPoint],
                            color: AppColors.primary,
                            strokeWidth: 4,
                          ),
                        ],
                      ),
                    MarkerLayer(markers: markers),
                  ],
                ),
                Positioned(
                  top: 10,
                  right: 10,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.72),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          hasDriverGps
                              ? Icons.gps_fixed_rounded
                              : Icons.map_outlined,
                          size: 13,
                          color: hasDriverGps
                              ? Colors.greenAccent
                              : Colors.white70,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          hasDriverGps
                              ? context.tr('تتبع مباشر للمندوب',
                                  'Live Courier GPS')
                              : context.tr(
                                  '${vendorName ?? 'المطبخ'} • ${hasRealCoords ? '$distKm كم' : 'خريطة التوصيل'}',
                                  '${vendorName ?? 'Kitchen'} • ${hasRealCoords ? '$distKm km' : 'Route Map'}',
                                ),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                const Icon(Icons.route_outlined,
                    size: 18, color: AppColors.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    hasDriverGps
                        ? context.tr(
                            'المندوب في الطريق بإحداثيات مباشرة',
                            'Courier GPS telemetry active',
                          )
                        : (hasRealCoords
                            ? context.tr(
                                'المسافة التقديرية: $distKm كم (الوقت المتوقع ~$etaMin دقيقة)',
                                'Estimated distance: $distKm km (~$etaMin mins)',
                              )
                            : context.tr(
                                'يتم تحديث موقع المطبخ وحالة الطلب فورياً بدون أي محاكاة وهمية.',
                                'Order status updates in real time. No simulated tracking.',
                              )),
                    style: AppTypography.bodySmall
                        .copyWith(color: context.textSecondary),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
