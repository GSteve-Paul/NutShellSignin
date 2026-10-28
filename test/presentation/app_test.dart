import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nutshell_signin/app.dart';
import 'package:nutshell_signin/application/signin_controller.dart';
import 'package:nutshell_signin/data/iclass_api.dart';
import 'package:nutshell_signin/presentation/widgets/status_message.dart';

import '../fakes.dart';

void main() {
  for (final courseResponse in <Map<String, Object?>>[
    {'STATUS': '0', 'result': <Object>[]},
    {'STATUS': '0', 'result': null},
    {'STATUS': '2', 'result': null},
    {'STATUS': '2'},
  ]) {
    testWidgets('a day without courses shows no error: $courseResponse', (
      tester,
    ) async {
      var courseRequests = 0;
      final client = MockClient((request) async {
        final isLogin = request.url.path.endsWith('/user/login.action');
        if (!isLogin) courseRequests++;
        return http.Response(
          jsonEncode(
            isLogin
                ? {
                    'STATUS': '0',
                    'result': {
                      'id': testSession.id,
                      'sessionId': testSession.sessionId,
                      'realName': testSession.realName,
                    },
                  }
                : courseResponse,
          ),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });
      final controller = SigninController(
        gateway: IclassApi(client: client, now: () => testNow),
        locationStore: FakeLocationStore(),
        store: FakeStore()..saved = testCredentials,
      );
      addTearDown(client.close);
      addTearDown(controller.dispose);
      await controller.initialize();
      await tester.pumpWidget(NutShellApp(controller: controller));
      await tester.tap(find.byKey(const Key('login')));
      await tester.pumpAndSettle();

      expect(find.text('今天暂无课程'), findsOneWidget);
      expect(find.byType(StatusMessage), findsNothing);
      expect(controller.session, isNotNull);
      expect(controller.updatedAt, testNow);
      expect(courseRequests, 1);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('prefills saved credentials and requires an explicit login tap', (
    tester,
  ) async {
    final gateway = FakeGateway();
    final controller = SigninController(
      gateway: gateway,
      locationStore: FakeLocationStore(),
      store: FakeStore()..saved = testCredentials,
    );
    await controller.initialize();
    await tester.pumpWidget(NutShellApp(controller: controller));
    expect(find.text('test-student'), findsOneWidget);
    final password = tester.widget<TextFormField>(
      find.byKey(const Key('password')),
    );
    expect(password.controller!.text, 'test-password');
    expect(gateway.loginCount, 0);
    await tester.tap(find.byKey(const Key('login')));
    await tester.pumpAndSettle();
    expect(find.text('今日课程'), findsOneWidget);
    expect(find.text('测试课程'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });

  testWidgets(
    'phone-sized screen supports login, confirmation and verified sign-in',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final gateway = FakeGateway();
      final controller = SigninController(
        gateway: gateway,
        locationStore: FakeLocationStore(),
        store: FakeStore(),
      );
      await controller.initialize();
      await tester.pumpWidget(NutShellApp(controller: controller));
      await tester.enterText(find.byKey(const Key('phone')), 'student');
      await tester.enterText(find.byKey(const Key('password')), 'password');
      await tester.ensureVisible(find.byKey(const Key('login')));
      await tester.tap(find.byKey(const Key('login')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('签到'));
      await tester.pumpAndSettle();
      expect(find.text('确认签到'), findsOneWidget);
      for (final key in ['longitude', 'latitude']) {
        expect(
          tester.widget<TextFormField>(find.byKey(Key(key))).controller!.text,
          isEmpty,
        );
      }
      await tester.tap(find.text('提交签到'));
      await tester.pumpAndSettle();
      expect(find.text('确认签到'), findsOneWidget);
      expect(gateway.signCount, 0);
      await tester.enterText(find.byKey(const Key('longitude')), '110.25');
      await tester.enterText(find.byKey(const Key('latitude')), '30.5');
      await tester.tap(find.text('提交签到'));
      await tester.pumpAndSettle();
      expect(find.text('签到成功，课表已确认。'), findsOneWidget);
      expect(find.text('已签到'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    },
  );
}
