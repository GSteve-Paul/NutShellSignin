import 'package:flutter/foundation.dart';

import '../data/location_store.dart';
import '../domain/models.dart';
import '../domain/saved_location.dart';

class LocationsController extends ChangeNotifier {
  LocationsController({required this._store});
  final LocationStore _store;
  List<SavedLocation> _locations = const [];
  bool _busy = false;
  bool _loaded = false;
  bool _disposed = false;
  String? _error;
  String? _rememberedName;
  String? _selectionError;
  bool _remembering = false;

  List<SavedLocation> get locations => _locations;
  bool get busy => _busy;
  bool get loaded => _loaded;
  String? get error => _error;
  String? get rememberedName => _rememberedName;
  String? get selectionError => _selectionError;
  bool get remembering => _remembering;

  Future<void> load() => _load();

  Future<void> loadForCourse(String userId, Course course) =>
      _load(userId: userId, course: course);

  Future<void> _load({String? userId, Course? course}) async {
    if (_busy) return;
    _busy = true;
    _error = null;
    _rememberedName = null;
    _selectionError = null;
    _emit();
    try {
      _locations = List.unmodifiable(await _store.read());
      _loaded = true;
      if (userId != null && course != null) {
        try {
          final name = await _store.readCourseLocation(userId, course);
          if (_locations.any((item) => item.name == name)) {
            _rememberedName = name;
          }
        } catch (_) {
          _selectionError = '无法读取这门课程上次选择的地点，请重新选择或手动填写。';
        }
      }
    } catch (_) {
      _loaded = false;
      _error = '无法读取已保存地点，请解锁系统安全存储后重试。仍可手动输入坐标签到。';
    } finally {
      _busy = false;
      _emit();
    }
  }

  Future<bool> rememberForCourse(
    String userId,
    Course course,
    String? name,
  ) async {
    if (_busy || !_loaded) return false;
    if (name != null && !_locations.any((item) => item.name == name)) {
      return false;
    }
    _busy = true;
    _remembering = true;
    _selectionError = null;
    _emit();
    try {
      await _store.writeCourseLocation(userId, course, name);
      _rememberedName = name;
      return true;
    } catch (_) {
      _selectionError = '本次地点选择未能记住，仍可签到，下次请重新选择。';
      return false;
    } finally {
      _busy = false;
      _remembering = false;
      _emit();
    }
  }

  Future<bool> save(
    String name,
    SignLocation location, {
    String? replacingName,
  }) async {
    if (_busy || !_loaded) return false;
    name = name.trim();
    if (name.isEmpty || name.length > 40 || !location.isValid) {
      _error = '请输入 1～40 个字符的地点名称及有效经纬度';
      _emit();
      return false;
    }
    if (_locations.any(
      (item) => item.name == name && item.name != replacingName,
    )) {
      _error = '已有同名地点，请使用其他名称';
      _emit();
      return false;
    }
    final next = _locations.toList();
    final index = next.indexWhere((item) => item.name == replacingName);
    final saved = SavedLocation(name: name, location: location);
    if (replacingName != null && index < 0) return false;
    if (index < 0) {
      next.add(saved);
    } else {
      next[index] = saved;
    }
    return _persist(next, '地点未能保存，请检查系统安全存储后重试');
  }

  Future<bool> delete(String name) async {
    if (_busy || !_loaded) return false;
    return _persist(
      _locations.where((item) => item.name != name).toList(),
      '地点未能删除，请检查系统安全存储后重试',
    );
  }

  Future<bool> _persist(List<SavedLocation> next, String failureMessage) async {
    _busy = true;
    _error = null;
    _emit();
    try {
      await _store.write(next);
      _locations = List.unmodifiable(next);
      return true;
    } catch (_) {
      _error = failureMessage;
      return false;
    } finally {
      _busy = false;
      _emit();
    }
  }

  void _emit() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
