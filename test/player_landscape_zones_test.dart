import 'package:apexduanju/app_state/playback_prefs.dart';
import 'package:apexduanju/data/mock_data.dart';
import 'package:apexduanju/data/repository/mock_repositories.dart';
import 'package:apexduanju/player/player_environment.dart';
import 'package:apexduanju/providers/data_providers.dart';
import 'package:apexduanju/screens/player_screen.dart';
import 'package:apexduanju/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_clock.dart';
import 'support/fake_platform_player.dart';

/// 手机横屏竖滑的「亮度/切集/音量」档：同一根竖轴按起手位置分三段，
/// - 左四分之一上下滑调亮度；
/// - 右四分之一上下滑调音量；
/// - 中间一半上下滑跟手切集（与「上下切集」档同一套手势）。切集最常用，
///   占的地方最大；亮度、音量靠两侧边缘。
/// 默认档仍是左右对半的亮度/音量（player_landscape_adjust_test.dart）。
void main() {
  const MethodChannel screenChannel = MethodChannel('apexduanju/screen');
  late List<FakePlatformPlayer> created;
  late List<double> brightnessSets;
  late double brightness;

  setUp(() {
    created = <FakePlatformPlayer>[];
    brightnessSets = <double>[];
    brightness = 0.5;
    landscapeVerticalGestureNotifier.value =
        LandscapeVerticalGesture.brightnessEpisodeVolume;
    addTearDown(
      () => landscapeVerticalGestureNotifier.value =
          kDefaultLandscapeVerticalGesture,
    );
    SharedPreferences.setMockInitialValues(<String, Object>{});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(screenChannel, (call) async {
          switch (call.method) {
            case 'getBrightness':
              return brightness;
            case 'setBrightness':
              final Map<dynamic, dynamic> args =
                  call.arguments as Map<dynamic, dynamic>;
              brightnessSets.add((args['value'] as num).toDouble());
              return null;
            case 'resetBrightness':
              return null;
            default:
              return null;
          }
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(screenChannel, null),
    );
  });

  Future<void> settle(WidgetTester tester) async {
    for (int i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    await tester.pumpAndSettle();
  }

  Future<void> pumpPlayer(WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          catalogRepositoryProvider.overrideWithValue(MockCatalogRepository()),
          playbackRepositoryProvider.overrideWithValue(
            MockPlaybackRepository(),
          ),
          rankRepositoryProvider.overrideWithValue(MockRankRepository()),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: PlayerScreen(
            drama: mockHero,
            environment: PlayerEnvironment(
              now: FakeClock().now,
              platformPlayerFactory: () {
                final FakePlatformPlayer player = FakePlatformPlayer();
                created.add(player);
                return player;
              },
            ),
          ),
        ),
      ),
    );
    await settle(tester);
  }

  /// 从 [start] 分步竖滑 [dy]（单次大跳会被识别器当作越界抖动）。
  Future<void> verticalDrag(
    WidgetTester tester,
    Offset start,
    double dy,
  ) async {
    final TestGesture gesture = await tester.startGesture(start);
    const int steps = 10;
    for (int i = 0; i < steps; i++) {
      await gesture.moveBy(Offset(0, dy / steps));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await tester.pump();
  }

  int openCount() =>
      created.single.calls.where((String c) => c.startsWith('open:')).length;

  List<double> playerVolumes() => created.single.calls
      .where((String c) => c.startsWith('volume:'))
      .map((String c) => double.parse(c.substring('volume:'.length)))
      .toList();

  testWidgets('左四分之一上滑调高亮度，不切集', (WidgetTester tester) async {
    await pumpPlayer(tester);
    final int volumeCalls = playerVolumes().length;

    await verticalDrag(tester, const Offset(120, 200), -300);
    await tester.pump(const Duration(milliseconds: 100));

    expect(brightnessSets, isNotEmpty);
    expect(brightnessSets.last, closeTo(1.0, 0.001));
    expect(find.text('亮度'), findsOneWidget);
    await settle(tester);
    expect(openCount(), 1);
    expect(playerVolumes().length, volumeCalls);
  });

  testWidgets('右四分之一下滑调低音量，不切集', (WidgetTester tester) async {
    await pumpPlayer(tester);

    await verticalDrag(tester, const Offset(680, 200), 200);
    await tester.pump(const Duration(milliseconds: 100));

    expect(playerVolumes().last, closeTo(55, 5));
    expect(find.text('音量'), findsWidgets);
    await settle(tester);
    expect(openCount(), 1);
    expect(brightnessSets, isEmpty);
  });

  testWidgets('中间上滑切到下一集、下滑切回上一集，不动亮度和音量', (WidgetTester tester) async {
    await pumpPlayer(tester);
    expect(openCount(), 1);

    await verticalDrag(tester, const Offset(400, 350), -300);
    await settle(tester);
    expect(openCount(), 2, reason: '中间上滑应切到下一集');

    await verticalDrag(tester, const Offset(400, 50), 300);
    await settle(tester);
    expect(openCount(), 3, reason: '中间下滑应切回上一集');

    expect(brightnessSets, isEmpty);
    expect(playerVolumes().where((double v) => v != 100), isEmpty);
    expect(find.text('亮度'), findsNothing);
  });

  testWidgets('中间小幅滑动回弹，不切集', (WidgetTester tester) async {
    await pumpPlayer(tester);

    await verticalDrag(tester, const Offset(400, 200), -60);
    await settle(tester);
    expect(openCount(), 1);
    expect(brightnessSets, isEmpty);
  });

  testWidgets('分界在四分之一处：左段尽头仍是亮度，右段起点已是音量', (WidgetTester tester) async {
    await pumpPlayer(tester);

    // 800 宽：分界在 200 与 600。
    await verticalDrag(tester, const Offset(190, 200), -100);
    await settle(tester);
    expect(brightnessSets, isNotEmpty);
    expect(openCount(), 1);

    await verticalDrag(tester, const Offset(610, 200), 100);
    await settle(tester);
    expect(playerVolumes().last, lessThan(100));
    expect(openCount(), 1);
  });

  testWidgets('中间占一半：离两侧四分之一线不远处起手也是切集', (WidgetTester tester) async {
    await pumpPlayer(tester);

    await verticalDrag(tester, const Offset(215, 350), -300);
    await settle(tester);
    expect(openCount(), 2, reason: '左起四分之一线内侧上滑应切到下一集');

    await verticalDrag(tester, const Offset(585, 50), 300);
    await settle(tester);
    expect(openCount(), 3, reason: '右起四分之一线内侧下滑应切回上一集');

    expect(brightnessSets, isEmpty);
    expect(playerVolumes().where((double v) => v != 100), isEmpty);
  });

  testWidgets('锁定后三段都不响应', (WidgetTester tester) async {
    await pumpPlayer(tester);

    await tester.tap(find.byTooltip('锁定控制层'));
    await tester.pump(const Duration(milliseconds: 400));
    await verticalDrag(tester, const Offset(120, 200), -200);
    await verticalDrag(tester, const Offset(400, 350), -300);
    await settle(tester);

    expect(brightnessSets, isEmpty);
    expect(openCount(), 1);
  });

  testWidgets('默认档不受影响：中间起手仍按左右对半调亮度，不切集', (WidgetTester tester) async {
    landscapeVerticalGestureNotifier.value = kDefaultLandscapeVerticalGesture;
    await pumpPlayer(tester);

    await verticalDrag(tester, const Offset(380, 350), -300);
    await settle(tester);

    expect(brightnessSets, isNotEmpty);
    expect(openCount(), 1);
  });

  group('三段分区纯函数', () {
    test('左四分之一亮度、中间一半切集、右四分之一音量', () {
      expect(landscapeGestureZone(0, 800), LandscapeGestureZone.brightness);
      expect(landscapeGestureZone(199, 800), LandscapeGestureZone.brightness);
      expect(landscapeGestureZone(200, 800), LandscapeGestureZone.episode);
      expect(landscapeGestureZone(400, 800), LandscapeGestureZone.episode);
      expect(landscapeGestureZone(599, 800), LandscapeGestureZone.episode);
      expect(landscapeGestureZone(600, 800), LandscapeGestureZone.volume);
      expect(landscapeGestureZone(799, 800), LandscapeGestureZone.volume);
    });

    test('宽度未知时归亮度侧，与两段分区一致', () {
      expect(landscapeGestureZone(100, 0), LandscapeGestureZone.brightness);
    });
  });

  group('偏好', () {
    test('三档都在可选项里，默认仍是亮度/音量', () {
      expect(kLandscapeVerticalGestureOptions, <LandscapeVerticalGesture>[
        LandscapeVerticalGesture.brightnessVolume,
        LandscapeVerticalGesture.brightnessEpisodeVolume,
        LandscapeVerticalGesture.swipeEpisode,
      ]);
      expect(
        kDefaultLandscapeVerticalGesture,
        LandscapeVerticalGesture.brightnessVolume,
      );
      expect(
        LandscapeVerticalGesture.brightnessEpisodeVolume.label,
        '亮度/切集/音量',
      );
    });

    test('按名字存取能还原，认不出的名字回到默认', () {
      expect(
        landscapeVerticalGestureFromName('brightnessEpisodeVolume'),
        LandscapeVerticalGesture.brightnessEpisodeVolume,
      );
      expect(
        landscapeVerticalGestureFromName('nope'),
        kDefaultLandscapeVerticalGesture,
      );
    });
  });
}
