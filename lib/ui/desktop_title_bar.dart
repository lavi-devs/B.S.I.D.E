import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:window_manager/window_manager.dart';
import '../services/app_localizations.dart';
import '../state/providers.dart';

class DesktopTitleBar extends ConsumerStatefulWidget {
  final bool isSettingsOpen;
  final VoidCallback onSettingsPressed;
  final TextEditingController searchController;
  final FocusNode searchFocusNode;
  final ValueChanged<String> onSearchChanged;
  final VoidCallback onSearchTap;
  final VoidCallback onClearSearch;
  final bool canGoBack;
  final bool canGoForward;
  final VoidCallback onBack;
  final VoidCallback onForward;

  const DesktopTitleBar({
    super.key,
    required this.isSettingsOpen,
    required this.onSettingsPressed,
    required this.searchController,
    required this.searchFocusNode,
    required this.onSearchChanged,
    required this.onSearchTap,
    required this.onClearSearch,
    required this.canGoBack,
    required this.canGoForward,
    required this.onBack,
    required this.onForward,
  });

  @override
  ConsumerState<DesktopTitleBar> createState() => _DesktopTitleBarState();
}

class _DesktopTitleBarState extends ConsumerState<DesktopTitleBar> with WindowListener {
  bool _isMaximized = false;

  @override
  void initState() {
    super.initState();
    windowManager.addListener(this);
    _syncMaximizedState();
  }

  @override
  void dispose() {
    windowManager.removeListener(this);
    super.dispose();
  }

  Future<void> _syncMaximizedState() async {
    final max = await windowManager.isMaximized();
    if (mounted && max != _isMaximized) {
      setState(() => _isMaximized = max);
    }
  }

  @override
  void onWindowMaximize() {
    if (mounted) setState(() => _isMaximized = true);
  }

  @override
  void onWindowUnmaximize() {
    if (mounted) setState(() => _isMaximized = false);
  }

