/// Small formatting helpers for the UI.
library;

String formatBytes(num? bytes) {
  if (bytes == null) {
    return '-';
  }
  const units = ['B', 'KB', 'MB', 'GB'];
  var value = bytes.toDouble();
  var unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  final digits = unit == 0 || value >= 100 ? 0 : 1;
  return '${value.toStringAsFixed(digits)} ${units[unit]}';
}

String formatMs(double? ms) {
  if (ms == null || ms.isNaN) {
    return '-';
  }
  if (ms >= 1000) {
    return '${(ms / 1000).toStringAsFixed(2)} s';
  }
  return '${ms.toStringAsFixed(ms >= 100 ? 0 : 1)} ms';
}

String formatRate(double? perSecond, String unit) {
  if (perSecond == null || perSecond.isNaN) {
    return '-';
  }
  return '${perSecond.toStringAsFixed(1)} $unit';
}

String formatPercent(double? share) {
  if (share == null || share.isNaN) {
    return '-';
  }
  return '${(share * 100).toStringAsFixed(0)}%';
}
