import 'dart:math' as math;
import '../../step_tracking/models/daily_steps.dart';

int _integer(Object? value) {
  if (value is! int || value < 0) throw const FormatException('Invalid integer');
  return value;
}
double _number(Object? value) {
  if (value is! num || !value.isFinite || value < 0) {
    throw const FormatException('Invalid number');
  }
  return value.toDouble();
}
DateTime? _date(Object? value) => value == null ? null : DateTime.parse(value as String);

class RouteCoordinate {
  RouteCoordinate(this.x, this.y) {
    if (!x.isFinite || !y.isFinite || x < 0 || x > 1 || y < 0 || y > 1) {
      throw const FormatException('Invalid coordinate');
    }
  }
  final double x, y;
  factory RouteCoordinate.fromJson(Map<String, dynamic> j) =>
      RouteCoordinate(_number(j['x']), _number(j['y']));
}

class Journey {
  Journey.fromJson(Map<String, dynamic> j)
      : id = _integer(j['id']), code = j['code'] as String,
        name = j['name'] as String, description = j['description'] as String?,
        routeType = j['routeType'] as String, totalDistance = _number(j['totalDistance']),
        coverImageUrl = j['coverImageUrl'] as String?, mapImageUrl = j['mapImageUrl'] as String?,
        mapWidth = _integer(j['mapWidth']), mapHeight = _integer(j['mapHeight']),
        defaultRoute = j['defaultRoute'] as bool, selected = j['selected'] as bool,
        creditedSteps = _integer(j['creditedSteps']), distanceCm = j['distanceCm'] == null ? (_number(j['progressDistance']) * 100000).round() : _integer(j['distanceCm']), progressDistance = _number(j['progressDistance']),
        status = j['status'] as String, startedAt = _date(j['startedAt']), completedAt = _date(j['completedAt']) {
    if (id == 0 || totalDistance <= 0 || progressDistance > totalDistance ||
        mapWidth == 0 || mapHeight == 0 || !['unlocked', 'in_progress', 'completed'].contains(status)) {
      throw const FormatException('Invalid journey');
    }
  }
  final int id, mapWidth, mapHeight, creditedSteps, distanceCm;
  final String code, name, routeType, status;
  final String? description, coverImageUrl, mapImageUrl;
  final bool selected, defaultRoute;
  final double totalDistance, progressDistance;
  final DateTime? startedAt, completedAt;
  bool get completed => status == 'completed';
}

class JourneyPoint {
  JourneyPoint.fromJson(Map<String, dynamic> j)
      : id = _integer(j['id']), routeId = _integer(j['routeId']),
        code = j['code'] as String, name = j['name'] as String,
        pointOrder = _integer(j['pointOrder']), pointType = j['pointType'] as String,
        distanceFromStart = _number(j['distanceFromStart']),
        position = RouteCoordinate(_number(j['positionX']), _number(j['positionY'])),
        pathGeometry = List.unmodifiable((j['pathGeometry'] as List).map((v) =>
            RouteCoordinate.fromJson(v as Map<String, dynamic>))),
        unlockedAt = _date(j['unlockedAt']), description = j['description'] as String?,
        imageUrl = j['imageUrl'] as String?;
  final int id, routeId, pointOrder;
  final String code, name, pointType;
  final double distanceFromStart;
  final RouteCoordinate position;
  final List<RouteCoordinate> pathGeometry;
  final DateTime? unlockedAt;
  final String? description, imageUrl;
  bool get confirmed => unlockedAt != null;
  bool get isFinish => pointType == 'finish';
}

class RouteSnapshot {
  RouteSnapshot.fromJson(Map<String, dynamic> j)
      : selectedRouteId = _integer(j['selectedRouteId']),
        stepLengthCm = j['stepLengthCm'] == null ? 65 : _integer(j['stepLengthCm']),
        routes = List.unmodifiable((j['routes'] as List).map((v) => Journey.fromJson(v as Map<String, dynamic>))),
        points = List.unmodifiable((j['points'] as List).map((v) => JourneyPoint.fromJson(v as Map<String, dynamic>))),
        processedSteps = Map.unmodifiable(_parseDays(j['days'] as List)) {
    final ids = routes.map((r) => r.id).toSet();
    if (stepLengthCm == 0 || ids.length != routes.length ||
        routes.where((r) => r.selected).length != 1 ||
        !routes.any((r) => r.id == selectedRouteId && r.selected) ||
        points.map((p) => p.id).toSet().length != points.length ||
        points.any((p) => !ids.contains(p.routeId))) {
      throw const FormatException('Invalid route snapshot');
    }
    for (final route in routes) {
      final ordered = pointsFor(route.id);
      var previous = 0.0;
      for (var i = 0; i < ordered.length; i++) {
        final p = ordered[i];
        if (p.pointOrder != i + 1 || p.distanceFromStart < previous ||
            p.distanceFromStart > route.totalDistance) {
          throw const FormatException('Invalid point order');
        }
        previous = p.distanceFromStart;
      }
    }
  }
  static Map<String, int> _parseDays(List rows) {
    final result = <String, int>{};
    for (final row in rows) {
      final date = row['stepDate'] as String;
      if (result.containsKey(date) || DateTime.tryParse(date) == null) {
        throw const FormatException('Invalid route day');
      }
      result[date] = _integer(row['processedSteps']);
    }
    return result;
  }
  final int selectedRouteId, stepLengthCm;
  final List<Journey> routes;
  final List<JourneyPoint> points;
  final Map<String, int> processedSteps;
  Journey get selected => routes.singleWhere((r) => r.id == selectedRouteId);
  List<JourneyPoint> pointsFor(int id) => points.where((p) => p.routeId == id).toList()
    ..sort((a, b) => a.pointOrder.compareTo(b.pointOrder));

  RouteProjection project(int userId, Iterable<DailySteps> days, {bool selectionUncertain = false}) {
    final route = selected;
    var delta = 0;
    final local = <String, int>{};
    for (final day in days) {
      if (day.userId != userId) continue;
      local[day.date] = math.max(local[day.date] ?? 0, day.count);
    }
    if (!selectionUncertain && !route.completed) {
      for (final entry in local.entries) {
        delta += math.max(0, entry.value - (processedSteps[entry.key] ?? 0));
      }
    }
    // Match the server's truncation to thousandths of a kilometre.
    final limit = (route.totalDistance * 100000).round();
    final cm = math.min(limit, route.distanceCm + delta * stepLengthCm);
    final distance = selectionUncertain || route.completed || delta == 0
        ? route.progressDistance : (cm ~/ 100) / 1000;
    return RouteProjection(route, distance, delta, selectionUncertain);
  }
}

class RouteProjection {
  const RouteProjection(this.route, this.distance, this.additionalSteps, this.selectionUncertain);
  final Journey route;
  final double distance;
  final int additionalSteps;
  final bool selectionUncertain;
  bool reached(JourneyPoint point) => point.routeId == route.id &&
      (point.confirmed || (!selectionUncertain && point.distanceFromStart <= distance));
  bool get provisional => distance > route.progressDistance;
}
