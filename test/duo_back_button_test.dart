import 'dart:ui' show DisplayFeature;

import 'package:apexduanju/data/mock_data.dart';
import 'package:apexduanju/data/repository/mock_repositories.dart';
import 'package:apexduanju/providers/data_providers.dart';
import 'package:apexduanju/screens/drama_detail_screen.dart';
import 'package:apexduanju/theme/app_theme.dart';
import 'package:apexduanju/widgets/app_icon_button.dart';
import 'package:apexduanju/widgets/page_header.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:foldable/foldable.dart';

/// 带圆面的返回键只给 iPhone Duo；其它设备仍是原来的裸箭头。
///
/// 播放页的那一枚在 duo_player_test.dart 里测。

/// 折痕插件在 iPhone Duo 上的报告：设备有铰链，此刻展平。
const FoldableData _duoFlat = FoldableData(
  capabilities: FoldableCapabilities(
    supportLevel: FoldableSupportLevel.available,
    isFoldable: true,
    hingeApiPresent: true,
    regionApiPresent: true,
    angleUnitVerified: false,
    strategy: 'test',
  ),
  status: HingeStatus.fullyOpen,
  angleDegrees: 180,
  regions: <ReservedRegion>[],
  displayFeatures: <DisplayFeature>[],
);

typedef _Device = ({
  String name,
  TargetPlatform platform,
  Size size,
  FakeViewPadding insets,
  FoldableData? fold,
});

/// 内屏竖向没有竖栏，返回键在页头里；是不是 Duo 靠折痕插件的报告认。
const _Device _duoInnerPortrait = (
  name: 'iPhone Duo 内屏竖向',
  platform: TargetPlatform.iOS,
  size: Size(669, 951),
  insets: FakeViewPadding(top: 82, bottom: 34),
  fold: _duoFlat,
);

const List<_Device> _others = <_Device>[
  (
    name: '安卓手机竖屏',
    platform: TargetPlatform.android,
    size: Size(400, 800),
    insets: FakeViewPadding(top: 24),
    fold: null,
  ),
  (
    name: '普通 iPhone 竖屏',
    platform: TargetPlatform.iOS,
    size: Size(402, 874),
    insets: FakeViewPadding(top: 59, bottom: 34),
    fold: null,
  ),
  (
    name: 'iPad 横屏',
    platform: TargetPlatform.iOS,
    size: Size(1180, 820),
    insets: FakeViewPadding(top: 24, bottom: 20),
    fold: null,
  ),
  (
    name: 'Windows 1280 宽',
    platform: TargetPlatform.windows,
    size: Size(1280, 800),
    insets: FakeViewPadding.zero,
    fold: null,
  ),
];

Future<void> _pump(WidgetTester tester, _Device device, Widget home) async {
  debugDefaultTargetPlatformOverride = device.platform;
  addTearDown(() => debugDefaultTargetPlatformOverride = null);
  addTearDown(tester.view.reset);
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = device.size
    ..padding = device.insets
    ..viewPadding = device.insets;
  final Widget app = MaterialApp(theme: AppTheme.light, home: home);
  final FoldableData? fold = device.fold;
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        catalogRepositoryProvider.overrideWithValue(MockCatalogRepository()),
        playbackRepositoryProvider.overrideWithValue(MockPlaybackRepository()),
        rankRepositoryProvider.overrideWithValue(MockRankRepository()),
      ],
      child: fold == null ? app : DuoMediaQuery(data: fold, child: app),
    ),
  );
  // mock 仓库带人为延迟。
  await tester.pump(const Duration(milliseconds: 500));
  await tester.pumpAndSettle();
}

/// 「返回」上的圆面：有 [CircleBorder] 且不透明的 [Material]。
Finder get _face => find.descendant(
  of: find.byTooltip('返回'),
  matching: find.byWidgetPredicate(
    (Widget w) =>
        w is Material &&
        w.shape is CircleBorder &&
        w.color != null &&
        w.color != Colors.transparent,
  ),
);

void main() {
  group('页头', () {
    const Widget page = Scaffold(body: PageHeader(title: '设置'));

    testWidgets('${_duoInnerPortrait.name}：返回键带圆面', (
      WidgetTester tester,
    ) async {
      await _pump(tester, _duoInnerPortrait, page);
      expect(find.byTooltip('返回'), findsOneWidget);
      expect(find.byType(AppIconButton), findsOneWidget);
      expect(_face, findsOneWidget);
      expect(tester.getSize(find.byType(AppIconButton)), const Size(44, 44));
      debugDefaultTargetPlatformOverride = null;
    });

    for (final _Device device in _others) {
      testWidgets('${device.name}：仍是原来的裸箭头', (WidgetTester tester) async {
        await _pump(tester, device, page);
        expect(find.byType(AppIconButton), findsNothing);
        expect(_face, findsNothing);
        final IconButton back = tester.widget<IconButton>(
          find.widgetWithIcon(IconButton, Icons.arrow_back_ios_new_rounded),
        );
        expect(back.tooltip, '返回');
        expect((back.icon as Icon).size, 19);
        expect(
          back.constraints,
          const BoxConstraints.tightFor(width: 44, height: 44),
          reason: '与原来的写法一样',
        );
        debugDefaultTargetPlatformOverride = null;
      });
    }
  });

  group('详情页', () {
    final Widget page = DramaDetailScreen(drama: mockHero);

    testWidgets('${_duoInnerPortrait.name}：返回键带圆面', (
      WidgetTester tester,
    ) async {
      await _pump(tester, _duoInnerPortrait, page);
      expect(find.byTooltip('返回'), findsOneWidget);
      expect(_face, findsOneWidget);
      expect(tester.takeException(), isNull);
      debugDefaultTargetPlatformOverride = null;
    });

    for (final _Device device in _others) {
      testWidgets('${device.name}：仍是原来的裸箭头', (WidgetTester tester) async {
        await _pump(tester, device, page);
        expect(find.byTooltip('返回'), findsOneWidget);
        expect(_face, findsNothing);
        final IconButton back = tester.widget<IconButton>(
          find.widgetWithIcon(IconButton, Icons.arrow_back_ios_new_rounded),
        );
        expect((back.icon as Icon).size, 19);
        tester.takeException();
        debugDefaultTargetPlatformOverride = null;
      });
    }
  });
}
