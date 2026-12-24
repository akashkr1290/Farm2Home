import 'package:intl/intl.dart';

final _money = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 2);
final _money0 = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 0);

/// ₹1,234.50 — whole rupees without decimals.
String money(num v) => v == v.roundToDouble() ? _money0.format(v) : _money.format(v);

String dateText(DateTime? d) => d == null ? '-' : DateFormat('dd MMM yyyy').format(d);
String dateTimeText(DateTime? d) => d == null ? '-' : DateFormat('dd MMM, hh:mm a').format(d);
String timeText(DateTime? d) => d == null ? '-' : DateFormat('hh:mm a').format(d);

/// Days from today until [d]; negative when already past.
int daysLeft(DateTime d) {
  final now = DateTime.now();
  return DateTime(d.year, d.month, d.day).difference(DateTime(now.year, now.month, now.day)).inDays;
}

final mobileRegex = RegExp(r'^[6-9][0-9]{9}$');
final pincodeRegex = RegExp(r'^[0-9]{6}$');

/// "20:00:00" as "08:00 PM".
String clockText(String hms) {
  final p = hms.split(':');
  return timeText(DateTime(2000, 1, 1, int.parse(p[0]), int.parse(p[1])));
}
