import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;

class PlaceSuggestion {
  const PlaceSuggestion({
    required this.label,
    required this.latitude,
    required this.longitude,
    this.placeId = '',
    this.type = '',
  });

  final String label;
  final double latitude;
  final double longitude;
  final String placeId;
  final String type;
}

class LocationService {
  LocationService._();
  static final LocationService instance = LocationService._();

  static const _nominatim = 'https://nominatim.openstreetmap.org';

  Future<Position> currentPosition() async {
    final enabled = await Geolocator.isLocationServiceEnabled();
    if (!enabled) {
      throw LocationServiceDisabledException();
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      throw PermissionDeniedException('Konum izni verilmedi.');
    }
    return Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.medium,
        timeLimit: Duration(seconds: 12),
      ),
    );
  }

  Future<PlaceSuggestion?> currentPlace() async {
    final p = await currentPosition();
    return reverse(p.latitude, p.longitude);
  }

  Future<PlaceSuggestion?> reverse(double lat, double lon) async {
    final uri = Uri.parse(
      '$_nominatim/reverse?format=jsonv2&lat=$lat&lon=$lon&zoom=16&addressdetails=1&accept-language=tr',
    );
    final res = await http.get(uri, headers: _headers).timeout(const Duration(seconds: 10));
    if (res.statusCode < 200 || res.statusCode >= 300) return null;
    final json = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    final address = (json['address'] as Map?)?.cast<String, dynamic>() ?? const {};
    final city = (address['city'] ?? address['town'] ?? address['county'] ?? '').toString();
    final neighbourhood = (address['neighbourhood'] ?? address['suburb'] ?? address['village'] ?? '').toString();
    final named = (json['name'] ?? '').toString().trim();
    final parts = <String>[
      if (named.isNotEmpty) named,
      if (neighbourhood.isNotEmpty && neighbourhood != named) neighbourhood,
      if (city.isNotEmpty && city != named && city != neighbourhood) city,
    ];
    final label = parts.isEmpty ? (json['display_name'] ?? 'Mevcut konum').toString() : parts.take(3).join(' • ');
    return PlaceSuggestion(
      label: label,
      latitude: lat,
      longitude: lon,
      placeId: (json['place_id'] ?? '').toString(),
      type: (json['type'] ?? '').toString(),
    );
  }

  Future<List<PlaceSuggestion>> search(String query, {int limit = 8}) async {
    final q = query.trim();
    if (q.length < 2) return const [];
    final uri = Uri.parse(
      '$_nominatim/search?format=jsonv2&addressdetails=1&limit=$limit&accept-language=tr&q=${Uri.encodeQueryComponent(q)}',
    );
    final res = await http.get(uri, headers: _headers).timeout(const Duration(seconds: 10));
    if (res.statusCode < 200 || res.statusCode >= 300) return const [];
    final rows = (jsonDecode(utf8.decode(res.bodyBytes)) as List).cast<Map<String, dynamic>>();
    return rows.map((x) {
      final raw = (x['display_name'] ?? '').toString();
      final compact = raw.split(',').take(4).join(',').trim();
      return PlaceSuggestion(
        label: compact.isEmpty ? raw : compact,
        latitude: double.tryParse((x['lat'] ?? '').toString()) ?? 0,
        longitude: double.tryParse((x['lon'] ?? '').toString()) ?? 0,
        placeId: (x['place_id'] ?? '').toString(),
        type: (x['type'] ?? '').toString(),
      );
    }).toList();
  }

  Map<String, String> get _headers => kIsWeb
      ? const {'Accept': 'application/json'}
      : const {
          'Accept': 'application/json',
          'User-Agent': 'BASEBALL/23 (location picker)',
        };
}
