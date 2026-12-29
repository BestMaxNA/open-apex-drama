import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

/// 从屏幕左边缘向右滑返回（iOS 的系统习惯）。
///
/// 给不是 Cupertino 路由、页面内又有自己的横滑手势的页面用：播放页用淡入
/// 路由，没有系统的边缘返回，整个画面的横滑都是拖动调进度，从边缘右滑也
/// 被当成调进度。
///
/// 做法与 Flutter 的 Cupertino 路由相同：在左边缘叠一条只认横向拖动的
/// 区域。它在子树之上，先进手势竞技场，所以边缘起手的横滑归它；点按和
/// 竖滑照常落到底下。没有跟手的转场，松手时滑得够远或够快就调 [onBack]。
class EdgeSwipeBack extends StatefulWidget {
  const EdgeSwipeBack({
    super.key,
    required this.enabled,
    required this.onBack,
    required this.child,
  });

  /// 关掉时不占手势，边缘横滑归子树。
  final bool enabled;

  final VoidCallback onBack;

  final Widget child;

  /// 边缘区域的宽度；左侧有安全区时取安全区的宽度（与系统一致）。
  static const double edgeWidth = 20;

  /// 松手时至少滑出这么远才算返回。
  static const double minDistance = 40;

  /// 或者松手时向右甩得这么快。
  static const double minFlingVelocity = 300;

  @override
  State<EdgeSwipeBack> createState() => _EdgeSwipeBackState();
}

class _EdgeSwipeBackState extends State<EdgeSwipeBack> {
  late final HorizontalDragGestureRecognizer _recognizer;
  double _dragged = 0;

  @override
  void initState() {
    super.initState();
    _recognizer = HorizontalDragGestureRecognizer(debugOwner: this)
      ..onStart = (_) {
        _dragged = 0;
      }
      ..onUpdate = (DragUpdateDetails details) {
        _dragged += details.primaryDelta ?? 0;
      }
      ..onEnd = _handleDragEnd
      ..onCancel = () {
        _dragged = 0;
      };
  }

  @override
  void dispose() {
    _recognizer.dispose();
    super.dispose();
  }

  void _handleDragEnd(DragEndDetails details) {
    final double dragged = _dragged;
    _dragged = 0;
    final double velocity = details.velocity.pixelsPerSecond.dx;
    // 滑回去了、或者松手时正往回甩：不算。
    if (dragged <= 0 || velocity < -EdgeSwipeBack.minFlingVelocity) {
      return;
    }
    if (dragged >= EdgeSwipeBack.minDistance ||
        velocity >= EdgeSwipeBack.minFlingVelocity) {
      widget.onBack();
    }
  }

  void _handlePointerDown(PointerDownEvent event) {
    if (widget.enabled) {
      _recognizer.addPointer(event);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.passthrough,
      children: <Widget>[
        widget.child,
        Positioned(
          left: 0,
          top: 0,
          bottom: 0,
          width: math.max(
            MediaQuery.paddingOf(context).left,
            EdgeSwipeBack.edgeWidth,
          ),
          child: Listener(
            onPointerDown: _handlePointerDown,
            behavior: HitTestBehavior.translucent,
          ),
        ),
      ],
    );
  }
}
