import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';

import '../extensions/build_context_ext.dart';
import '../services/location_service.dart';
import '../theme/app_colors.dart';
import '../theme/app_radius.dart';
import '../theme/app_typography.dart';

class AddressMapPicker extends ConsumerStatefulWidget {
  const AddressMapPicker({
    super.key,
    this.initialLat,
    this.initialLng,
    required this.onLocationChanged,
    this.height = 240,
  });

  final double? initialLat;
  final double? initialLng;
  final void Function(double lat, double lng) onLocationChanged;
  final double height;

  @override
  ConsumerState<AddressMapPicker> createState() => _AddressMapPickerState();
}

class _AddressMapPickerState extends ConsumerState<AddressMapPicker> {
  final _mapController = MapController();
  late LatLng _selected;
  bool _locating = false;
  String? _statusMsg;

  @override
  void initState() {
    super.initState();
    _selected = LatLng(
      widget.initialLat ?? LocationService.defaultCairoLat,
      widget.initialLng ?? LocationService.defaultCairoLng,
    );
  }

  Future<void> _detectGps() async {
    setState(() {
      _locating = true;
      _statusMsg = null;
    });

    final result = await ref.read(locationServiceProvider).getCurrentPosition();
    if (!mounted) return;
    setState(() => _locating = false);

    if (result.isSuccess) {
      final next = LatLng(result.latitude!, result.longitude!);
      setState(() => _selected = next);
      _mapController.move(next, 15.5);
      widget.onLocationChanged(next.latitude, next.longitude);
    } else {
      setState(() {
        _statusMsg = context.isAr
            ? result.errorMessageAr
            : result.errorMessageEn;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          height: widget.height,
          decoration: BoxDecoration(
            borderRadius: AppRadius.card,
            border: Border.all(color: context.borderCol),
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            children: [
              FlutterMap(
                mapController: _mapController,
                options: MapOptions(
                  initialCenter: _selected,
                  initialZoom: 14,
                  onTap: (_, latLng) {
                    setState(() => _selected = latLng);
                    widget.onLocationChanged(latLng.latitude, latLng.longitude);
                  },
                ),
                children: [
                  TileLayer(
                    urlTemplate:
                        'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                    userAgentPackageName: 'com.setelkol.app',
                  ),
                  MarkerLayer(
                    markers: [
                      Marker(
                        point: _selected,
                        width: 44,
                        height: 44,
                        child: const Icon(
                          Icons.location_on_rounded,
                          color: AppColors.primary,
                          size: 40,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              Positioned(
                top: 10,
                left: 10,
                right: 10,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.65),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          context.tr(
                            'اضغطي على الخريطة لتحديد الموقع',
                            'Tap anywhere on map to pin location',
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Material(
                      color: AppColors.primary,
                      borderRadius: BorderRadius.circular(20),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(20),
                        onTap: _locating ? null : _detectGps,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 6),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _locating
                                  ? const SizedBox(
                                      width: 14,
                                      height: 14,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : const Icon(Icons.my_location_rounded,
                                      size: 16, color: Colors.white),
                              const SizedBox(width: 4),
                              Text(
                                context.tr('موقعي', 'My GPS'),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Positioned(
                bottom: 8,
                right: 8,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    '${_selected.latitude.toStringAsFixed(4)}, ${_selected.longitude.toStringAsFixed(4)}',
                    style: const TextStyle(color: Colors.white, fontSize: 10),
                  ),
                ),
              ),
            ],
          ),
        ),
        if (_statusMsg != null) ...[
          const SizedBox(height: 6),
          Text(
            _statusMsg!,
            style: AppTypography.bodySmall.copyWith(color: AppColors.warning),
          ),
        ],
      ],
    );
  }
}
