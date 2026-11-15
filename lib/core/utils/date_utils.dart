import 'package:intl/intl.dart';

final DateFormat dateTimeFormat = DateFormat('HH:mm dd/MM/yyyy');
final DateFormat dateFormat = DateFormat('dd/MM/yyyy');
final DateFormat shortDateFormat = DateFormat('dd/MM');

DateTime startOfDay(DateTime d) => DateTime(d.year, d.month, d.day);

bool isSameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;
