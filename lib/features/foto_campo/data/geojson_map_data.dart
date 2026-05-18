import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

class GeoJsonMapData {
  const GeoJsonMapData({
    required this.polygons,
    required this.polylines,
    required this.markers,
    required this.points,
  });

  final List<GeoJsonParcelPolygon> polygons;
  final List<Polyline> polylines;
  final List<Marker> markers;
  final List<LatLng> points;

  bool get hasGeometry => points.isNotEmpty;
}

class GeoJsonParcelPolygon {
  const GeoJsonParcelPolygon({
    required this.id,
    required this.refcat,
    required this.points,
    required this.holePointsList,
  });

  final String id;
  final String refcat;
  final List<LatLng> points;
  final List<List<LatLng>>? holePointsList;
}

GeoJsonMapData parseGeoJsonMapData(String content) {
  final decoded = jsonDecode(content);
  final polygons = <GeoJsonParcelPolygon>[];
  final polylines = <Polyline>[];
  final markers = <Marker>[];
  final points = <LatLng>[];

  if (decoded is Map<String, Object?>) {
    final coordinateSystem = _readCoordinateSystem(decoded);
    _readGeoJsonObject(
      decoded,
      polygons,
      polylines,
      markers,
      points,
      coordinateSystem,
    );
  }

  return GeoJsonMapData(
    polygons: polygons,
    polylines: polylines,
    markers: markers,
    points: points,
  );
}

void _readGeoJsonObject(
  Map<String, Object?> object,
  List<GeoJsonParcelPolygon> polygons,
  List<Polyline> polylines,
  List<Marker> markers,
  List<LatLng> points,
  _CoordinateSystem coordinateSystem,
) {
  switch (object['type']) {
    case 'FeatureCollection':
      final features = object['features'];
      if (features is List) {
        for (final feature in features) {
          if (feature is Map<String, Object?>) {
            _readGeoJsonObject(
              feature,
              polygons,
              polylines,
              markers,
              points,
              coordinateSystem,
            );
          }
        }
      }
    case 'Feature':
      final geometry = object['geometry'];
      final refcat = _readRefcat(object['properties']);
      if (geometry is Map<String, Object?>) {
        _readGeometry(
          geometry,
          polygons,
          polylines,
          markers,
          points,
          refcat,
          coordinateSystem,
        );
      }
    case 'GeometryCollection':
      _readGeometry(
        object,
        polygons,
        polylines,
        markers,
        points,
        null,
        coordinateSystem,
      );
    default:
      _readGeometry(
        object,
        polygons,
        polylines,
        markers,
        points,
        null,
        coordinateSystem,
      );
  }
}

void _readGeometry(
  Map<String, Object?> geometry,
  List<GeoJsonParcelPolygon> polygons,
  List<Polyline> polylines,
  List<Marker> markers,
  List<LatLng> points,
  String? refcat,
  _CoordinateSystem coordinateSystem,
) {
  switch (geometry['type']) {
    case 'Polygon':
      _addPolygon(
        geometry['coordinates'],
        polygons,
        points,
        refcat,
        coordinateSystem,
      );
    case 'MultiPolygon':
      final multiPolygon = geometry['coordinates'];
      if (multiPolygon is List) {
        for (final polygonCoordinates in multiPolygon) {
          _addPolygon(
            polygonCoordinates,
            polygons,
            points,
            refcat,
            coordinateSystem,
          );
        }
      }
    case 'LineString':
      _addPolyline(
        geometry['coordinates'],
        polylines,
        points,
        coordinateSystem,
      );
    case 'MultiLineString':
      final multiLine = geometry['coordinates'];
      if (multiLine is List) {
        for (final lineCoordinates in multiLine) {
          _addPolyline(lineCoordinates, polylines, points, coordinateSystem);
        }
      }
    case 'Point':
      _addMarker(geometry['coordinates'], markers, points, coordinateSystem);
    case 'MultiPoint':
      final multiPoint = geometry['coordinates'];
      if (multiPoint is List) {
        for (final pointCoordinates in multiPoint) {
          _addMarker(pointCoordinates, markers, points, coordinateSystem);
        }
      }
    case 'GeometryCollection':
      final geometries = geometry['geometries'];
      if (geometries is List) {
        for (final childGeometry in geometries) {
          if (childGeometry is Map<String, Object?>) {
            _readGeometry(
              childGeometry,
              polygons,
              polylines,
              markers,
              points,
              refcat,
              coordinateSystem,
            );
          }
        }
      }
  }
}

