import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nutshell_signin/core/app_exception.dart';
import 'package:nutshell_signin/data/iclass_api.dart';
import 'package:nutshell_signin/domain/models.dart';

import '../fakes.dart';

http.Response response(Object data, {Map<String, String>? headers}) =>
    http.Response(
      jsonEncode(data),
      200,
      headers: {'content-type': 'application/json; charset=utf-8', ...?headers},
    );

void main() {
  test(
    'login encodes form safely and uses exact upstream parameter names',
    () async {
      final api = IclassApi(
        client: MockClient((request) async {
          expect(
            request.url.toString(),
            'https://iclass.ucas.edu.cn:8181/app/user/login.action',
          );
          expect(request.method, 'POST');
          expect(request.followRedirects, isFalse);
          final form = request.bodyFields;
          expect(form['phone'], 'student');
          expect(form['password'], ' a&+=中文 ');
          expect(
            form['verificationUrl'],
            contains(r'username=${0}&password=${1}&lx=${2}'),
          );
          expect(form['userLevel'], '1');
          expect(request.headers['sessionId'], isNotEmpty);
          return response({
            'STATUS': '0',
            'result': {'id': 'uid', 'sessionId': 'sid', 'realName': '测试'},
          });
        }),
      );
      final session = await api.login(
        const Credentials(phone: ' student ', password: ' a&+=中文 '),
      );
      expect(session.id, 'uid');
      expect(session.sessionId, 'sid');
      expect(session.realName, '测试');
    },
  );

  test('does not accept a 200 business failure or missing sessionId', () async {
    for (final payload in [
      {
        'STATUS': '1',
        'result': {'id': 'uid', 'sessionId': 'sid'},
      },
      {
        'STATUS': '0',
        'result': {'id': 'uid'},
      },
      {
        'STATUS': '2',
        'result': {'id': 'uid', 'sessionId': 'sid'},
      },
      {
        'result': {'id': 'uid', 'sessionId': 'sid'},
      },
    ]) {
      final api = IclassApi(client: MockClient((_) async => response(payload)));
      await expectLater(
        api.login(testCredentials),
        throwsA(isA<AppException>()),
      );
    }
  });

  test(
    'uses server time for Beijing course dates and subtracts one second for sign-in',
    () async {
      final localNow = DateTime.utc(2026, 9, 18, 17, 0, 0, 321);
      final requests = <http.Request>[];
      final api = IclassApi(
        now: () => localNow,
        client: MockClient((request) async {
          requests.add(request);
          // Deliberately a different Beijing calendar day than the device.
          const headers = {'date': 'Sat, 19 Sep 2026 17:00:05 GMT'};
          if (request.url.path.endsWith('/user/login.action')) {
            return response({
              'STATUS': '0',
              'result': {
                'id': testSession.id,
                'sessionId': testSession.sessionId,
              },
            }, headers: headers);
          }
          if (request.url.path.contains('get_stu')) {
            expect(request.bodyFields, {
              'id': testSession.id,
              'dateStr': '20260920',
            });
            return response({
              'STATUS': '0',
              'result': <Object>[],
            }, headers: headers);
          }
          return response({'STATUS': '0'}, headers: headers);
        }),
      );
      final session = await api.login(testCredentials);
      await api.getCourses(session);
      await api.signIn(session, testCourse(), testLocation);
      final request = requests.last;
      expect(request.url.queryParameters['timeTableId'], 'test-timetable-uuid');
      expect(
        request.url.queryParameters['timestamp'],
        '${DateTime.utc(2026, 9, 19, 17, 0, 4).millisecondsSinceEpoch}',
      );
      expect(request.bodyFields, {
        'id': testSession.id,
        'longitude': '110.25',
        'latitude': '30.5',
      });
      expect(request.headers['sessionId'], testSession.sessionId);
      expect(request.bodyFields.containsKey('timeTableId'), isFalse);
      await api.getCourses(session);
      expect(api.now, DateTime.utc(2026, 9, 19, 17, 0, 5));
    },
  );

  test('empty course responses return an empty list', () async {
    for (final payload in <Map<String, Object?>>[
      {'STATUS': '0', 'result': <Object>[]},
      {'STATUS': 0, 'result': <Object>[]},
      {'STATUS': '0', 'result': null},
      {'STATUS': 0, 'result': null},
      {'STATUS': '2'},
      {'STATUS': 2},
      {'STATUS': '2', 'result': null},
      {'STATUS': 2, 'result': null},
      {'STATUS': '2', 'result': <Object>[]},
      {'STATUS': 2, 'result': <Object>[]},
    ]) {
      final api = IclassApi(client: MockClient((_) async => response(payload)));
      expect(await api.getCourses(testSession), isEmpty, reason: '$payload');
    }
  });

  test(
    'course errors and contradictory results are not treated as no courses',
    () async {
      for (final payload in <Map<String, Object?>>[
        {'STATUS': '0'},
        {'result': <Object>[]},
        {'STATUS': '1', 'result': <Object>[]},
        {'STATUS': '401', 'result': null},
        {'STATUS': '4001', 'result': null},
        {'STATUS': 'unknown', 'result': <Object>[]},
        {'STATUS': '0', 'result': <String, Object>{}},
        {'STATUS': '2', 'result': <String, Object>{}},
        {'STATUS': '2', 'result': ''},
        {
          'STATUS': '2',
          'result': [
            {'uuid': 'unexpected-course'},
          ],
        },
      ]) {
        final api = IclassApi(
          client: MockClient((_) async => response(payload)),
        );
        await expectLater(
          api.getCourses(testSession),
          throwsA(isA<AppException>()),
          reason: '$payload',
        );
      }
    },
  );

  test(
    'keeps midpoint correction across missing or invalid Date headers',
    () async {
      var clock = DateTime.utc(2026, 9, 18, 17);
      final dates = ['Fri, 18 Sep 2026 17:00:05 GMT', null, 'invalid'];
      final api = IclassApi(
        now: () => clock,
        client: MockClient((_) async {
          clock = clock.add(const Duration(milliseconds: 200));
          final date = dates.removeAt(0);
          return response({
            'STATUS': '2',
          }, headers: date == null ? null : {'date': date});
        }),
      );
      expect(api.now, clock);
      while (dates.isNotEmpty) {
        await api.getCourses(testSession);
        expect(api.now, clock.add(const Duration(milliseconds: 4900)));
      }
    },
  );

  test('sign failures show only the returned status code', () async {
    for (final (status, code) in [
      ('2', '2'),
      (-1, '-1'),
      (null, '未知'),
      ({'detail': 'private'}, '未知'),
    ]) {
      final api = IclassApi(
        client: MockClient(
          (_) async => response({'STATUS': status, 'result': 'private'}),
        ),
      );
      await expectLater(
        api.signIn(testSession, testCourse(), testLocation),
        throwsA(
          isA<AppException>().having(
            (error) => error.message,
            'message',
            '签到未成功（STATUS=$code），请刷新课表确认状态',
          ),
        ),
      );
    }
  });

  test('malformed payloads and HTTP errors are sanitized', () async {
    for (final reply in [
      http.Response('private-payload', 500),
      http.Response('<html>private-payload</html>', 200),
      http.Response('[]', 200),
      response({'STATUS': '0', 'result': 'private-payload'}),
    ]) {
      final api = IclassApi(client: MockClient((_) async => reply));
      await expectLater(
        api.getCourses(testSession),
        throwsA(
          isA<AppException>().having(
            (error) => error.message,
            'message',
            isNot(contains('private-payload')),
          ),
        ),
      );
    }
  });

  test('401 clears session through a typed error', () async {
    final api = IclassApi(
      client: MockClient((_) async => http.Response('', 401)),
    );
    await expectLater(
      api.getCourses(testSession),
      throwsA(
        isA<AppException>().having(
          (error) => error.sessionExpired,
          'sessionExpired',
          isTrue,
        ),
      ),
    );
  });

  test('timeout does not retry a sign-in mutation', () async {
    var calls = 0;
    final pending = Completer<http.Response>();
    final api = IclassApi(
      timeout: const Duration(milliseconds: 5),
      client: MockClient((_) {
        calls++;
        return pending.future;
      }),
    );
    await expectLater(
      api.signIn(testSession, testCourse(), testLocation),
      throwsA(isA<AppException>()),
    );
    expect(calls, 1);
    pending.complete(response({'STATUS': '0'}));
  });
}