  Future<void> _toggleMaximize() async {
    if (await windowManager.isMaximized()) {
      await windowManager.unmaximize();
    } else {
      await windowManager.maximize();
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(appSettingsProvider);
    final accent = Theme.of(context).colorScheme.primary;

    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) {
        final lang = settings.language;

        return Container(
          height: 48,
          color: Colors.black,
          child: LayoutBuilder(
            builder: (context, constraints) {
              const double rightControlsWidth = 46.0 * 4 + 12.0;
              final double maxCenteredSearchWidth =
                  (constraints.maxWidth - (rightControlsWidth * 2)).clamp(180.0, 420.0);

              return Stack(
                children: [
                  Positioned.fill(
                    child: GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onDoubleTap: _toggleMaximize,
                      child: const DragToMoveArea(
                        child: SizedBox.expand(),
                      ),
                    ),
                  ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Padding(
                      padding: const EdgeInsets.only(left: 10),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _NavArrowButton(
                            tooltip: AppStrings.t(lang, 'nav_back'),
                            icon: Icons.chevron_left,
                            enabled: widget.canGoBack,
                            onPressed: widget.onBack,
                          ),
                          const SizedBox(width: 4),
                          _NavArrowButton(
                            tooltip: AppStrings.t(lang, 'nav_forward'),
                            icon: Icons.chevron_right,
                            enabled: widget.canGoForward,
                            onPressed: widget.onForward,
                          ),
                        ],
                      ),
                    ),
                  ),
                  Align(
                    alignment: Alignment.center,
                    child: SizedBox(
                      width: maxCenteredSearchWidth,
                      height: 34,
                      child: ValueListenableBuilder<TextEditingValue>(
                        valueListenable: widget.searchController,
                        builder: (context, value, _) {
                          return TextField(
                            controller: widget.searchController,
                            focusNode: widget.searchFocusNode,
                            onTap: widget.onSearchTap,
                            onChanged: widget.onSearchChanged,
                            style: const TextStyle(color: Colors.white, fontSize: 13),
                            decoration: InputDecoration(
                              hintText: AppStrings.t(lang, 'search_hint'),
                              hintStyle: const TextStyle(color: Colors.grey, fontSize: 13),
                              prefixIcon: const Icon(Icons.search, size: 18, color: Colors.grey),
                              suffixIcon: value.text.isNotEmpty
                                  ? IconButton(
                                      tooltip: AppStrings.t(lang, 'clear_search'),
                                      padding: EdgeInsets.zero,
                                      icon: const Icon(Icons.close, size: 16, color: Colors.grey),
                                      onPressed: widget.onClearSearch,
                                    )
                                  : null,
                              filled: true,
                              fillColor: const Color(0xFF1F1F1F),
                              contentPadding:
                                  const EdgeInsets.symmetric(vertical: 0, horizontal: 12),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(20),
                                borderSide: BorderSide.none,
                              ),
                              focusedBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(20),
                                borderSide: BorderSide(color: accent, width: 1.2),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _TitleBarIconButton(
                          tooltip: AppStrings.t(lang, 'settings_short'),
                          icon: Icons.settings,
                          iconSize: 18,
                          iconColor: widget.isSettingsOpen ? accent : Colors.grey[300]!,
                          onPressed: widget.onSettingsPressed,
                        ),
                        const SizedBox(width: 4),
                        _TitleBarIconButton(
                          tooltip: AppStrings.t(lang, 'minimize'),
                          icon: Icons.remove,
                          iconSize: 18,
                          iconColor: Colors.grey[300]!,
                          onPressed: () => windowManager.minimize(),
                        ),
                        _TitleBarIconButton(
                          tooltip: _isMaximized
                              ? AppStrings.t(lang, 'restore')
                              : AppStrings.t(lang, 'maximize'),
                          icon: _isMaximized ? Icons.filter_none : Icons.crop_square,
                          iconSize: _isMaximized ? 14 : 16,
                          iconColor: Colors.grey[300]!,
                          onPressed: _toggleMaximize,
                        ),
                        _TitleBarIconButton(
                          tooltip: AppStrings.t(lang, 'close'),
                          icon: Icons.close,
                          iconSize: 18,
                          iconColor: Colors.grey[300]!,
                          hoverColor: const Color(0xFFE81123),
                          hoverIconColor: Colors.white,
                          onPressed: () => windowManager.close(),
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        );
      },
    );
  }
}

class _NavArrowButton extends StatefulWidget {
  final String tooltip;
  final IconData icon;
  final bool enabled;
  final VoidCallback onPressed;

  const _NavArrowButton({
    required this.tooltip,
    required this.icon,
    required this.enabled,
    required this.onPressed,
  });

  @override
  State<_NavArrowButton> createState() => _NavArrowButtonState();
}

class _NavArrowButtonState extends State<_NavArrowButton> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: widget.tooltip,
      waitDuration: const Duration(milliseconds: 500),
      child: MouseRegion(
        cursor: widget.enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
        onEnter: (_) => setState(() => _isHovered = true),
        onExit: (_) => setState(() => _isHovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.enabled ? widget.onPressed : null,
          child: Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: (widget.enabled && _isHovered)
                  ? Colors.white.withValues(alpha: 0.14)
                  : const Color(0xFF161616),
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            child: Icon(
              widget.icon,
              size: 20,
              color: widget.enabled ? Colors.white : Colors.grey[700],
            ),
          ),
        ),
      ),
    );
  }
}

class _TitleBarIconButton extends StatefulWidget {
  final String tooltip;
  final IconData icon;
  final double iconSize;
  final Color iconColor;
  final Color? hoverColor;
  final Color? hoverIconColor;
  final VoidCallback onPressed;

  const _TitleBarIconButton({
    required this.tooltip,
    required this.icon,
    required this.iconSize,
    required this.iconColor,
    required this.onPressed,
    this.hoverColor,
    this.hoverIconColor,
  });

  @override
  State<_TitleBarIconButton> createState() => _TitleBarIconButtonState();
}

class _TitleBarIconButtonState extends State<_TitleBarIconButton> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: widget.tooltip,
      waitDuration: const Duration(milliseconds: 500),
      child: MouseRegion(
        onEnter: (_) => setState(() => _isHovered = true),
        onExit: (_) => setState(() => _isHovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onPressed,
          child: Container(
            width: 46,
            height: double.infinity,
            color: _isHovered
                ? (widget.hoverColor ?? Colors.white.withValues(alpha: 0.1))
                : Colors.transparent,
            alignment: Alignment.center,
            child: Icon(
              widget.icon,
              size: widget.iconSize,
              color: _isHovered
                  ? (widget.hoverIconColor ?? widget.iconColor)
                  : widget.iconColor,
            ),
          ),
        ),
      ),
    );
  }
}