import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nutshell_signin/data/credential_store.dart';
import 'package:nutshell_signin/data/location_store.dart';
import 'package:nutshell_signin/domain/models.dart';
import 'package:nutshell_signin/domain/saved_location.dart';

import '../fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  test(
    'course selection survives recreation and follows later lessons',
    () async {
      final store = SecureLocationStore();
      await store.writeCourseLocation(testSession.id, testCourse(), '教一楼');
      await SecureCredentialStore().clear();
      final laterLesson = testCourse(
        timeTableId: 'next-lesson',
        courseName: ' 测试课程 ',
        teacherName: ' 测试教师 ',
        classroomName: '另一个教室',
        beginTime: testNow.add(const Duration(days: 7)),
      );
      expect(
        await SecureLocationStore().readCourseLocation(
          testSession.id,
          laterLesson,
        ),
        '教一楼',
      );
    },
  );

  test(
    'course selections are isolated by account, course and teacher',
    () async {
      final store = SecureLocationStore();
      final courses = [
        testCourse(),
        testCourse(courseName: '另一门课'),
        testCourse(teacherName: '另一位教师'),
      ];
      for (var i = 0; i < courses.length; i++) {
        expect(
          await store.readCourseLocation(testSession.id, courses[i]),
          isNull,
        );
        await store.writeCourseLocation(testSession.id, courses[i], '地点$i');
      }
      expect(
        await store.readCourseLocation('another-user', courses.first),
        isNull,
      );
      await store.writeCourseLocation('another-user', courses.first, '另一账号的地点');
      for (var i = 0; i < courses.length; i++) {
        expect(
          await store.readCourseLocation(testSession.id, courses[i]),
          '地点$i',
        );
      }
      expect(
        await store.readCourseLocation('another-user', courses.first),
        '另一账号的地点',
      );
    },
  );

  test(
    'changing and clearing a selection preserves other saved data',
    () async {
      final store = SecureLocationStore();
      final otherCourse = testCourse(courseName: '另一门课');
      await store.write([
        const SavedLocation(name: '教室', location: testLocation),
      ]);
      await store.writeCourseLocation(testSession.id, testCourse(), '教一楼');
      await store.writeCourseLocation(testSession.id, otherCourse, '教二楼');
      await store.writeCourseLocation(testSession.id, testCourse(), '教三楼');
      expect(
        await store.readCourseLocation(testSession.id, testCourse()),
        '教三楼',
      );
      await store.writeCourseLocation(testSession.id, testCourse(), null);
      expect(
        await store.readCourseLocation(testSession.id, testCourse()),
        isNull,
      );
      expect(
        await store.readCourseLocation(testSession.id, otherCourse),
        '教二楼',
      );
      expect((await store.read()).single.name, '教室');
    },
  );

  test('unnamed courses do not share selections between lesson IDs', () async {
    final store = SecureLocationStore();
    await store.writeCourseLocation(
      testSession.id,
      testCourse(courseName: ''),
      '教一楼',
    );
    expect(
      await store.readCourseLocation(
        testSession.id,
        testCourse(courseName: '', timeTableId: 'other-lesson'),
      ),
      isNull,
    );
  });

  test(
    'locations survive adapter recreation and clearing login credentials',
    () async {
      final store = SecureLocationStore();
      final initial = await store.read();
      expect(initial.map((item) => item.toJson()), [
        {'name': '雁栖湖教二楼', 'longitude': 116.68434835, 'latitude': 40.40779912},
        {'name': '雁栖湖教一楼', 'longitude': 116.68067788, 'latitude': 40.40903351},
        {'name': '雁栖湖教三楼', 'longitude': 116.67977646, 'latitude': 40.40999725},
        {'name': '雁栖湖学园一', 'longitude': 116.679891, 'latitude': 40.411363},
        {'name': '雁栖湖学园二', 'longitude': 116.680112, 'latitude': 40.410557},
        {'name': '雁栖湖学园三', 'longitude': 116.684925, 'latitude': 40.405325},
        {'name': '雁栖湖学园四', 'longitude': 116.685186, 'latitude': 40.404138},
        {'name': '玉泉路教学楼', 'longitude': 116.251616, 'latitude': 39.908146},
        {'name': '玉泉路人文楼', 'longitude': 116.249421, 'latitude': 39.908798},
        {'name': '玉泉路礼堂', 'longitude': 116.250634, 'latitude': 39.908867},
        {'name': '中关村教学楼', 'longitude': 116.330106, 'latitude': 39.982195},
      ]);
      expect(
        (await const FlutterSecureStorage().readAll()).values,
        hasLength(1),
      );
      expect(
        (await SecureLocationStore().read()).map((item) => item.toJson()),
        initial.map((item) => item.toJson()),
      );
      await store.write([
        const SavedLocation(name: '教室', location: testLocation),
      ]);
      final credentials = SecureCredentialStore();
      await credentials.save(
        const Credentials(phone: 'student', password: 'test'),
      );
      await credentials.clear();
      final restored = await SecureLocationStore().read();
      expect(restored.single.name, '教室');
      expect(restored.single.location.latitude, testLocation.latitude);
    },
  );

  test('deleted initial locations stay deleted after reopening', () async {
    final store = SecureLocationStore();
    final initial = await store.read();
    await store.write(initial.skip(1).toList());
    expect((await SecureLocationStore().read()).map((item) => item.name), [
      '雁栖湖教一楼',
      '雁栖湖教三楼',
      '雁栖湖学园一',
      '雁栖湖学园二',
      '雁栖湖学园三',
      '雁栖湖学园四',
      '玉泉路教学楼',
      '玉泉路人文楼',
      '玉泉路礼堂',
      '中关村教学楼',
    ]);
    await store.write([]);
    expect(await SecureLocationStore().read(), isEmpty);
  });

  test(
    'legacy locations gain new presets once without replacing edits',
    () async {
      const original = [
        SavedLocation(name: '雁栖湖教一楼', location: testLocation),
        SavedLocation(name: '自定义地点', location: testLocation),
        SavedLocation(name: '玉泉路教学楼', location: testLocation),
      ];
      await const FlutterSecureStorage().write(
        key: 'cn.nutshell.signin.locations.v1',
        value: jsonEncode(original.map((item) => item.toJson()).toList()),
      );

      final store = SecureLocationStore();
      final migrated = await store.read();
      expect(
        migrated.take(original.length).map((item) => item.toJson()),
        original.map((item) => item.toJson()),
      );
      expect(migrated.map((item) => item.name), [
        '雁栖湖教一楼',
        '自定义地点',
        '玉泉路教学楼',
        '玉泉路人文楼',
        '玉泉路礼堂',
        '中关村教学楼',
      ]);
      expect(
        (await SecureLocationStore().read()).map((item) => item.toJson()),
        migrated.map((item) => item.toJson()),
      );

      await store.write(
        migrated.where((item) => item.name != '中关村教学楼').toList(),
      );
      expect(
        (await SecureLocationStore().read()).map((item) => item.name),
        isNot(contains('中关村教学楼')),
      );
    },
  );

  test(
    'an explicitly emptied legacy list stays empty after migration',
    () async {
      await const FlutterSecureStorage().write(
        key: 'cn.nutshell.signin.locations.v1',
        value: '[]',
      );
      expect(await SecureLocationStore().read(), isEmpty);
      expect(await SecureLocationStore().read(), isEmpty);
    },
  );

  test(
    'unknown stored revisions are rejected without overwriting data',
    () async {
      const storage = FlutterSecureStorage();
      const key = 'cn.nutshell.signin.locations.v1';
      const unsupported = '{"presetRevision":99,"locations":[]}';
      await storage.write(key: key, value: unsupported);
      await expectLater(SecureLocationStore().read(), throwsFormatException);
      expect(await storage.read(key: key), unsupported);
    },
  );

  test(
    'invalid stored coordinates are rejected without overwriting data',
    () async {
      const storage = FlutterSecureStorage();
      final store = SecureLocationStore(storage: storage);
      await store.write([
        const SavedLocation(name: '教室', location: testLocation),
      ]);
      final key = (await storage.readAll()).keys.single;
      const invalid = '[{"name":"教室","longitude":181,"latitude":30}]';
      await storage.write(key: key, value: invalid);
      await expectLater(store.read(), throwsFormatException);
      expect(await storage.read(key: key), invalid);
    },
  );
}
