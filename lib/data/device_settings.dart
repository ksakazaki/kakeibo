import 'package:shared_preferences/shared_preferences.dart';

/// The settings of this device.
///
/// Budget data belongs in the sheet, not here.
abstract interface class DeviceSettings {
  /// Loads the name of the person who uses this device, or null if not set.
  Future<String?> loadMyName();

  /// Saves the name of the person who uses this device.
  Future<void> saveMyName(String name);
}

/// [DeviceSettings] that are kept in the platform's preferences.
final class SharedPreferencesDeviceSettings implements DeviceSettings {
  static const _myNameKey = 'my_name';

  final _preferences = SharedPreferencesAsync();

  @override
  Future<String?> loadMyName() => _preferences.getString(_myNameKey);

  @override
  Future<void> saveMyName(String name) =>
      _preferences.setString(_myNameKey, name);
}
