import 'package:flutter/material.dart';
import 'package:superhut/core/ui/app_loading_indicator.dart';
import 'package:superhut/core/ui/apple_glass.dart';
import 'package:superhut/core/ui/color_scheme_ext.dart';
import 'package:superhut/pages/health/health_score_models.dart';

/// 等级配色：背景是弱化色，文字是强调色。
class HealthLevelColors {
  const HealthLevelColors({required this.foreground, required this.background});

  final Color foreground;
  final Color background;
}

/// 按等级色调取色；深色模式下把强调色向白色提亮，避免压在深底上看不清。
HealthLevelColors healthLevelColors(ColorScheme scheme, HealthLevelTone tone) {
  Color base;
  switch (tone) {
    case HealthLevelTone.excellent:
      base = const Color(0xFF0E8C86);
    case HealthLevelTone.good:
      base = const Color(0xFF2E7D32);
    case HealthLevelTone.pass:
      base = const Color(0xFFB26A00);
    case HealthLevelTone.fail:
      base = scheme.error;
    case HealthLevelTone.unknown:
      base = scheme.onSurfaceVariant;
  }
  if (scheme.brightness == Brightness.dark) {
    base = Color.lerp(base, Colors.white, 0.35) ?? base;
  }
  return HealthLevelColors(
    foreground: base,
    background: base.withValues(alpha: 0.14),
  );
}

/// 等级胶囊标签。
class HealthLevelBadge extends StatelessWidget {
  const HealthLevelBadge({super.key, required this.level, this.score});

  final String level;
  final double? score;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final String text = level.trim().isEmpty ? '未评级' : level.trim();
    final HealthLevelColors colors = healthLevelColors(
      scheme,
      healthLevelTone(score: score, level: level),
    );

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: colors.background,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: colors.foreground,
        ),
      ),
    );
  }
}

/// 体测主题色：入口图标、卡片渐变与边框、趋势卡折线共用一个 accent。
const Color kHealthAccent = Color(0xFF0E8C86);

/// 内容层玻璃卡：对齐考试安排页的卡片语言，玻璃模糊 + 白→体测绿淡渐变 + 细边框。
/// [hero] 用于总览大卡（更大圆角）；内容卡与列表卡用 list 风格。
class HealthCard extends StatelessWidget {
  const HealthCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(20),
    this.hero = false,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  /// 总览大卡用 hero 风格（更大圆角），默认内容卡用 list 风格。
  final bool hero;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final bool dark = scheme.isDarkMode;
    return GlassPanel(
      style: hero ? GlassPanelStyle.hero : GlassPanelStyle.list,
      borderRadius: BorderRadius.circular(hero ? 28 : 24),
      padding: padding,
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: <Color>[
          scheme.floatingSurfaceStrong,
          kHealthAccent.withValues(alpha: dark ? 0.10 : 0.04),
        ],
      ),
      borderColor: kHealthAccent.withValues(alpha: dark ? 0.16 : 0.10),
      child: child,
    );
  }
}

/// 卡片内的小标题行。
class HealthSectionHeader extends StatelessWidget {
  const HealthSectionHeader({super.key, required this.title, this.trailing});

  final String title;
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Row(
      children: <Widget>[
        Text(
          title,
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            color: scheme.onSurface,
          ),
        ),
        const Spacer(),
        if (trailing != null)
          Text(
            trailing!,
            style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
          ),
      ],
    );
  }
}

/// 玻璃顶栏悬浮高度：安全区 + 按钮行 + 呼吸间距。
/// 对齐上游 glassTopInset 的语义，本仓库按浮动按钮布局自行计算。
double healthTopInset(BuildContext context) =>
    MediaQuery.paddingOf(context).top + 64;

/// 顶栏玻璃图标按钮（返回 / 刷新），样式对齐各功能页的浮动返回按钮。
class HealthGlassIconButton extends StatelessWidget {
  const HealthGlassIconButton({
    super.key,
    required this.icon,
    required this.semanticLabel,
    this.tooltip,
    this.onPressed,
  });

  final IconData icon;
  final String semanticLabel;
  final String? tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final Widget button = GlassPanel(
      style: GlassPanelStyle.floating,
      blur: 16,
      borderRadius: BorderRadius.circular(20),
      padding: EdgeInsets.zero,
      onTap: onPressed,
      child: SizedBox(
        width: 48,
        height: 48,
        child: Icon(
          icon,
          size: 22,
          color:
              onPressed == null
                  ? Theme.of(
                    context,
                  ).colorScheme.onSurface.withValues(alpha: 0.4)
                  : Theme.of(context).colorScheme.onSurface,
        ),
      ),
    );
    if (tooltip == null) {
      return Semantics(label: semanticLabel, button: true, child: button);
    }
    return Semantics(
      label: semanticLabel,
      button: true,
      child: Tooltip(message: tooltip!, child: button),
    );
  }
}

/// 页内状态视图：加载 / 错误 / 空态共用的图标 + 标题 + 描述卡。
/// 对齐上游 AuthStatusView 的语义，本模块内自带实现，不引入上游共享组件。
class HealthStatusView extends StatelessWidget {
  const HealthStatusView({
    super.key,
    required this.icon,
    required this.title,
    required this.description,
    this.showProgress = false,
    this.isError = false,
    this.actions = const <Widget>[],
  });

  final IconData icon;
  final String title;
  final String description;
  final bool showProgress;
  final bool isError;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final Color iconColor = isError ? scheme.error : scheme.onSurfaceVariant;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: (isError
                        ? scheme.errorContainer
                        : scheme.primaryContainer)
                    .withValues(alpha: 0.6),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 34, color: iconColor),
            ),
            const SizedBox(height: 20),
            if (showProgress) ...<Widget>[
              AppLoadingIndicator(color: scheme.primary, size: 36),
              const SizedBox(height: 16),
            ],
            Text(
              title,
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w600,
                color: scheme.onSurface,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              description,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                height: 1.5,
                color: scheme.onSurfaceVariant,
              ),
            ),
            if (actions.isNotEmpty) ...<Widget>[
              const SizedBox(height: 20),
              Wrap(
                spacing: 12,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: actions,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
