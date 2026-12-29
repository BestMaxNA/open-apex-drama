import 'dart:async';
import 'dart:ui' show DisplayFeature;

import 'package:apexduanju/app.dart';
import 'package:apexduanju/app_state/playback_prefs.dart';
import 'package:apexduanju/data/mock_data.dart';
import 'package:apexduanju/data/repository/mock_repositories.dart';
import 'package:apexduanju/models/drama.dart';
import 'package:apexduanju/models/playback.dart';
import 'package:apexduanju/player/orientation_policy.dart';
import 'package:apexduanju/player/player_environment.dart';
import 'package:apexduanju/player/player_stage_layout.dart';
import 'package:apexduanju/player/video_output.dart';
import 'package:apexduanju/providers/data_providers.dart';
import 'package:apexduanju/screens/player_screen.dart';
import 'package:apexduanju/theme/app_theme.dart';
import 'package:apexduanju/widgets/duo_layout.dart';
import 'package:apexduanju/widgets/player_action_rail.dart';
import 'package:apexduanju/widgets/player_info_panel.dart';
import 'package:apexduanju/widgets/player_stage.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:foldable/foldable.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_platform_player.dart';

const Size _innerLandscape = Size(951, 669);
const Size _innerPortrait = Size(669, 951);
const Size _outerLandscape = Size(678, 466);
const Size _outerPortrait = Size(466, 678);
const Size _splitHalf = Size(475.5, 669);
const double _strip = 84;

/// 展平时信息面板的宽度：窗口的 37%（取整到 352），一直到窗口外沿；
/// 画面窗格是剩下的 599，其中挨着面板的 84 是操作栏那一列，画面用 515。
const double _panelWidth = 352;
const double _stageWidth = 951 - _panelWidth;
const double _pictureWidth = _stageWidth - _strip;
const double _creaseLeft = 951 / 2 - 20;
const double _creaseRight = 951 / 2 + 20;

/// 竖栏（状态栏所在的一侧）的位置。
enum _Strip { right, left, top }

class _VideoEnvironment extends PlayerEnvironment {
  const _VideoEnvironment(this.onCreated)
    : super(platformPlayerFactory: FakePlatformPlayer.new);

  final ValueChanged<FakePlatformPlayer> onCreated;

  @override
  PlayerBundle createPlayer(
    VideoControllerConfiguration configuration, {
    PlayerEntry entry = PlayerEntry.playerScreen,
    PlayerRole role = PlayerRole.main,
    VideoOutputMode? outputMode,
  }) {
    final FakePlatformPlayer platform = FakePlatformPlayer();
    onCreated(platform);
    final Player player = Player(platformPlayer: platform);
    return (player: player, controller: VideoController(player), probe: null);
  }
}

/// 一百多集的剧：面板内容比视口长，滚动位置才有得比。
class _ManyEpisodes extends MockPlaybackRepository {
  _ManyEpisodes(this.count);

  final int count;

  @override
  Future<List<EpisodeInfo>> episodes(String seriesId) async =>
      List<EpisodeInfo>.generate(
        count,
        (int i) => EpisodeInfo(
          id: '$seriesId-ep${i + 1}',
          seriesId: seriesId,
          number: i + 1,
          title: '第${i + 1}集',
          playable: true,
        ),
      );
}

Drama _drama({
  String? description,
  List<String>? tags,
  String? title,
  double? rating,
  String? viewers,
}) => Drama(
  id: mockHero.id,
  title: title ?? mockHero.title,
  kind: mockHero.kind,
  category: mockHero.category,
  tags: tags ?? mockHero.tags,
  episodes: mockHero.episodes,
  rating: rating ?? mockHero.rating,
  viewers: viewers ?? mockHero.viewers,
  description: description ?? mockHero.description,
  coverColors: mockHero.coverColors,
  episodeTitles: mockHero.episodeTitles,
);

final String _longSynopsis = List<String>.filled(
  12,
  '一场意外的闪婚，让平凡女孩遇上了神秘财阀总裁。原本只想互相扶持的两个人，在一次次风波里慢慢靠近。',
).join();

