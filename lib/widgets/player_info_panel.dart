import 'package:flutter/material.dart';

import '../models/drama.dart';
import '../theme/app_colors.dart';

/// 播放页信息面板顶部的剧集信息：剧名、一行概况、简介、标签。
///
/// 只出现在 iPhone Duo 内屏横向的常驻面板里，和下面的选集一起滚动。内容
/// 全部来自 [Drama]，与详情页同一份数据、同一套说法；没有的字段整段不
/// 占位。面板在别的姿态不存在，这些信息仍从详情页看得到。
///
/// 展开态由播放页持有：进出全屏面板会暂时离开树，回来时不该又收起来。
class PlayerInfoHeader extends StatelessWidget {
  const PlayerInfoHeader({
    super.key,
    required this.drama,
    required this.episodeCount,
    required this.synopsisExpanded,
    required this.onToggleSynopsis,
    required this.onCollapse,
    this.panelOnLeft = false,
  });

  final Drama drama;

  /// 实际分集数；还没拉到时传 [Drama.episodes]，0 表示未知。
  final int episodeCount;

  final bool synopsisExpanded;
  final VoidCallback onToggleSynopsis;

  /// 收起整个面板，画面占满窗口。
  final VoidCallback onCollapse;

  /// 面板在窗口左侧（竖栏在左）：收起键的箭头随之朝左。
  final bool panelOnLeft;

  /// 简介收起时最多显示的行数（与桌面详情页一致）。
  static const int collapsedSynopsisLines = 4;

  /// 一行概况的各段：分类、全 N 集、类型、评分、在追。写法照详情页，哪
  /// 一段没有数据就不出现（真实数据常常没有评分与在追数）。
  static List<String> metaOf(Drama drama, int episodeCount) => <String>[
    if (drama.category.trim().isNotEmpty) drama.category.trim(),
    if (episodeCount > 0) '全$episodeCount集',
    if (drama.kind.trim().isNotEmpty) drama.kind.trim(),
    if (drama.rating > 0) '${drama.ratingLabel}分',
    if (drama.viewers.trim().isNotEmpty) drama.viewersLabel,
  ];

  static const TextStyle _metaStyle = TextStyle(
    fontSize: 12,
    height: 1.4,
    color: AppTokens.immersiveTextTertiary,
  );

  @override
  Widget build(BuildContext context) {
    final List<String> meta = metaOf(drama, episodeCount);
    final String synopsis = drama.description.trim();
    final List<String> tags = <String>[
      for (final String tag in drama.tags)
        if (tag.trim().isNotEmpty) tag.trim(),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 10, 6, 0),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                child: Padding(
                  // 首行与收起键的图标对齐。
                  padding: const EdgeInsets.only(top: 11),
                  child: Text(
                    drama.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 17,
                      height: 1.3,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
              IconButton(
                tooltip: '收起面板',
                onPressed: onCollapse,
                icon: Icon(
                  panelOnLeft
                      ? Icons.first_page_rounded
                      : Icons.last_page_rounded,
                  size: 20,
                  color: Colors.white.withValues(alpha: 0.72),
                ),
                constraints: const BoxConstraints.tightFor(
                  width: 44,
                  height: 44,
                ),
              ),
            ],
          ),
        ),
        if (meta.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 6, 18, 0),
            // 平时一行。放不下（系统字号放大、分类名长）时整段换行，不把
            // 一段从中间拆开，也不丢信息；读屏仍读成一句。
            child: Semantics(
              label: meta.join('，'),
              excludeSemantics: true,
              child: Wrap(
                children: <Widget>[
                  for (int i = 0; i < meta.length; i++)
                    Text(
                      i == meta.length - 1 ? meta[i] : '${meta[i]} · ',
                      style: _metaStyle,
                    ),
                ],
              ),
            ),
          ),
        if (synopsis.isNotEmpty)
          _Synopsis(
            text: synopsis,
            expanded: synopsisExpanded,
            onToggle: onToggleSynopsis,
          ),
        if (tags.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 0),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[for (final String tag in tags) _Tag(tag)],
            ),
          ),
      ],
    );
  }
}

/// 简介：默认收起几行，放不下才给「展开简介 / 收起简介」。
class _Synopsis extends StatelessWidget {
  const _Synopsis({
    required this.text,
    required this.expanded,
    required this.onToggle,
  });

  final String text;
  final bool expanded;
  final VoidCallback onToggle;

  static const TextStyle _style = TextStyle(
    fontSize: 13,
    height: 1.6,
    color: AppTokens.immersiveTextSecondary,
  );

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        const Padding(
          padding: EdgeInsets.fromLTRB(18, 20, 18, 0),
          child: Text(
            '简介',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: Colors.white,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 0),
          child: LayoutBuilder(
            builder: (BuildContext context, BoxConstraints box) {
              // 按面板当前宽度与系统字号实测：收起时放得下就不给开关。
              final TextPainter painter = TextPainter(
                text: TextSpan(
                  text: text,
                  style: DefaultTextStyle.of(context).style.merge(_style),
                ),
                maxLines: PlayerInfoHeader.collapsedSynopsisLines,
                textDirection: Directionality.of(context),
                textScaler: MediaQuery.textScalerOf(context),
                locale: Localizations.maybeLocaleOf(context),
              )..layout(maxWidth: box.maxWidth);
              final bool overflows = painter.didExceedMaxLines;
              painter.dispose();
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    text,
                    maxLines: expanded
                        ? null
                        : PlayerInfoHeader.collapsedSynopsisLines,
                    overflow: expanded
                        ? TextOverflow.visible
                        : TextOverflow.ellipsis,
                    style: _style,
                  ),
                  if (overflows)
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        onPressed: onToggle,
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          // 文字小，点击区仍留足 44。
                          minimumSize: const Size(44, 44),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          foregroundColor: AppTokens.immersiveAccentBright,
                        ),
                        child: Text(
                          expanded ? '收起简介' : '展开简介',
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

/// 标签小方块：只读，不可点（详情页的标签同样只是展示）。
class _Tag extends StatelessWidget {
  const _Tag(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(7),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          fontSize: 12,
          height: 1.2,
          color: AppTokens.immersiveTextSecondary,
        ),
      ),
    );
  }
}