void _addPolygon(
  Object? coordinates,
  List<GeoJsonParcelPolygon> polygons,
  List<LatLng> points,
  String? refcat,
  _CoordinateSystem coordinateSystem,
) {
  if (coordinates is! List || coordinates.isEmpty) {
    return;
  }

  final outerRing = _readPointList(coordinates.first, coordinateSystem);
  if (outerRing.length < 3) {
    return;
  }

  final holes = <List<LatLng>>[];
  for (final ring in coordinates.skip(1)) {
    final hole = _readPointList(ring, coordinateSystem);
    if (hole.length >= 3) {
      holes.add(hole);
    }
  }

  polygons.add(
    GeoJsonParcelPolygon(
      id: 'parcel-${polygons.length}',
      refcat: refcat ?? '',
      points: outerRing,
      holePointsList: holes.isEmpty ? null : holes,
    ),
  );
  points.addAll(outerRing);
  for (final hole in holes) {
    points.addAll(hole);
  }
}

String? _readRefcat(Object? properties) {
  if (properties is! Map<String, Object?>) {
    return null;
  }

  const keys = [
    'REFCAT',
    'refcat',
    'Refcat',
    'referencia_catastral',
    'ReferenciaCatastral',
  ];

  for (final key in keys) {
    final value = properties[key];
    if (value is String && value.trim().isNotEmpty) {
      return value.trim();
    }
    if (value is num) {
      return value.toString();
    }
  }

  return null;
}

void _addPolyline(
  Object? coordinates,
  List<Polyline> polylines,
  List<LatLng> points,
  _CoordinateSystem coordinateSystem,
) {
  final linePoints = _readPointList(coordinates, coordinateSystem);
  if (linePoints.length < 2) {
    return;
  }

  polylines.add(
    Polyline(
      points: linePoints,
      color: const Color(0xFF1565C0),
      strokeWidth: 3,
    ),
  );
  points.addAll(linePoints);
}

void _addMarker(
  Object? coordinates,
  List<Marker> markers,
  List<LatLng> points,
  _CoordinateSystem coordinateSystem,
) {
  final point = _readPoint(coordinates, coordinateSystem);
  if (point == null) {
    return;
  }

  markers.add(
    Marker(
      point: point,
      width: 40,
      height: 40,
      child: const Icon(
        Icons.location_on,
        color: Color(0xFFC62828),
        size: 36,
      ),
    ),
  );
  points.add(point);
}

List<LatLng> _readPointList(
  Object? coordinates,
  _CoordinateSystem coordinateSystem,
) {
  if (coordinates is! List) {
    return const [];
  }

  return coordinates
      .map((coordinate) => _readPoint(coordinate, coordinateSystem))
      .whereType<LatLng>()
      .toList(growable: false);
}

LatLng? _readPoint(Object? coordinates, _CoordinateSystem coordinateSystem) {
  if (coordinates is! List || coordinates.length < 2) {
    return null;
  }

  final longitude = _readDouble(coordinates[0]);
  final latitude = _readDouble(coordinates[1]);
  if (latitude == null || longitude == null) {
    return null;
  }

  if (coordinateSystem == _CoordinateSystem.epsg25831 ||
      _looksLikeEpsg25831(easting: longitude, northing: latitude)) {
    return _epsg25831ToLatLng(easting: longitude, northing: latitude);
  }

  return LatLng(latitude, longitude);
}

double? _readDouble(Object? value) {
  if (value is num) {
    return value.toDouble();
  }

  return null;
}

enum _CoordinateSystem { wgs84, epsg25831 }

_CoordinateSystem _readCoordinateSystem(Map<String, Object?> object) {
  final crs = object['crs'];
  if (crs is Map<String, Object?>) {
    final properties = crs['properties'];
    if (properties is Map<String, Object?>) {
      final name = properties['name']?.toString().toLowerCase();
      if (name != null &&
          (name.contains('epsg:25831') ||
              name.contains('epsg::25831') ||
              name.endsWith('25831'))) {
        return _CoordinateSystem.epsg25831;
      }
    }
  }

  return _CoordinateSystem.wgs84;
}

