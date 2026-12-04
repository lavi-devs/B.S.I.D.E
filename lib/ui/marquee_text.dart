import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../state/providers.dart';

class MarqueeText extends ConsumerStatefulWidget {
  final String text;
  final TextStyle style;
  final double gap;
  final double pixelsPerSecond;
  final Duration pauseDuration;

  const MarqueeText({
    super.key,
    required this.text,
    required this.style,
    this.gap = 44.0,
    this.pixelsPerSecond = 34.0,
    this.pauseDuration = const Duration(milliseconds: 1800),
  });

  @override
  ConsumerState<MarqueeText> createState() => _MarqueeTextState();
}

class _MarqueeTextState extends ConsumerState<MarqueeText> {
  final ScrollController _scrollController = ScrollController();
  int _loopToken = 0;
  double _lastScrollDistance = 0.0;

  @override
  void didUpdateWidget(covariant MarqueeText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text || oldWidget.style != widget.style) {
      _stopLoop();
    }
  }

  void _stopLoop() {
    _loopToken++;
    _lastScrollDistance = 0.0;
    if (_scrollController.hasClients) {
      _scrollController.jumpTo(0.0);
    }
  }

  @override
  void dispose() {
    _loopToken++;
    _scrollController.dispose();
    super.dispose();
  }

  void _ensureLoopRunning(double scrollDistance) {
    if ((scrollDistance - _lastScrollDistance).abs() < 1.0) return;
    _lastScrollDistance = scrollDistance;
    final token = ++_loopToken;

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      while (mounted && token == _loopToken) {
        if (!_scrollController.hasClients) {
          await Future.delayed(const Duration(milliseconds: 120));
          continue;
        }

        _scrollController.jumpTo(0.0);
        await Future.delayed(widget.pauseDuration);
        if (!mounted || token != _loopToken || !_scrollController.hasClients) break;

        final double maxScroll = _scrollController.position.maxScrollExtent;
        if (maxScroll <= 1.0) break;

        final double target = scrollDistance.clamp(0.0, maxScroll);
        final int durationMs = ((target / widget.pixelsPerSecond) * 1000).round().clamp(800, 30000);

        try {
          await _scrollController.animateTo(
            target,
            duration: Duration(milliseconds: durationMs),
            curve: Curves.linear,
          );
        } catch (_) {
          break;
        }
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(appSettingsProvider);

    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) {
        if (!settings.enableMarquee) {
          if (_lastScrollDistance != 0.0) {
            _stopLoop();
          }
          return Text(
            widget.text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: widget.style,
          );
        }

        final textDirection = Directionality.of(context);
        final textScaler = MediaQuery.textScalerOf(context);

        return LayoutBuilder(
          builder: (context, constraints) {
            final maxWidth = constraints.maxWidth;
            if (!maxWidth.isFinite || maxWidth <= 0) {
              return Text(
                widget.text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: widget.style,
              );
            }

            final painter = TextPainter(
              text: TextSpan(text: widget.text, style: widget.style),
              maxLines: 1,
              textDirection: textDirection,
              textScaler: textScaler,
            )..layout();

            final textWidth = painter.width;
            if (textWidth <= maxWidth) {
              if (_lastScrollDistance != 0.0) {
                _stopLoop();
              }
              return SizedBox(
                width: maxWidth,
                child: Text(
                  widget.text,
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.clip,
                  style: widget.style,
                ),
              );
            }

            final scrollDistance = textWidth + widget.gap;
            _ensureLoopRunning(scrollDistance);

            return SizedBox(
              width: maxWidth,
              child: ShaderMask(
                shaderCallback: (rect) {
                  return const LinearGradient(
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                    colors: [
                      Colors.transparent,
                      Colors.white,
                      Colors.white,
                      Colors.transparent,
                    ],
                    stops: [0.0, 0.03, 0.92, 1.0],
                  ).createShader(rect);
                },
                blendMode: BlendMode.dstIn,
                child: SingleChildScrollView(
                  controller: _scrollController,
                  scrollDirection: Axis.horizontal,
                  physics: const NeverScrollableScrollPhysics(),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(widget.text, maxLines: 1, softWrap: false, style: widget.style),
                      SizedBox(width: widget.gap),
                      Text(widget.text, maxLines: 1, softWrap: false, style: widget.style),
                      SizedBox(width: widget.gap),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}