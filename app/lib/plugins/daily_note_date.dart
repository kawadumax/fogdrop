// A civil date, not a UTC instant. UTC just validates the Gregorian tuple.
String dailyNoteDateKey(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-'
    '${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';

DateTime? parseDailyNoteDateKey(String key) {
  if (!RegExp(r'^[0-9]{4}-[0-9]{2}-[0-9]{2}$').hasMatch(key)) return null;
  final date = DateTime.utc(
    int.parse(key.substring(0, 4)),
    int.parse(key.substring(5, 7)),
    int.parse(key.substring(8, 10)),
  );
  return date.year > 0 && dailyNoteDateKey(date) == key ? date : null;
}

({int from, int before}) localDailyNoteBounds(DateTime date) => (
  from: DateTime(date.year, date.month, date.day).millisecondsSinceEpoch,
  before: DateTime(date.year, date.month, date.day + 1).millisecondsSinceEpoch,
);
