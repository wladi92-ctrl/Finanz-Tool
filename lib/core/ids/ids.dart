import 'package:uuid/uuid.dart';

const Uuid _uuid = Uuid();

/// Neue UUID v4 als ID.
String newId() => _uuid.v4();

/// Zeitquelle, in Tests austauschbar.
typedef Clock = DateTime Function();

DateTime systemClock() => DateTime.now();