bool _looksLikeEpsg25831({required double easting, required double northing}) {
  final isValidWgs84 = easting >= -180 &&
      easting <= 180 &&
      northing >= -90 &&
      northing <= 90;
  if (isValidWgs84) {
    return false;
  }

  return easting >= 100000 &&
      easting <= 900000 &&
      northing >= 0 &&
      northing <= 10000000;
}

LatLng _epsg25831ToLatLng({required double easting, required double northing}) {
  const semiMajorAxis = 6378137.0;
  const flattening = 1 / 298.257223563;
  const scaleFactor = 0.9996;
  const falseEasting = 500000.0;
  const zone = 31;

  final eccentricitySquared = flattening * (2 - flattening);
  final secondEccentricitySquared =
      eccentricitySquared / (1 - eccentricitySquared);
  final eastingFromOrigin = easting - falseEasting;
  final meridionalArc = northing / scaleFactor;
  final footprintLatitudeBase =
      meridionalArc /
      (semiMajorAxis *
          (1 -
              eccentricitySquared / 4 -
              3 * math.pow(eccentricitySquared, 2) / 64 -
              5 * math.pow(eccentricitySquared, 3) / 256));
  final e1 =
      (1 - math.sqrt(1 - eccentricitySquared)) /
      (1 + math.sqrt(1 - eccentricitySquared));
  final footprintLatitude = footprintLatitudeBase +
      (3 * e1 / 2 - 27 * math.pow(e1, 3) / 32) *
          math.sin(2 * footprintLatitudeBase) +
      (21 * math.pow(e1, 2) / 16 - 55 * math.pow(e1, 4) / 32) *
          math.sin(4 * footprintLatitudeBase) +
      (151 * math.pow(e1, 3) / 96) * math.sin(6 * footprintLatitudeBase) +
      (1097 * math.pow(e1, 4) / 512) * math.sin(8 * footprintLatitudeBase);

  final sinFootprintLatitude = math.sin(footprintLatitude);
  final cosFootprintLatitude = math.cos(footprintLatitude);
  final tanFootprintLatitude = math.tan(footprintLatitude);
  final c1 =
      secondEccentricitySquared *
      cosFootprintLatitude *
      cosFootprintLatitude;
  final t1 = tanFootprintLatitude * tanFootprintLatitude;
  final n1 = semiMajorAxis /
      math.sqrt(
        1 -
            eccentricitySquared *
                sinFootprintLatitude *
                sinFootprintLatitude,
      );
  final r1 =
      semiMajorAxis *
      (1 - eccentricitySquared) /
      math.pow(
        1 -
            eccentricitySquared *
                sinFootprintLatitude *
                sinFootprintLatitude,
        1.5,
      );
  final d = eastingFromOrigin / (n1 * scaleFactor);

  final latitudeRadians = footprintLatitude -
      (n1 * tanFootprintLatitude / r1) *
          (math.pow(d, 2) / 2 -
              (5 + 3 * t1 + 10 * c1 - 4 * c1 * c1 - 9 * secondEccentricitySquared) *
                  math.pow(d, 4) /
                  24 +
              (61 +
                      90 * t1 +
                      298 * c1 +
                      45 * t1 * t1 -
                      252 * secondEccentricitySquared -
                      3 * c1 * c1) *
                  math.pow(d, 6) /
                  720);
  final centralMeridian = (zone - 1) * 6 - 180 + 3;
  final longitudeRadians =
      (d -
          (1 + 2 * t1 + c1) * math.pow(d, 3) / 6 +
          (5 -
                  2 * c1 +
                  28 * t1 -
                  3 * c1 * c1 +
                  8 * secondEccentricitySquared +
                  24 * t1 * t1) *
              math.pow(d, 5) /
              120) /
      cosFootprintLatitude;

  return LatLng(
    latitudeRadians * 180 / math.pi,
    centralMeridian + longitudeRadians * 180 / math.pi,
  );
}
