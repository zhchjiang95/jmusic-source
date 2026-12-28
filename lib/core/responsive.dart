import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// 响应式屏幕尺寸分类
enum ScreenSizeClass {
  /// 手机竖屏 / 极窄窗口（< 600px）
  compact,

  /// 平板竖屏 / 大屏手机横屏 / 桌面窄窗（600px ~ 899px）
  medium,

  /// 桌面宽窗 / 平板横屏（>= 900px）
  expanded,
}

/// 统一的多平台与响应式断点扩展
extension ResponsiveContext on BuildContext {
  Size get screenSize => MediaQuery.sizeOf(this);
  double get screenWidth => screenSize.width;
  double get screenHeight => screenSize.height;
  EdgeInsets get safePadding => MediaQuery.paddingOf(this);

  ScreenSizeClass get screenSizeClass {
    final w = screenWidth;
    if (w < 600) return ScreenSizeClass.compact;
    if (w < 900) return ScreenSizeClass.medium;
    return ScreenSizeClass.expanded;
  }

  /// 是否为紧凑手机尺寸（< 600px）
  bool get isCompact => screenWidth < 600;

  /// 是否为中等尺寸（600 ~ 899px）
  bool get isMedium => screenWidth >= 600 && screenWidth < 900;

  /// 是否为宽屏尺寸（>= 900px）
  bool get isExpanded => screenWidth >= 900;

  /// 是否为移动操作系统（iOS / Android）
  bool get isMobilePlatform => !kIsWeb && (Platform.isIOS || Platform.isAndroid);

  /// 是否为桌面操作系统（macOS / Windows / Linux）
  bool get isDesktopPlatform =>
      !kIsWeb && (Platform.isMacOS || Platform.isWindows || Platform.isLinux);

  /// 是否为 macOS 桌面沉浸式窗口（需要避让左上角红黄绿交通灯）
  bool get isMacOSWindow => !kIsWeb && Platform.isMacOS;

  /// 是否按触屏交互模式运行（禁用鼠标悬停自动隐藏等纯桌面行为）
  bool get isTouchInteraction => isMobilePlatform;

  /// 计算自适应弹窗宽度（桌面不超 [preferred]，小屏留左右 24px 边距）
  double adaptiveDialogWidth(double preferred) {
    final maxAllowed = (screenWidth - 32).clamp(240.0, preferred);
    return maxAllowed;
  }

  /// 计算自适应弹窗最大高度（默认不超过可视高度的 85%）
  double adaptiveDialogMaxHeight([double ratio = 0.85]) {
    return (screenHeight * ratio).clamp(280.0, 900.0);
  }
}

/// 次级页面居中最大宽度容器（宽屏居中优雅限宽，窄屏铺满并保留底部安全区）
class CenteredContentConstraint extends StatelessWidget {
  final Widget child;
  final double maxWidth;
  final bool safeBottom;

  const CenteredContentConstraint({
    super.key,
    required this.child,
    this.maxWidth = 920,
    this.safeBottom = true,
  });

  @override
  Widget build(BuildContext context) {
    Widget content = Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: child,
      ),
    );
    if (safeBottom) {
      content = SafeArea(top: false, child: content);
    }
    return content;
  }
}
