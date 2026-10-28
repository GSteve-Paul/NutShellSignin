import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../domain/models.dart';
import '../domain/saved_location.dart';

abstract interface class LocationStore {
  Future<List<SavedLocation>> read();
  Future<void> write(List<SavedLocation> locations);
  Future<String?> readCourseLocation(String userId, Course course);
  Future<void> writeCourseLocation(
    String userId,
    Course course,
    String? locationName,
  );
}

/// Uses a separate key so deleting login credentials preserves saved locations.
class SecureLocationStore implements LocationStore {
  SecureLocationStore({FlutterSecureStorage? storage})
    : _storage =
          storage ??
          const FlutterSecureStorage(
            iOptions: IOSOptions(
              accessibility: KeychainAccessibility.unlocked_this_device,
            ),
            mOptions: MacOsOptions(usesDataProtectionKeychain: false),
          );

  final FlutterSecureStorage _storage;
  static const _key = 'cn.nutshell.signin.locations.v1';
  static const _presetRevision = 1;
  static const _initialLocations = [
    SavedLocation(
      name: '雁栖湖教二楼',
      location: SignLocation(longitude: 116.68434835, latitude: 40.40779912),
    ),
    SavedLocation(
      name: '雁栖湖教一楼',
      location: SignLocation(longitude: 116.68067788, latitude: 40.40903351),
    ),
    SavedLocation(
      name: '雁栖湖教三楼',
      location: SignLocation(longitude: 116.67977646, latitude: 40.40999725),
    ),
    SavedLocation(
      name: '雁栖湖学园一',
      location: SignLocation(longitude: 116.679891, latitude: 40.411363),
    ),
    SavedLocation(
      name: '雁栖湖学园二',
      location: SignLocation(longitude: 116.680112, latitude: 40.410557),
    ),
    SavedLocation(
      name: '雁栖湖学园三',
      location: SignLocation(longitude: 116.684925, latitude: 40.405325),
    ),
    SavedLocation(
      name: '雁栖湖学园四',
      location: SignLocation(longitude: 116.685186, latitude: 40.404138),
    ),
    ..._otherCampusLocations,
  ];
  static const _otherCampusLocations = [
    SavedLocation(
      name: '玉泉路教学楼',
      location: SignLocation(longitude: 116.251616, latitude: 39.908146),
    ),
    SavedLocation(
      name: '玉泉路人文楼',
      location: SignLocation(longitude: 116.249421, latitude: 39.908798),
    ),
    SavedLocation(
      name: '玉泉路礼堂',
      location: SignLocation(longitude: 116.250634, latitude: 39.908867),
    ),
    SavedLocation(
      name: '中关村教学楼',
      location: SignLocation(longitude: 116.330106, latitude: 39.982195),
    ),
  ];

  @override
  Future<List<SavedLocation>> read() async {
    final value = await _storage.read(key: _key);
    if (value == null) {
      // Seed only a new store; an explicitly saved empty list stays empty.
      await write(_initialLocations);
      return _initialLocations;
    }
    final json = jsonDecode(value);
    final legacy = json is List;
    final dynamic rows;
    if (legacy) {
      rows = json;
    } else if (json is Map<String, dynamic> &&
        json['presetRevision'] is int &&
        json['presetRevision'] == _presetRevision) {
      rows = json['locations'];
    } else {
      throw const FormatException('Unsupported saved locations format');
    }
    if (rows is! List || rows.any((item) => item is! Map<String, dynamic>)) {
      throw const FormatException('Invalid saved locations');
    }
    final locations = rows
        .cast<Map<String, dynamic>>()
        .map(SavedLocation.fromJson)
        .toList();
    final names = locations.map((item) => item.name).toSet();
    if (names.length != locations.length) {
      throw const FormatException('Duplicate location names');
    }
    if (legacy) {
      // Add this release's new presets once, preserving edits and empty lists.
      if (locations.isNotEmpty) {
        for (final location in _otherCampusLocations) {
          if (names.add(location.name)) locations.add(location);
        }
      }
      await write(locations);
    }
    return List.unmodifiable(locations);
  }

  @override
  Future<void> write(List<SavedLocation> locations) => _storage.write(
    key: _key,
    // Keep the migration marker and locations together in a single write.
    value: jsonEncode({
      'presetRevision': _presetRevision,
      'locations': locations.map((item) => item.toJson()).toList(),
    }),
  );

  // A timetable UUID identifies one lesson, so use course + teacher across dates.
  String _courseKey(String userId, Course course) {
    final name = course.courseName.trim();
    final identity = name.isEmpty
        ? [userId, 'lesson', course.timeTableId]
        : [userId, 'course', name, course.teacherName.trim()];
    final encoded = base64Url.encode(utf8.encode(jsonEncode(identity)));
    return 'cn.nutshell.signin.course-location.v1.$encoded';
  }

  @override
  Future<String?> readCourseLocation(String userId, Course course) =>
      _storage.read(key: _courseKey(userId, course));

  @override
  Future<void> writeCourseLocation(
    String userId,
    Course course,
    String? locationName,
  ) => locationName == null
      ? _storage.delete(key: _courseKey(userId, course))
      : _storage.write(key: _courseKey(userId, course), value: locationName);
}