/// iPhone Duo 内屏横向的信息面板：展平时画面在左、面板占右侧三分之一、
/// 竖栏在最外侧；半折时两栏让到折痕两边；全屏回到单画面。
void main() {
  late List<FakePlatformPlayer> created;
  late StreamController<FoldableData> fold;

  setUp(() {
    created = <FakePlatformPlayer>[];
    fold = StreamController<FoldableData>.broadcast();
    addTearDown(() => unawaited(fold.close()));
    SharedPreferences.setMockInitialValues(<String, Object>{});
    portraitControlsModeNotifier.value = kDefaultPortraitControlsMode;
    landscapeVerticalGestureNotifier.value = kDefaultLandscapeVerticalGesture;
    orientationPolicy.debugReset();
    final TestDefaultBinaryMessenger messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (MethodCall call) async => null,
    );
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
  });

  void resize(WidgetTester tester, Size size, _Strip strip) {
    final FakeViewPadding insets = switch (strip) {
      _Strip.right => const FakeViewPadding(right: _strip * 3, bottom: 34 * 3),
      _Strip.left => const FakeViewPadding(left: _strip * 3, bottom: 34 * 3),
      _Strip.top => const FakeViewPadding(top: 82 * 3, bottom: 34 * 3),
    };
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = size * 3;
    tester.view.padding = insets;
    tester.view.viewPadding = insets;
  }

  /// [cluster] 是竖栏顶部状态区的高度（不传表示这块区域的数据没到）。
  Future<void> setFold(
    WidgetTester tester,
    HingeStatus status,
    Size size, {
    double? cluster,
    _Strip strip = _Strip.right,
  }) async {
    fold.add(
      FoldableData(
        capabilities: const FoldableCapabilities(
          supportLevel: FoldableSupportLevel.available,
          isFoldable: true,
          hingeApiPresent: true,
          regionApiPresent: true,
          angleUnitVerified: false,
          strategy: 'test',
        ),
        status: status,
        angleDegrees: switch (status) {
          HingeStatus.closed => 0,
          HingeStatus.partiallyOpen => 95,
          _ => 180,
        },
        regions: <ReservedRegion>[
          if (status != HingeStatus.closed)
            ReservedRegion(
              kind: ReservedRegionKind.division,
              bounds: size.width > size.height
                  ? Rect.fromLTWH((size.width - 40) / 2, 0, 40, size.height)
                  : Rect.fromLTWH(0, (size.height - 40) / 2, size.width, 40),
              isActive: status == HingeStatus.partiallyOpen,
            ),
          if (cluster != null)
            ReservedRegion(
              kind: ReservedRegionKind.occlusion,
              bounds: Rect.fromLTWH(
                strip == _Strip.left ? 0 : size.width - _strip,
                0,
                _strip,
                cluster,
              ),
              isActive: true,
            ),
        ],
        displayFeatures: const <DisplayFeature>[],
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> settle(WidgetTester tester) async {
    for (int i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  Future<void> pumpPlayer(
    WidgetTester tester,
    Size size, {
    _Strip strip = _Strip.right,
    TargetPlatform platform = TargetPlatform.iOS,
    Drama? drama,
    MockPlaybackRepository? playback,
    double textScale = 1,
    int episodeNumber = 1,
  }) async {
    debugDefaultTargetPlatformOverride = platform;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    resize(tester, size, strip);
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          catalogRepositoryProvider.overrideWithValue(MockCatalogRepository()),
          playbackRepositoryProvider.overrideWithValue(
            playback ?? MockPlaybackRepository(),
          ),
          rankRepositoryProvider.overrideWithValue(MockRankRepository()),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          builder: (BuildContext context, Widget? child) =>
              FoldableScope(debugData: fold.stream, child: child!),
          home: PlayerScreen(
            drama: drama ?? mockHero,
            episodeNumber: episodeNumber,
            environment: _VideoEnvironment(created.add),
          ),
        ),
      ),
    );
    await settle(tester);
  }

  Future<void> videoSize(WidgetTester tester, int width, int height) async {
    created.single.emitVideoSize(width, height);
    await tester.pump();
    await tester.pump();
  }

  Future<void> close(WidgetTester tester) async {
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 6));
    debugDefaultTargetPlatformOverride = null;
  }

  double opacity(WidgetTester tester) => tester
      .widget<AnimatedOpacity>(find.byKey(const Key('player-controls')))
      .opacity;

  /// 控制层收起了就单击画面唤出（[point] 要落在画面上）。
  Future<void> showControls(WidgetTester tester, Offset point) async {
    if (opacity(tester) == 0) {
      await tester.tapAt(point);
      await tester.pump(const Duration(milliseconds: 400));
    }
    expect(opacity(tester), 1);
  }

  Future<void> toggleFullscreen(WidgetTester tester) async {
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.pump(const Duration(milliseconds: 500));
  }

  int opens() => created
      .expand((FakePlatformPlayer p) => p.calls)
      .where((String call) => call.startsWith('open:'))
      .length;

  final Finder panel = find.byKey(const Key('player-episode-panel'));
  final Finder video = find.byType(Video);

  /// 面板里那一整列可滚动内容。
  final Finder column = find.descendant(
    of: panel,
    matching: find.byType(CustomScrollView),
  );
  Finder inPanel(Finder matching) =>
      find.descendant(of: panel, matching: matching);
  Finder episode(int number) => inPanel(find.text('$number'));

  ScrollPosition position(WidgetTester tester) => tester
      .state<ScrollableState>(inPanel(find.byType(Scrollable)).first)
      .position;

  /// 页面上全部可点控件（整页手势层与焦点容器除外）的矩形。
  Map<String, Rect> targets(WidgetTester tester) => <String, Rect>{
    for (final Element e
        in find
            .byWidgetPredicate((Widget w) => w is InkResponse || w is Slider)
            .hitTestable()
            .evaluate())
      '${e.widget.runtimeType}#${e.hashCode}': tester.getRect(
        find.byElementPredicate((Element other) => identical(other, e)),
      ),
  };

  /// 画面窗格里的可点控件：面板与竖栏操作栏之外的全部。
  Map<String, Rect> stageTargets(WidgetTester tester) {
    final Set<Element> outside = <Element>{
      ...inPanel(find.byWidgetPredicate((Widget w) => w is InkResponse))
          .evaluate(),
      ...find
          .descendant(
            of: find.byType(PlayerStripRail),
            matching: find.byWidgetPredicate((Widget w) => w is InkResponse),
          )
          .evaluate(),
    };
    return <String, Rect>{
      for (final Element e
          in find
              .byWidgetPredicate((Widget w) => w is InkResponse || w is Slider)
              .hitTestable()
              .evaluate())
        if (!outside.contains(e))
          '${e.widget.runtimeType}#${e.hashCode}': tester.getRect(
            find.byElementPredicate((Element other) => identical(other, e)),
          ),
    };
  }

  /// 竖栏操作栏里各条目的矩形，自上而下。
  List<Rect> railRects(WidgetTester tester) => <Rect>[
    for (final Element e
        in find
            .descendant(
              of: find.byType(PlayerStripRail),
              matching: find.byWidgetPredicate((Widget w) => w is InkResponse),
            )
            .evaluate())
      tester.getRect(
        find.byElementPredicate((Element other) => identical(other, e)),
      ),
  ];

  /// 操作栏那一列（[PlayerStripRail] 占满它，条目贴底排）。
  final Finder rail = find.byType(PlayerStripRail);

  List<String> labels(WidgetTester tester) => <String>[
    for (final PlayerRailItem item
        in tester.widget<PlayerStripRail>(rail).items)
      '${item.label}|${item.tooltip ?? ''}',
  ];

  /// 分栏时操作栏的位置：画面窗格里挨着面板的那一列，条目全在列内、
  /// 不压画面，也不压画面窗格里别的控件。
  void expectRailBesidePicture(
    WidgetTester tester, {
    required double left,
    required String reason,
  }) {
    expect(rail, findsOneWidget, reason: reason);
    final Rect box = tester.getRect(rail);
    expect((box.left, box.right), (left, left + _strip), reason: reason);
    expect(box.bottom, 669 - 34, reason: '$reason：贴底，停在主屏幕指示条之上');
    final Rect picture = tester.getRect(video);
    expect(picture.overlaps(box), isFalse, reason: '$reason：画面不进操作栏那一列');
    final List<Rect> items = railRects(tester);
    expect(items, hasLength(4), reason: reason);
    for (final Rect r in items) {
      expect(r.left, greaterThanOrEqualTo(box.left), reason: reason);
      expect(r.right, lessThanOrEqualTo(box.right), reason: reason);
      expect(r.top, greaterThanOrEqualTo(box.top), reason: reason);
      expect(r.bottom, lessThanOrEqualTo(box.bottom), reason: reason);
      expect(r.width, greaterThanOrEqualTo(44), reason: reason);
      expect(r.height, greaterThanOrEqualTo(44), reason: reason);
    }
    expect(items.last.bottom, box.bottom, reason: '$reason：与全屏一样贴底排');
    for (final MapEntry<String, Rect> entry in stageTargets(tester).entries) {
      expect(
        entry.value.overlaps(box),
        isFalse,
        reason: '$reason：${entry.key} 压到操作栏那一列 ${entry.value}',
      );
    }
  }

  /// 竖栏那一侧归系统的角落：状态栏 / 灵动岛。
  Rect corner(_Strip strip, double height) =>
      Rect.fromLTWH(strip == _Strip.left ? 0 : 951 - _strip, 0, _strip, height);

  /// 面板里的文字与可点控件，没有一样落在 [zone] 里。
  void expectClearOf(WidgetTester tester, Rect zone, String reason) {
    final List<Element> elements = <Element>[
      ...inPanel(find.byType(Text)).evaluate(),
      ...inPanel(find.byType(Icon)).evaluate(),
      ...inPanel(find.byWidgetPredicate((Widget w) => w is InkResponse))
          .evaluate(),
    ];
    expect(elements.length, greaterThan(10), reason: reason);
    for (final Element e in elements) {
      final Rect r = tester.getRect(
        find.byElementPredicate((Element other) => identical(other, e)),
      );
      expect(r.overlaps(zone), isFalse, reason: '$reason：${e.widget} 在 $r');
    }
  }

  group('分区几何', _geometryTests);

  group('展平：画面 | 信息面板（一直到窗口外沿）', () {
    for (final (String name, int w, int h) in <(String, int, int)>[
      ('片源尺寸未知', 0, 0),
      ('竖屏剧', 1080, 1920),
      ('横屏片源', 1920, 1080),
    ]) {
      testWidgets('$name：画面 | 操作栏 | 面板（占窗口 37%）', (WidgetTester tester) async {
        await pumpPlayer(tester, _innerLandscape);
        await setFold(tester, HingeStatus.fullyOpen, _innerLandscape);
        if (w > 0) {
          await videoSize(tester, w, h);
        }
        await showControls(tester, const Offset(150, 330));
        expect(tester.takeException(), isNull);
        expect(panel, findsOneWidget);
        expect(
          tester.getRect(video),
          const Rect.fromLTWH(0, 0, _pictureWidth, 669),
        );
        expect(
          tester.getRect(panel),
          const Rect.fromLTRB(_stageWidth, 0, 951, 669),
          reason: '面板底色铺满整列，包括竖栏那一条',
        );
        expect(
          tester.getRect(column),
          const Rect.fromLTRB(_stageWidth, 0, 951, 669),
        );
        // 操作栏与全屏时同一个竖排，只是挪到画面右侧、面板左边。
        expectRailBesidePicture(tester, left: _pictureWidth, reason: name);
        expect(labels(tester), <String>['弹幕开|', '设置|播放设置', '收藏|', '分享|']);
        expect(find.descendant(of: panel, matching: rail), findsNothing);
        final Map<String, Rect> inStage = stageTargets(tester);
        expect(inStage.length, greaterThan(8));
        for (final MapEntry<String, Rect> entry in inStage.entries) {
          expect(entry.value.left, greaterThanOrEqualTo(0), reason: entry.key);
          expect(
            entry.value.right,
            lessThanOrEqualTo(_pictureWidth),
            reason: '${entry.key} 越出画面宽度：${entry.value}',
          );
        }
        await close(tester);
      });
    }

    testWidgets('片源尺寸到了、横竖互换：排版一分不动', (WidgetTester tester) async {
      await pumpPlayer(tester, _innerLandscape);
      await setFold(tester, HingeStatus.fullyOpen, _innerLandscape);
      await showControls(tester, const Offset(150, 330));
      final State<StatefulWidget> scroll = tester.state(
        inPanel(find.byType(Scrollable)).first,
      );
      final Rect videoBefore = tester.getRect(video);
      final Rect panelBefore = tester.getRect(column);
      final List<Rect> before = targets(tester).values.toList();
      expect(before.length, greaterThan(15));
      for (final (int w, int h) in <(int, int)>[
        (1080, 1920),
        (1920, 1080),
        (0, 0),
      ]) {
        await videoSize(tester, w, h);
        expect(tester.getRect(video), videoBefore, reason: '$w x $h');
        expect(tester.getRect(column), panelBefore, reason: '$w x $h');
        expect(targets(tester).values.toList(), before, reason: '$w x $h');
        expect(
          tester.state(inPanel(find.byType(Scrollable)).first),
          same(scroll),
          reason: '$w x $h',
        );
      }
      await close(tester);
    });

    testWidgets('竖栏在左：面板挨着竖栏，画面在另一侧', (WidgetTester tester) async {
      await pumpPlayer(tester, _innerLandscape, strip: _Strip.left);
      await setFold(tester, HingeStatus.fullyOpen, _innerLandscape);
      for (final (int w, int h) in <(int, int)>[
        (0, 0),
        (1080, 1920),
        (1920, 1080),
      ]) {
        if (w > 0) {
          await videoSize(tester, w, h);
        }
        await showControls(tester, const Offset(800, 330));
        expect(tester.takeException(), isNull);
        const double stageLeft = _panelWidth;
        const double pictureLeft = stageLeft + _strip;
        expect(
          tester.getRect(video),
          const Rect.fromLTRB(pictureLeft, 0, 951, 669),
        );
        expect(
          tester.getRect(panel),
          const Rect.fromLTRB(0, 0, stageLeft, 669),
        );
        expect(
          tester.getRect(column),
          const Rect.fromLTRB(0, 0, stageLeft, 669),
        );
        expectRailBesidePicture(tester, left: stageLeft, reason: '$w x $h');
        for (final MapEntry<String, Rect> entry in stageTargets(
          tester,
        ).entries) {
          expect(
            entry.value.left,
            greaterThanOrEqualTo(pictureLeft),
            reason: '${entry.key} 越出画面宽度：${entry.value}',
          );
          expect(entry.value.right, lessThanOrEqualTo(951), reason: entry.key);
        }
      }
      await close(tester);
    });

    testWidgets('左右两种竖栏互为镜像', (WidgetTester tester) async {
      await pumpPlayer(tester, _innerLandscape);
      await setFold(tester, HingeStatus.fullyOpen, _innerLandscape);
      await videoSize(tester, 1920, 1080);
      final State<Video> state = tester.state(video);
      final Rect right = tester.getRect(video);
      final Rect rightPanel = tester.getRect(column);
      resize(tester, _innerLandscape, _Strip.left);
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
      final Rect left = tester.getRect(video);
      final Rect leftPanel = tester.getRect(column);
      expect((left.left, left.right), (951 - right.right, 951 - right.left));
      expect(
        (leftPanel.left, leftPanel.right),
        (951 - rightPanel.right, 951 - rightPanel.left),
      );
      expect(tester.state(video), same(state));
      await close(tester);
    });
  });

  group('面板内容', () {
    testWidgets('自上而下：标题、一行概况、简介、标签、选集', (WidgetTester tester) async {
      await pumpPlayer(tester, _innerLandscape);
      await setFold(tester, HingeStatus.fullyOpen, _innerLandscape);
      await videoSize(tester, 1080, 1920);
      final Rect title = tester.getRect(inPanel(find.text(mockHero.title)));
      // MockPlaybackRepository 给这部剧 3 集：与下面「选集」的集数一致。
      const List<String> segments = <String>[
        '都市',
        '全3集',
        '短剧',
        '9.4分',
        '100.1万在追',
      ];
      expect(PlayerInfoHeader.metaOf(mockHero, 3), segments);
      final List<Rect> metaRects = <Rect>[
        for (final String segment in segments)
          tester.getRect(
            inPanel(
              find.text(segment == segments.last ? segment : '$segment · '),
            ),
          ),
      ];
      // 测试字体比真机宽，一行放不下时整段落到下一行：顺序不变，段不拆开。
      for (int i = 1; i < metaRects.length; i++) {
        final Rect previous = metaRects[i - 1];
        if (metaRects[i].top == previous.top) {
          expect(metaRects[i].left, previous.right);
        } else {
          expect(metaRects[i].top, greaterThanOrEqualTo(previous.bottom));
          expect(metaRects[i].left, metaRects.first.left);
        }
        expect(metaRects[i].height, metaRects.first.height, reason: '段内不折行');
      }
      final Rect meta = metaRects.reduce(
        (Rect a, Rect b) => a.expandToInclude(b),
      );
      final Rect synopsis = tester.getRect(
        inPanel(find.text(mockHero.description)),
      );
      expect(inPanel(find.text('简介')), findsOneWidget);
      final Rect tag = tester.getRect(inPanel(find.text('甜宠')));
      expect(inPanel(find.text('逆袭')), findsOneWidget);
      final Rect episodes = tester.getRect(inPanel(find.text('选集')));
      expect(inPanel(find.text('共3集')), findsOneWidget);
      final Rect first = tester.getRect(episode(1));
      expect(title.bottom, lessThanOrEqualTo(meta.top));
      expect(meta.bottom, lessThanOrEqualTo(synopsis.top));
      expect(synopsis.bottom, lessThanOrEqualTo(tag.top));
      expect(tag.bottom, lessThanOrEqualTo(episodes.top));
      expect(episodes.bottom, lessThanOrEqualTo(first.top));
      // 短简介放得下，不给展开键。
      expect(find.text('展开简介'), findsNothing);
      expect(find.text('收起简介'), findsNothing);
      await close(tester);
    });

    testWidgets('没有的数据不占位：无简介、无标签、无评分与在追', (WidgetTester tester) async {
      await pumpPlayer(
        tester,
        _innerLandscape,
        drama: _drama(
          description: '  ',
          tags: const <String>[],
          rating: 0,
          viewers: '',
        ),
      );
      await setFold(tester, HingeStatus.fullyOpen, _innerLandscape);
      expect(panel, findsOneWidget);
      expect(inPanel(find.text('简介')), findsNothing);
      expect(inPanel(find.text('都市 · ')), findsOneWidget);
      expect(inPanel(find.text('全3集 · ')), findsOneWidget);
      expect(inPanel(find.text('短剧')), findsOneWidget, reason: '末段不带分隔点');
      expect(inPanel(find.textContaining('在追')), findsNothing);
      expect(inPanel(find.textContaining('0.0分')), findsNothing);
      expect(inPanel(find.text('选集')), findsOneWidget);
      expect(episode(1), findsOneWidget);
      await close(tester);
    });

    testWidgets('长简介默认收起几行，「展开简介 / 收起简介」切换', (WidgetTester tester) async {
      await pumpPlayer(
        tester,
        _innerLandscape,
        drama: _drama(description: _longSynopsis),
      );
      await setFold(tester, HingeStatus.fullyOpen, _innerLandscape);
      final Finder text = inPanel(find.text(_longSynopsis));
      final double collapsed = tester.getSize(text).height;
      expect(collapsed, lessThan(120));
      await tester.tap(find.text('展开简介'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
      expect(tester.getSize(text).height, greaterThan(collapsed * 2));
      expect(find.text('展开简介'), findsNothing);
      // 展开后「收起简介」在简介末尾，要往下滚才看得到。
      await tester.ensureVisible(find.text('收起简介'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(position(tester).pixels, greaterThan(0));
      await tester.tap(find.text('收起简介'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
      expect(tester.getSize(text).height, collapsed);
      expect(position(tester).pixels, 0, reason: '收起后内容不满一屏，回到顶部');
      await close(tester);
    });

    testWidgets('面板里选集直接换集；当前集高亮跟着走', (WidgetTester tester) async {
      await pumpPlayer(tester, _innerLandscape);
      await setFold(tester, HingeStatus.fullyOpen, _innerLandscape);
      await videoSize(tester, 1920, 1080);
      Color cell(int number) => tester
          .widget<Material>(
            find
                .ancestor(of: episode(number), matching: find.byType(Material))
                .first,
          )
          .color!;
      expect(cell(1), isNot(cell(2)));
      final Color current = cell(1);
      await tester.tap(episode(3));
      await tester.pump();
      await videoSize(tester, 0, 0);
      expect(panel, findsOneWidget);
      await settle(tester);
      expect(opens(), 2);
      expect(created, hasLength(1));
      expect(cell(3), current);
      expect(find.byType(BottomSheet), findsNothing);
      await close(tester);
    });

    testWidgets('面板里竖滑只滚面板，不切集、不调亮度音量', (WidgetTester tester) async {
      await pumpPlayer(tester, _innerLandscape, playback: _ManyEpisodes(120));
      await setFold(tester, HingeStatus.fullyOpen, _innerLandscape);
      await videoSize(tester, 1080, 1920);
      await settle(tester);
      expect(position(tester).pixels, 0);
      await tester.drag(column, const Offset(0, -200));
      await settle(tester);
      expect(position(tester).pixels, greaterThan(100));
      expect(opens(), 1);
      expect(find.text('亮度'), findsNothing);
      expect(find.text('音量'), findsNothing);
      await close(tester);
    });
  });

  group('当前集的跟随', () {
    Future<void> next(WidgetTester tester) async {
      await showControls(tester, const Offset(150, 330));
      await tester.tap(find.byTooltip('下一集').hitTestable());
      await settle(tester);
    }

    testWidgets('打开时先给剧集信息：当前集在很后面也不滚走，连播也不拽', (WidgetTester tester) async {
      await pumpPlayer(
        tester,
        _innerLandscape,
        playback: _ManyEpisodes(120),
        episodeNumber: 60,
      );
      await setFold(tester, HingeStatus.fullyOpen, _innerLandscape);
      await videoSize(tester, 1080, 1920);
      await settle(tester);
      expect(position(tester).pixels, 0);
      expect(position(tester).maxScrollExtent, greaterThan(300));
      expect(inPanel(find.text(mockHero.title)).hitTestable(), findsOneWidget);
      await next(tester);
      expect(opens(), 2);
      expect(find.textContaining('第61集'), findsWidgets);
      expect(position(tester).pixels, 0, reason: '当前集本来就不在眼前，不跟');
      // 滚到别处翻集，同样不被拽回去。
      position(tester).jumpTo(150);
      await tester.pump();
      await next(tester);
      expect(opens(), 3);
      expect(position(tester).pixels, 150);
      await close(tester);
    });

    testWidgets('当前集就在眼前：连播到下一行时跟过去', (WidgetTester tester) async {
      await pumpPlayer(
        tester,
        _innerLandscape,
        playback: _ManyEpisodes(120),
        episodeNumber: 5,
      );
      await setFold(tester, HingeStatus.fullyOpen, _innerLandscape);
      await videoSize(tester, 1080, 1920);
      await settle(tester);
      expect(position(tester).pixels, 0);
      // 把第 5 集（第一行末尾）贴到可见区底边（主屏幕指示条之上）：
      // 下一行此刻不在眼前。
      final Rect viewport = const EdgeInsets.only(bottom: 34)
          .deflateRect(tester.getRect(column));
      Rect cell(int number) => tester.getRect(
        find
            .ancestor(of: episode(number), matching: find.byType(Material))
            .first,
      );
      position(tester).jumpTo(cell(5).bottom - viewport.bottom);
      await tester.pump();
      expect(cell(5).bottom, closeTo(viewport.bottom, 0.01));
      final double before = position(tester).pixels;
      await next(tester);
      expect(opens(), 2);
      expect(position(tester).pixels, greaterThan(before));
      expect(cell(6).top, greaterThanOrEqualTo(viewport.top));
      expect(cell(6).bottom, lessThanOrEqualTo(viewport.bottom));
      // 同一行里换集：不动。
      final double settled = position(tester).pixels;
      await next(tester);
      expect(position(tester).pixels, settled);
      await close(tester);
    });
  });

  group('半折：两栏让到折痕两边，内容与展平相同', () {
    for (final _Strip strip in <_Strip>[_Strip.right, _Strip.left]) {
      for (final (String name, int w, int h) in <(String, int, int)>[
        ('竖屏剧', 1080, 1920),
        ('横屏片源', 1920, 1080),
        ('片源尺寸未知', 0, 0),
      ]) {
        testWidgets('$name（竖栏在${strip == _Strip.left ? '左' : '右'}）', (
          WidgetTester tester,
        ) async {
          await pumpPlayer(tester, _innerLandscape, strip: strip);
          if (w > 0) {
            await videoSize(tester, w, h);
          }
          await setFold(tester, HingeStatus.partiallyOpen, _innerLandscape);
          await showControls(
            tester,
            Offset(strip == _Strip.left ? 800 : 150, 330),
          );
          expect(tester.takeException(), isNull);
          expect(panel, findsOneWidget);
          final Rect picture = tester.getRect(video);
          final Rect content = tester.getRect(column);
          // 面板从折痕一直到窗口外沿，盖住竖栏那一条；折痕另一边是画面
          // 加操作栏那一列。
          if (strip == _Strip.right) {
            expect((picture.left, picture.right), (0, _creaseLeft - _strip));
            expect((content.left, content.right), (_creaseRight, 951));
            expectRailBesidePicture(
              tester,
              left: _creaseLeft - _strip,
              reason: name,
            );
          } else {
            expect((picture.left, picture.right), (_creaseRight + _strip, 951));
            expect((content.left, content.right), (0, _creaseLeft));
            expectRailBesidePicture(tester, left: _creaseRight, reason: name);
          }
          final Map<String, Rect> rects = targets(tester);
          expect(rects.length, greaterThan(15));
          for (final MapEntry<String, Rect> entry in rects.entries) {
            final Rect r = entry.value;
            expect(
              r.right <= _creaseLeft || r.left >= _creaseRight,
              isTrue,
              reason: '${entry.key} 压在折痕上：$r',
            );
          }
          expect(inPanel(find.text(mockHero.title)), findsOneWidget);
          expect(inPanel(find.text(mockHero.description)), findsOneWidget);
          expect(inPanel(find.text('选集')), findsOneWidget);
          // 画面只有三百多点宽：底部控制行收起音量条、按键挤紧，一个不少，
          // 相邻两个的间距不小于 40。
          final List<double> centers = <double>[
            for (final String tip in <String>[
              '上一集',
              '暂停',
              '下一集',
              '静音',
              '清晰度',
              '选集',
              '全屏',
            ])
              tester.getCenter(find.byTooltip(tip).hitTestable()).dx,
          ];
          for (int i = 1; i < centers.length; i++) {
            expect(
              centers[i] - centers[i - 1],
              greaterThanOrEqualTo(40),
              reason: '控制行第 $i、${i + 1} 个按键挤得太近',
            );
          }
          expect(find.text('倍速').hitTestable(), findsOneWidget);
          await close(tester);
        });
      }
    }

    testWidgets('展平 ↔ 半折只改宽度：面板不重挂，滚动位置与展开态都留着', (WidgetTester tester) async {
      await pumpPlayer(
        tester,
        _innerLandscape,
        drama: _drama(description: _longSynopsis),
        playback: _ManyEpisodes(120),
      );
      await setFold(tester, HingeStatus.fullyOpen, _innerLandscape);
      await videoSize(tester, 1080, 1920);
      await settle(tester);
      await tester.tap(find.text('展开简介'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.drag(column, const Offset(0, -180));
      await settle(tester);
      final double offset = position(tester).pixels;
      expect(offset, greaterThan(100));
      final State<StatefulWidget> scroll = tester.state(
        inPanel(find.byType(Scrollable)).first,
      );
      final State<Video> picture = tester.state(video);
      final Set<String> tips = _tooltips(tester);
      final double flatWidth = tester.getSize(column).width;

      void same0(String step) {
        expect(tester.takeException(), isNull, reason: step);
        expect(
          tester.state(inPanel(find.byType(Scrollable)).first),
          same(scroll),
          reason: step,
        );
        expect(position(tester).pixels, offset, reason: step);
        expect(find.text('收起简介'), findsOneWidget, reason: step);
        expect(tester.state(video), same(picture), reason: step);
        expect(opens(), 1, reason: step);
        expect(_tooltips(tester), tips, reason: '$step：控件一个不多一个不少');
      }

      await setFold(tester, HingeStatus.partiallyOpen, _innerLandscape);
      same0('半折');
      expect(tester.getSize(column).width, greaterThan(flatWidth));
      await setFold(tester, HingeStatus.fullyOpen, _innerLandscape);
      same0('再展平');
      expect(tester.getSize(column).width, flatWidth);
      await close(tester);
    });
  });

  group('全屏', () {
    testWidgets('进全屏：面板收起、画面铺满，Video 不重挂、不重开流；退出后面板回来', (
      WidgetTester tester,
    ) async {
      await pumpPlayer(tester, _innerLandscape);
      await setFold(tester, HingeStatus.fullyOpen, _innerLandscape);
      for (final (int w, int h) in <(int, int)>[(1920, 1080), (1080, 1920)]) {
        await videoSize(tester, w, h);
        final State<Video> state = tester.state(video);
        final Rect windowed = tester.getRect(video);
        expect(windowed.right, _pictureWidth);
        await showControls(tester, const Offset(150, 330));
        expectRailBesidePicture(tester, left: _pictureWidth, reason: '非全屏');
        final Element railElement = tester.element(rail);
        final Rect railBox = tester.getRect(rail);
        final List<Rect> railItems = railRects(tester);
        final List<String> items = labels(tester);
        await toggleFullscreen(tester);
        expect(tester.takeException(), isNull);
        expect(panel, findsNothing);
        expect(tester.getRect(video), const Rect.fromLTWH(0, 0, 951, 669));
        expect(tester.state(video), same(state));
        await showControls(tester, const Offset(300, 330));
        expect(find.byTooltip('退出全屏').hitTestable(), findsOneWidget);
        // 全屏：同一个操作栏挪回真正的竖栏，只是横向平移，样子一分不差。
        const Offset toStrip = Offset(_panelWidth, 0);
        expect(rail, findsOneWidget);
        expect(tester.element(rail), same(railElement), reason: '没有重建');
        expect(tester.getRect(rail), railBox.shift(toStrip));
        expect(railRects(tester), <Rect>[
          for (final Rect r in railItems) r.shift(toStrip),
        ]);
        expect(labels(tester), items);
        await toggleFullscreen(tester);
        expect(panel, findsOneWidget);
        await showControls(tester, const Offset(150, 330));
        expect(tester.element(rail), same(railElement), reason: '没有重建');
        expect(tester.getRect(rail), railBox);
        expect(railRects(tester), railItems);
        expect(tester.getRect(video), windowed);
        expect(tester.state(video), same(state));
        expect(opens(), 1);
        expect(created, hasLength(1));
        expect(created.single.state.playing, isTrue);
      }
      await close(tester);
    });

    testWidgets('进出全屏：面板回来时接着原来的滚动位置，简介仍是展开的', (WidgetTester tester) async {
      await pumpPlayer(
        tester,
        _innerLandscape,
        drama: _drama(description: _longSynopsis),
        playback: _ManyEpisodes(120),
      );
      await setFold(tester, HingeStatus.fullyOpen, _innerLandscape);
      await videoSize(tester, 1920, 1080);
      await settle(tester);
      await tester.tap(find.text('展开简介'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.drag(column, const Offset(0, -220));
      await settle(tester);
      final double offset = position(tester).pixels;
      expect(offset, greaterThan(100));
      await toggleFullscreen(tester);
      expect(panel, findsNothing);
      await toggleFullscreen(tester);
      await settle(tester);
      expect(tester.takeException(), isNull);
      expect(position(tester).pixels, offset);
      expect(find.text('收起简介'), findsOneWidget);
      expect(opens(), 1);
      await close(tester);
    });

    testWidgets('面板给的功能，全屏里照样够得着：选集走弹层', (WidgetTester tester) async {
      await pumpPlayer(tester, _innerLandscape);
      await setFold(tester, HingeStatus.fullyOpen, _innerLandscape);
      await videoSize(tester, 1920, 1080);
      await toggleFullscreen(tester);
      await showControls(tester, const Offset(300, 330));
      await tester.tap(find.byTooltip('选集').hitTestable());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(BottomSheet), findsOneWidget);
      expect(
        find.descendant(of: find.byType(BottomSheet), matching: find.text('3')),
        findsOneWidget,
      );
      await close(tester);
    });
  });

  group('收起面板', () {
    testWidgets('收起后画面占满安全宽度；「选集」再点一次展开', (WidgetTester tester) async {
      await pumpPlayer(tester, _innerLandscape);
      await setFold(tester, HingeStatus.fullyOpen, _innerLandscape);
      await videoSize(tester, 1920, 1080);
      final State<Video> state = tester.state(video);
      await showControls(tester, const Offset(150, 330));
      final Element railElement = tester.element(rail);
      final Rect railBox = tester.getRect(rail);
      await tester.tap(inPanel(find.byTooltip('收起面板')));
      await tester.pump(const Duration(milliseconds: 300));
      expect(panel, findsNothing);
      expect(tester.getRect(video).right, 951 - _strip);
      expect(tester.state(video), same(state));
      await showControls(tester, const Offset(150, 330));
      // 面板收起：操作栏回到真正的竖栏。
      expect(rail, findsOneWidget);
      expect(tester.element(rail), same(railElement), reason: '没有重建');
      expect(tester.getRect(rail), railBox.shift(const Offset(_panelWidth, 0)));
      expect(railRects(tester), hasLength(4));
      await tester.tap(find.byTooltip('选集').hitTestable());
      await tester.pump(const Duration(milliseconds: 300));
      expect(panel, findsOneWidget);
      expect(find.byType(BottomSheet), findsNothing);
      expect(tester.getRect(video).right, _pictureWidth);
      expect(tester.state(video), same(state));
      expect(tester.element(rail), same(railElement), reason: '没有重建');
      expectRailBesidePicture(tester, left: _pictureWidth, reason: '重新展开');
      await close(tester);
    });
  });

  group('系统字号放大不溢出', () {
    for (final double scale in <double>[1.3, 2.0]) {
      for (final _Strip strip in <_Strip>[_Strip.right, _Strip.left]) {
        testWidgets('x$scale（竖栏在${strip == _Strip.left ? '左' : '右'}）：'
            '展平、半折、展开简介、全屏', (WidgetTester tester) async {
          await pumpPlayer(
            tester,
            _innerLandscape,
            strip: strip,
            textScale: scale,
            drama: _drama(
              description: _longSynopsis,
              title: '闪婚老公是财阀之这个标题长到一定会换行再换行为止',
              tags: const <String>['甜宠', '逆袭', '先婚后爱', '豪门总裁', '破镜重圆'],
            ),
            playback: _ManyEpisodes(120),
          );
          final Offset stagePoint = Offset(
            strip == _Strip.left ? 800 : 150,
            330,
          );
          await setFold(tester, HingeStatus.fullyOpen, _innerLandscape);
          for (final (int w, int h) in <(int, int)>[
            (1080, 1920),
            (1920, 1080),
          ]) {
            await videoSize(tester, w, h);
            await showControls(tester, stagePoint);
            expect(tester.takeException(), isNull, reason: '展平 $w x $h');
          }
          final Rect content = tester.getRect(column);
          for (final Element e in inPanel(find.byType(Text)).evaluate()) {
            final Rect r = tester.getRect(
              find.byElementPredicate((Element other) => identical(other, e)),
            );
            expect(r.left, greaterThanOrEqualTo(content.left));
            expect(r.right, lessThanOrEqualTo(content.right));
          }
          expectClearOf(tester, corner(strip, 170), '字号 x$scale');
          expectRailBesidePicture(
            tester,
            left: strip == _Strip.left ? _panelWidth : _pictureWidth,
            reason: '字号 x$scale',
          );
          await tester.tap(find.text('展开简介'));
          await tester.pump(const Duration(milliseconds: 300));
          expect(tester.takeException(), isNull, reason: '展开简介');
          await setFold(tester, HingeStatus.partiallyOpen, _innerLandscape);
          await showControls(tester, stagePoint);
          expect(tester.takeException(), isNull, reason: '半折');
          await setFold(tester, HingeStatus.fullyOpen, _innerLandscape);
          await toggleFullscreen(tester);
          await showControls(tester, stagePoint);
          expect(tester.takeException(), isNull, reason: '全屏');
          await toggleFullscreen(tester);
          expect(tester.takeException(), isNull, reason: '退出全屏');
          await close(tester);
        });
      }
    }
  });

  group('操作栏在画面右侧', () {
    testWidgets('四项在分栏、收起、全屏里点了都生效，状态是同一份', (WidgetTester tester) async {
      await pumpPlayer(tester, _innerLandscape);
      await setFold(tester, HingeStatus.fullyOpen, _innerLandscape);
      await videoSize(tester, 1920, 1080);
      Finder inRail(String text) =>
          find.descendant(of: rail, matching: find.text(text));
      await showControls(tester, const Offset(150, 330));
      await tester.tap(inRail('弹幕开'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(inRail('弹幕关'), findsOneWidget);
      await tester.tap(inRail('收藏'));
      await settle(tester);
      await showControls(tester, const Offset(150, 330));
      expect(inRail('已收藏'), findsOneWidget);
      // 收起面板、进全屏：还是这一组，状态跟着走。
      await tester.tap(inPanel(find.byTooltip('收起面板')));
      await tester.pump(const Duration(milliseconds: 300));
      await showControls(tester, const Offset(150, 330));
      expect(inRail('弹幕关'), findsOneWidget);
      expect(inRail('已收藏'), findsOneWidget);
      expect(inRail('分享'), findsOneWidget);
      await toggleFullscreen(tester);
      await showControls(tester, const Offset(150, 330));
      expect(labels(tester), <String>['弹幕关|', '设置|播放设置', '已收藏|', '分享|']);
      await toggleFullscreen(tester);
      await showControls(tester, const Offset(150, 330));
      await tester.tap(find.byTooltip('选集').hitTestable());
      await tester.pump(const Duration(milliseconds: 300));
      expect(panel, findsOneWidget);
      await showControls(tester, const Offset(150, 330));
      await tester.tap(find.byTooltip('播放设置').hitTestable());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(
        find.descendant(
          of: find.byType(BottomSheet),
          matching: find.text('播放设置'),
        ),
        findsOneWidget,
      );
      expect(opens(), 1);
      await close(tester);
    });

    testWidgets('控制层收起时操作栏一起收起，单击画面再唤出（与全屏一致）', (WidgetTester tester) async {
      await pumpPlayer(tester, _innerLandscape);
      await setFold(tester, HingeStatus.fullyOpen, _innerLandscape);
      await videoSize(tester, 1920, 1080);
      await showControls(tester, const Offset(150, 330));
      expect(rail, findsOneWidget);
      await tester.pump(const Duration(seconds: 4));
      expect(opacity(tester), 0);
      expect(rail, findsNothing);
      await showControls(tester, const Offset(150, 330));
      expectRailBesidePicture(tester, left: _pictureWidth, reason: '再唤出');
      await close(tester);
    });
  });

  group('让开系统的角落（竖栏顶部的状态栏 / 灵动岛）', () {
    final Drama long = _drama(
      description: _longSynopsis,
      title: '闪婚老公是财阀之这个标题长到一定会换行再换行为止',
      tags: const <String>['甜宠', '逆袭', '先婚后爱', '豪门总裁', '破镜重圆'],
    );
    for (final _Strip strip in <_Strip>[_Strip.right, _Strip.left]) {
      for (final double? cluster in <double?>[null, 170, 250]) {
        final String name =
            '竖栏在${strip == _Strip.left ? '左' : '右'}、'
            '状态区${cluster == null ? '数据没到（按 170）' : ' ${cluster.round()}'}';
        testWidgets('$name：滚到顶时文字与控件都不进角落，选集用满整列', (WidgetTester tester) async {
          final Rect zone = corner(strip, cluster ?? 170);
          for (final (String content, Drama drama, int count)
              in <(String, Drama, int)>[
                ('短内容', mockHero, 3),
                ('无简介无标签', _drama(description: '', tags: const <String>[]), 3),
                ('长内容', long, 120),
              ]) {
            created.clear();
            await pumpPlayer(
              tester,
              _innerLandscape,
              strip: strip,
              drama: drama,
              playback: _ManyEpisodes(count),
            );
            for (final HingeStatus hinge in <HingeStatus>[
              HingeStatus.fullyOpen,
              HingeStatus.partiallyOpen,
            ]) {
              await setFold(
                tester,
                hinge,
                _innerLandscape,
                cluster: cluster,
                strip: strip,
              );
              await settle(tester);
              final String reason = '$content · $hinge';
              expect(tester.takeException(), isNull, reason: reason);
              expect(position(tester).pixels, 0, reason: reason);
              expectClearOf(tester, zone, reason);
              // 标题、操作行在角落旁边，被挤窄；选集在角落下面，用满整列。
              final Rect whole = tester.getRect(column);
              final Rect title = tester.getRect(
                inPanel(find.text(drama.title)),
              );
              expect(title.top, lessThan(zone.bottom), reason: reason);
              expect(
                tester.getRect(inPanel(find.text('选集'))).top,
                greaterThanOrEqualTo(zone.bottom),
                reason: reason,
              );
              final List<Rect> firstRow = <Rect>[
                for (int n = 1; n <= 3; n++)
                  tester.getRect(
                    find
                        .ancestor(
                          of: episode(n),
                          matching: find.byType(Material),
                        )
                        .first,
                  ),
              ];
              expect(firstRow.first.left, whole.left + 16, reason: reason);
              expect(firstRow[1].top, firstRow.first.top, reason: reason);
              final double pitch = firstRow[1].left - firstRow.first.left;
              final int columns = ((whole.width - 32 + 7) / pitch).round();
              expect(
                firstRow.first.left + columns * pitch - 7,
                closeTo(whole.right - 16, 0.01),
                reason: '$reason：网格一直排到面板另一侧',
              );
            }
            await close(tester);
          }
        });
      }
    }

    testWidgets('滚到底：最后一行停在主屏幕指示条之上', (WidgetTester tester) async {
      await pumpPlayer(tester, _innerLandscape, playback: _ManyEpisodes(120));
      await setFold(tester, HingeStatus.fullyOpen, _innerLandscape);
      await videoSize(tester, 1920, 1080);
      await settle(tester);
      position(tester).jumpTo(position(tester).maxScrollExtent);
      await tester.pump();
      final Rect last = tester.getRect(
        find.ancestor(of: episode(120), matching: find.byType(Material)).first,
      );
      expect(last.bottom, lessThanOrEqualTo(669 - 34));
      expect(last.bottom, greaterThan(669 - 34 - 40));
      await close(tester);
    });
  });

  group('其余姿态与平台维持原样', () {
    // 外屏竖着全屏时画面只有 382 点宽，底部控制行原先放不下（音量条被挤
    // 没、末尾两个键溢出）；现在收起音量条，按键都在。
    testWidgets('外屏竖向全屏：底部控制行不溢出，按键一个不少', (WidgetTester tester) async {
      await pumpPlayer(tester, _outerPortrait);
      await setFold(tester, HingeStatus.closed, _outerPortrait);
      await videoSize(tester, 1080, 1920);
      await toggleFullscreen(tester);
      await showControls(tester, const Offset(140, 270));
      expect(tester.takeException(), isNull);
      for (final String tip in <String>[
        '上一集',
        '暂停',
        '下一集',
        '静音',
        '清晰度',
        '选集',
        '退出全屏',
      ]) {
        final Rect r = tester.getRect(find.byTooltip(tip).hitTestable());
        expect(r.left, greaterThanOrEqualTo(0), reason: tip);
        expect(r.right, lessThanOrEqualTo(466 - _strip), reason: tip);
      }
      expect(find.text('倍速').hitTestable(), findsOneWidget);
      await close(tester);
    });

    for (final (
          String name,
          Size size,
          _Strip strip,
          HingeStatus hinge,
          Rect picture,
        )
        in <(String, Size, _Strip, HingeStatus, Rect)>[
          (
            '外屏竖向',
            _outerPortrait,
            _Strip.right,
            HingeStatus.closed,
            const Rect.fromLTWH(0, 0, 466 - _strip, 678),
          ),
          (
            '外屏横向',
            _outerLandscape,
            _Strip.right,
            HingeStatus.closed,
            const Rect.fromLTWH(0, 0, 678 - _strip, 466),
          ),
          (
            '内屏竖向',
            _innerPortrait,
            _Strip.top,
            HingeStatus.fullyOpen,
            const Rect.fromLTWH(0, 0, 669, 951),
          ),
          (
            '立放',
            _innerPortrait,
            _Strip.top,
            HingeStatus.partiallyOpen,
            const Rect.fromLTWH(0, 0, 669, 951 / 2 - 20),
          ),
          (
            'Split View 半屏',
            _splitHalf,
            _Strip.right,
            HingeStatus.fullyOpen,
            const Rect.fromLTWH(0, 0, 475.5 - _strip, 669),
          ),
        ]) {
      testWidgets('$name：没有面板，画面位置不变，选集仍走弹层', (WidgetTester tester) async {
        await pumpPlayer(tester, size, strip: strip);
        await setFold(tester, hinge, size);
        for (final (int w, int h) in <(int, int)>[(1080, 1920), (1920, 1080)]) {
          await videoSize(tester, w, h);
          expect(tester.takeException(), isNull, reason: '$w x $h');
          expect(panel, findsNothing, reason: '$w x $h');
          expect(tester.getRect(video), picture, reason: '$w x $h');
        }
        await close(tester);
      });
    }

    testWidgets('外屏横向：选集按钮开的是弹层', (WidgetTester tester) async {
      await pumpPlayer(tester, _outerLandscape);
      await setFold(tester, HingeStatus.closed, _outerLandscape);
      await videoSize(tester, 1080, 1920);
      await showControls(tester, const Offset(200, 200));
      await tester.tap(find.byTooltip('选集').hitTestable());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(BottomSheet), findsOneWidget);
      expect(panel, findsNothing);
      await close(tester);
    });

    testWidgets('安卓同样的窗口：没有面板，也不包 PlayerStage', (WidgetTester tester) async {
      await pumpPlayer(
        tester,
        _innerLandscape,
        platform: TargetPlatform.android,
      );
      await videoSize(tester, 1920, 1080);
      expect(panel, findsNothing);
      expect(find.byType(PlayerStage), findsNothing);
      final List<Type> chain = <Type>[];
      tester.element(video).visitAncestorElements((Element e) {
        chain.add(e.widget.runtimeType);
        return e.widget is! Stack;
      });
      expect(chain, <Type>[Center, IgnorePointer, RepaintBoundary, Stack]);
      expect(tester.getRect(video), const Rect.fromLTWH(0, 0, 951, 669));
      await close(tester);
    });
  });
}

/// 分区几何（纯计算）：展平按比例、半折按折痕，竖栏在哪边面板就在哪边，
/// 面板一直到窗口外沿。
void _geometryTests() {
  PlayerStageLayout resolve({
    Size window = _innerLandscape,
    bool duo = true,
    bool folded = false,
    bool fullscreen = false,
    bool panelOpen = true,
    bool left = false,
    double strip = _strip,
    double? fraction = PlayerStageLayout.infoPanelFraction,
    Iterable<Rect> foldRegions = const <Rect>[],
  }) => PlayerStageLayout.resolve(
    window: window,
    duo: duo,
    partiallyFolded: folded,
    fullscreen: fullscreen,
    panelOpen: panelOpen,
    stripOnLeft: left,
    stripWidth: strip,
    flatPanelFraction: fraction,
    foldRegions: foldRegions,
  );

  test('展平：画面窗格 599（画面 515 + 操作栏 84）| 面板 352（窗口的 37%，取整）', () {
    expect(PlayerStageLayout.infoPanelFraction, 0.37);
    final PlayerStageLayout layout = resolve();
    expect(layout.split, isTrue);
    expect(layout.stageRect, const Rect.fromLTRB(0, 0, 599, 669));
    expect(layout.panelRect, const Rect.fromLTRB(599, 0, 951, 669));
    expect(layout.stage, const Size(599, 669));
    expect(layout.videoArea, const Size(599, 669));
    expect(layout.panelGap, 0);
    expect((layout.stageLeft, layout.stageRight), (0, 352));
    // 操作栏那一列在画面窗格里、挨着面板。
    expect(layout.stripInset, 352);
    expect(layout.railRect, const Rect.fromLTRB(515, 0, 599, 669));
  });

  test('展平、竖栏在左：面板 352 | 画面 599', () {
    final PlayerStageLayout layout = resolve(left: true);
    expect(layout.panelRect, const Rect.fromLTRB(0, 0, 352, 669));
    expect(layout.stageRect, const Rect.fromLTRB(352, 0, 951, 669));
    expect((layout.stageLeft, layout.stageRight), (352, 0));
    expect(layout.stage, resolve().stage);
    expect(layout.stripInset, 352);
    expect(layout.railRect, const Rect.fromLTRB(352, 0, 436, 669));
  });

  test('半折：两栏让到折痕两边，面板一直到窗口外沿', () {
    final PlayerStageLayout right = resolve(folded: true);
    expect(right.split, isTrue);
    expect(right.stageRect, const Rect.fromLTRB(0, 0, _creaseLeft, 669));
    expect(right.panelRect, const Rect.fromLTRB(_creaseRight, 0, 951, 669));
    expect(right.panelGap, 40);
    // 操作栏那一列贴着折痕让位带的外沿，不进去。
    expect(
      right.railRect,
      const Rect.fromLTRB(_creaseLeft - 84, 0, _creaseLeft, 669),
    );
    final PlayerStageLayout left = resolve(folded: true, left: true);
    expect(left.panelRect, const Rect.fromLTRB(0, 0, _creaseLeft, 669));
    expect(left.stageRect, const Rect.fromLTRB(_creaseRight, 0, 951, 669));
    expect(left.panelGap, 40);
    expect(
      left.railRect,
      const Rect.fromLTRB(_creaseRight, 0, _creaseRight + 84, 669),
    );
    // 系统报的折痕更宽：两栏各自让到它之外。
    const double cx = 951 / 2;
    final PlayerStageLayout wide = resolve(
      folded: true,
      foldRegions: const <Rect>[Rect.fromLTRB(cx - 36, 0, cx + 28, 669)],
    );
    expect(wide.stageRect.right, cx - 36);
    expect(wide.panelRect.left, cx + 28);
    expect(wide.panelGap, 64);
    expect(wide.railRect.right, cx - 36);
  });

  test('展平时折痕数据不影响按比例的分栏', () {
    const double cx = 951 / 2;
    final PlayerStageLayout layout = resolve(
      foldRegions: const <Rect>[Rect.fromLTRB(cx - 36, 0, cx + 28, 669)],
    );
    expect(layout.stageRect, resolve().stageRect);
    expect(layout.panelRect, resolve().panelRect);
  });

  test('不给比例：展平时也按折痕对半分（看剧流沿用）', () {
    final PlayerStageLayout flat = resolve(fraction: null);
    final PlayerStageLayout folded = resolve(fraction: null, folded: true);
    expect(flat.stageRect, const Rect.fromLTRB(0, 0, _creaseLeft, 669));
    expect(flat.stageRect, folded.stageRect);
    expect(flat.panelRect, folded.panelRect);
    expect(flat.panelGap, 40);
  });

  test('没有面板时操作栏那一列就是窗口边上的竖栏', () {
    for (final PlayerStageLayout layout in <PlayerStageLayout>[
      resolve(fullscreen: true),
      resolve(panelOpen: false),
      resolve(window: _outerLandscape),
    ]) {
      expect(layout.stripInset, 0);
      expect(
        layout.railRect,
        Rect.fromLTRB(
          layout.window.width - 84,
          0,
          layout.window.width,
          layout.window.height,
        ),
      );
    }
    expect(
      resolve(fullscreen: true, left: true).railRect,
      const Rect.fromLTRB(0, 0, 84, 669),
    );
    // 没有竖栏姿态（认出是 Duo 但系统没给侧向安全区）：没有这一列。
    expect(resolve(strip: 0).railRect.width, 0);
    expect(resolve(strip: 0).stageRect, const Rect.fromLTRB(0, 0, 599, 669));
  });

  test('竖栏里归系统的角落：顶部状态区的高度，底部要垫出的高度', () {
    const DuoPose right = DuoPose(onLeft: false, stripWidth: 84);
    const DuoPose left = DuoPose(onLeft: true, stripWidth: 84);
    ReservedRegion occlusion(Rect bounds, {bool active = true}) =>
        ReservedRegion(
          kind: ReservedRegionKind.occlusion,
          bounds: bounds,
          isActive: active,
        );
    ({double top, double bottom}) corner(
      DuoPose pose,
      List<ReservedRegion> regions,
    ) => duoStripCorner(_innerLandscape, pose, regions, bottomInset: 34);
    // 数据没到：按最大高度让位。
    expect(corner(right, const <ReservedRegion>[]), (top: 170.0, bottom: 34.0));
    // 状态区 170 / 实时活动撑到 250。
    for (final double height in <double>[170, 250]) {
      expect(
        corner(right, <ReservedRegion>[
          occlusion(Rect.fromLTWH(951 - 84, 0, 84, height)),
        ]),
        (top: height, bottom: 34.0),
      );
      expect(
        corner(left, <ReservedRegion>[
          occlusion(Rect.fromLTWH(0, 0, 84, height)),
        ]),
        (top: height, bottom: 34.0),
      );
    }
    // 反向横屏：状态区在竖栏底部——顶上没有要让的，底部垫到它之上。
    final ({double top, double bottom}) flipped = corner(left, <ReservedRegion>[
      occlusion(const Rect.fromLTWH(0, 669 - 170, 84, 170)),
    ]);
    expect(flipped.top, 0);
    expect(flipped.bottom, greaterThanOrEqualTo(170));
    // 另一侧的、没生效的遮挡区域不算。
    expect(
      corner(right, <ReservedRegion>[
        occlusion(const Rect.fromLTWH(0, 0, 84, 250)),
        occlusion(const Rect.fromLTWH(951 - 84, 0, 84, 250), active: false),
      ]),
      (top: 170.0, bottom: 34.0),
    );
  });

  test('全屏、收起面板：单画面占满窗口', () {
    for (final bool folded in <bool>[false, true]) {
      final PlayerStageLayout full = resolve(fullscreen: true, folded: folded);
      expect((full.split, full.canSplit), (false, false));
      expect(full.stageRect, Offset.zero & _innerLandscape);
      expect(full.panelRect, Rect.zero);
      expect(full.panelGap, 0);
      final PlayerStageLayout closed = resolve(
        panelOpen: false,
        folded: folded,
      );
      expect((closed.split, closed.canSplit), (false, true));
      expect(closed.stageRect, Offset.zero & _innerLandscape);
      expect(closed.panelRect, Rect.zero);
    }
  });

  test('其余窗口不分栏：外屏、内屏竖向、立放、Split View 半屏、非 Duo', () {
    for (final (Size window, bool folded, bool duo) in <(Size, bool, bool)>[
      (_outerPortrait, false, true),
      (_outerLandscape, false, true),
      (_outerLandscape, true, true),
      (_innerPortrait, false, true),
      (_innerPortrait, true, true),
      (_splitHalf, false, true),
      (_splitHalf, true, true),
      (_innerLandscape, false, false),
      (const Size(1180, 820), false, false),
    ]) {
      final PlayerStageLayout layout = resolve(
        window: window,
        folded: folded,
        duo: duo,
      );
      final String reason = '$window folded=$folded duo=$duo';
      expect(layout.split, isFalse, reason: reason);
      expect(layout.stageRect.width, window.width, reason: reason);
      expect(layout.panelRect, Rect.zero, reason: reason);
      expect(
        layout.tabletop,
        window == _innerPortrait && folded,
        reason: reason,
      );
    }
  });
}

Set<String> _tooltips(WidgetTester tester) => <String>{
  for (final Element e in find.byType(Tooltip).evaluate())
    (e.widget as Tooltip).message ?? '',
};
