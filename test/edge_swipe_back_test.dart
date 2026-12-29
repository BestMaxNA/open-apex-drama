import 'package:apexduanju/widgets/edge_swipe_back.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late int backs;
  late int scrubs;
  late int taps;
  late int verticals;

  setUp(() {
    backs = 0;
    scrubs = 0;
    taps = 0;
    verticals = 0;
  });

  Future<void> pump(
    WidgetTester tester, {
    bool enabled = true,
    EdgeInsets padding = EdgeInsets.zero,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(951, 669);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (BuildContext context) => MediaQuery(
            data: MediaQuery.of(context).copyWith(padding: padding),
            child: EdgeSwipeBack(
              enabled: enabled,
              onBack: () => backs++,
              // 底下是一块同样认横滑的区域，相当于播放页的拖动调进度。
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => taps++,
                onHorizontalDragStart: (_) => scrubs++,
                onHorizontalDragUpdate: (_) {},
                onVerticalDragStart: (_) => verticals++,
                onVerticalDragUpdate: (_) {},
                child: const SizedBox.expand(),
              ),
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('从左边缘向右滑：返回，底下的横滑不触发', (WidgetTester tester) async {
    await pump(tester);
    await tester.dragFrom(const Offset(6, 300), const Offset(140, 0));
    await tester.pump();
    expect(backs, 1);
    expect(scrubs, 0);
  });

  testWidgets('离开边缘起手的横滑归底下，不返回', (WidgetTester tester) async {
    await pump(tester);
    await tester.dragFrom(const Offset(60, 300), const Offset(140, 0));
    await tester.pump();
    expect(backs, 0);
    expect(scrubs, 1);
  });

  testWidgets('边缘起手但只挪了一点：不返回', (WidgetTester tester) async {
    await pump(tester);
    await tester.timedDragFrom(
      const Offset(6, 300),
      const Offset(40, 0),
      const Duration(seconds: 1),
    );
    await tester.pump();
    expect(backs, 0);
    expect(scrubs, 0, reason: '边缘起手的横滑不落到底下去调进度');
  });

  testWidgets('边缘起手滑出去又滑回来：不返回', (WidgetTester tester) async {
    await pump(tester);
    final TestGesture gesture = await tester.startGesture(const Offset(6, 300));
    for (int i = 0; i < 12; i++) {
      await gesture.moveBy(const Offset(10, 0));
      await tester.pump(const Duration(milliseconds: 40));
    }
    for (int i = 0; i < 11; i++) {
      await gesture.moveBy(const Offset(-10, 0));
      await tester.pump(const Duration(milliseconds: 40));
    }
    await tester.pump(const Duration(milliseconds: 400));
    await gesture.up();
    await tester.pump();
    expect(backs, 0);
  });

  testWidgets('边缘上的点按与竖滑照常落到底下', (WidgetTester tester) async {
    await pump(tester);
    await tester.tapAt(const Offset(6, 300));
    await tester.pump();
    expect(taps, 1);
    await tester.dragFrom(const Offset(6, 300), const Offset(0, 140));
    await tester.pump();
    expect(verticals, 1);
    expect(backs, 0);
  });

  testWidgets('关掉时边缘横滑归底下', (WidgetTester tester) async {
    await pump(tester, enabled: false);
    await tester.dragFrom(const Offset(6, 300), const Offset(140, 0));
    await tester.pump();
    expect(backs, 0);
    expect(scrubs, 1);
  });

  testWidgets('左侧有安全区（竖栏在左）时，边缘区域跟着加宽', (WidgetTester tester) async {
    await pump(tester, padding: const EdgeInsets.only(left: 84));
    await tester.dragFrom(const Offset(70, 300), const Offset(140, 0));
    await tester.pump();
    expect(backs, 1);
    await tester.dragFrom(const Offset(100, 300), const Offset(140, 0));
    await tester.pump();
    expect(backs, 1);
    expect(scrubs, 1);
  });
}
