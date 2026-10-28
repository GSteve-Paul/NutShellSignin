import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nutshell_signin/domain/models.dart';
import 'package:nutshell_signin/domain/saved_location.dart';
import 'package:nutshell_signin/presentation/widgets/sign_dialog.dart';

import '../fakes.dart';

const _locations = [
  SavedLocation(name: '教一楼', location: testLocation),
  SavedLocation(
    name: '教二楼',
    location: SignLocation(longitude: 116.68, latitude: 40.40),
  ),
];

Widget _host({
  required FakeLocationStore store,
  Course Function()? course,
  ValueChanged<SignLocation?>? onSubmitted,
}) => MaterialApp(
  home: Scaffold(
    body: Builder(
      builder: (context) => TextButton(
        onPressed: () async {
          final result = await showSignDialog(
            context,
            course?.call() ?? testCourse(),
            store: store,
            userId: testSession.id,
          );
          onSubmitted?.call(result);
        },
        child: const Text('打开'),
      ),
    ),
  ),
);

Future<void> _open(WidgetTester tester) async {
  await tester.tap(find.text('打开'));
  await tester.pumpAndSettle();
}

Future<void> _cancel(WidgetTester tester) async {
  await tester.tap(find.text('取消'));
  await tester.pumpAndSettle();
}

Future<void> _select(WidgetTester tester, String name) async {
  await tester.tap(find.byKey(const Key('saved-location')));
  await tester.pumpAndSettle();
  await tester.tap(find.text(name).last);
  await tester.pumpAndSettle();
}

String _coordinate(WidgetTester tester, String name) =>
    tester.widget<TextFormField>(find.byKey(Key(name))).controller!.text;

String? _selection(WidgetTester tester) => tester
    .widget<DropdownButton<String>>(find.byKey(const Key('saved-location')))
    .value;

void main() {
  testWidgets('a newly saved location is restored even after cancelling', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = FakeLocationStore();
    SignLocation? submitted;
    await tester.pumpWidget(
      _host(store: store, onSubmitted: (value) => submitted = value),
    );
    await _open(tester);
    expect(_coordinate(tester, 'longitude'), isEmpty);
    expect(_coordinate(tester, 'latitude'), isEmpty);
    await tester.enterText(find.byKey(const Key('longitude')), '110.25');
    await tester.enterText(find.byKey(const Key('latitude')), '30.5');
    await tester.enterText(find.byKey(const Key('location-name')), '教一楼 107');
    await tester.ensureVisible(find.text('保存地点'));
    await tester.tap(find.text('保存地点'));
    await tester.pumpAndSettle();
    expect(store.saved.single.name, '教一楼 107');
    await _cancel(tester);
    await _open(tester);
    expect(_selection(tester), '教一楼 107');
    expect(_coordinate(tester, 'longitude'), '110.25');
    expect(_coordinate(tester, 'latitude'), '30.5');
    await tester.tap(find.text('提交签到'));
    await tester.pumpAndSettle();
    expect(submitted?.longitude, 110.25);
    expect(submitted?.latitude, 30.5);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'each course restores its choice and the latest saved coordinates',
    (tester) async {
      final store = FakeLocationStore()..saved = List.of(_locations);
      var course = testCourse();
      await tester.pumpWidget(_host(store: store, course: () => course));
      await _open(tester);
      expect(_selection(tester), isNull);
      await _select(tester, '教一楼');
      await _cancel(tester);

      course = testCourse(courseName: '另一门课程');
      await _open(tester);
      expect(_selection(tester), isNull);
      expect(_coordinate(tester, 'longitude'), isEmpty);
      await _select(tester, '教二楼');
      await _cancel(tester);

      await store.write([
        const SavedLocation(
          name: '教一楼',
          location: SignLocation(longitude: 111.25, latitude: 31.5),
        ),
        _locations.last,
      ]);
      course = testCourse(
        timeTableId: 'next-lesson',
        beginTime: testNow.add(const Duration(days: 7)),
      );
      await _open(tester);
      expect(_selection(tester), '教一楼');
      expect(_coordinate(tester, 'longitude'), '111.25');
      expect(_coordinate(tester, 'latitude'), '31.5');
      await _cancel(tester);

      course = testCourse(courseName: '另一门课程');
      await _open(tester);
      expect(_selection(tester), '教二楼');
      expect(_coordinate(tester, 'longitude'), '116.68');
      expect(_coordinate(tester, 'latitude'), '40.4');
    },
  );

  testWidgets('a deleted location leaves the next dialog empty', (
    tester,
  ) async {
    final store = FakeLocationStore()..saved = List.of(_locations);
    await tester.pumpWidget(_host(store: store));
    await _open(tester);
    await _select(tester, '教一楼');
    await _cancel(tester);
    await store.write([_locations.last]);
    await _open(tester);
    expect(_selection(tester), isNull);
    expect(_coordinate(tester, 'longitude'), isEmpty);
    expect(_coordinate(tester, 'latitude'), isEmpty);
    expect(tester.takeException(), isNull);
  });

  for (final failRead in [true, false]) {
    testWidgets(
      'selection ${failRead ? 'read' : 'write'} failure still permits sign-in',
      (tester) async {
        final store = FakeLocationStore()
          ..saved = List.of(_locations)
          ..failSelectionRead = failRead
          ..failSelectionWrite = !failRead;
        SignLocation? submitted;
        await tester.pumpWidget(
          _host(store: store, onSubmitted: (value) => submitted = value),
        );
        await _open(tester);
        if (failRead) {
          expect(find.textContaining('无法读取这门课程上次选择的地点'), findsOneWidget);
        }
        await _select(tester, '教一楼');
        if (!failRead) {
          expect(find.textContaining('本次地点选择未能记住'), findsOneWidget);
        }
        await tester.tap(find.text('提交签到'));
        await tester.pumpAndSettle();
        expect(submitted?.longitude, testLocation.longitude);
        expect(submitted?.latitude, testLocation.latitude);
      },
    );
  }

  testWidgets('dialog waits for the selection to persist before closing', (
    tester,
  ) async {
    final gate = Completer<void>();
    final store = FakeLocationStore()
      ..saved = List.of(_locations)
      ..selectionWriteGate = gate;
    await tester.pumpWidget(_host(store: store));
    await _open(tester);
    await tester.tap(find.byKey(const Key('saved-location')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('教一楼').last);
    await tester.pump(const Duration(seconds: 1));
    expect(
      tester
          .widget<TextButton>(find.widgetWithText(TextButton, '取消'))
          .onPressed,
      isNull,
    );
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, '提交签到'))
          .onPressed,
      isNull,
    );
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.text('确认签到'), findsOneWidget);
    gate.complete();
    await tester.pumpAndSettle();
    await _cancel(tester);
    await _open(tester);
    expect(_selection(tester), '教一楼');
  });

  testWidgets('storage failure still permits manual sign-in without a name', (
    tester,
  ) async {
    SignLocation? submitted;
    final store = FakeLocationStore()..failRead = true;
    await tester.pumpWidget(
      _host(store: store, onSubmitted: (value) => submitted = value),
    );
    await _open(tester);
    expect(find.text('重新加载地点'), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('longitude')),
      testLocation.longitude.toString(),
    );
    await tester.enterText(
      find.byKey(const Key('latitude')),
      testLocation.latitude.toString(),
    );
    await tester.tap(find.text('提交签到'));
    await tester.pumpAndSettle();
    expect(submitted?.longitude, testLocation.longitude);
    expect(store.writes, 0);
  });
}
