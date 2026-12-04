abstract class StepSource {
  String get id;
  Future<bool> isAvailable();
  Future<bool> hasPermission();
  Future<bool> requestPermission();
  /// Null means no aggregate is available, not a confirmed zero.
  Future<int?> readSteps(DateTime start, DateTime end);
}
