import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../services/app_localizations.dart';
import '../services/app_settings_service.dart';
import '../services/equalizer_model.dart';

String _presetLabel(AppLanguage lang, EqPreset preset) {
  switch (preset) {
    case EqPreset.flat:
      return AppStrings.t(lang, 'eq_preset_flat');
    case EqPreset.bassBoost:
      return AppStrings.t(lang, 'eq_preset_bass');
    case EqPreset.vocal:
      return AppStrings.t(lang, 'eq_preset_vocal');
    case EqPreset.rock:
      return AppStrings.t(lang, 'eq_preset_rock');
    case EqPreset.pop:
      return AppStrings.t(lang, 'eq_preset_pop');
    case EqPreset.electronic:
      return AppStrings.t(lang, 'eq_preset_electronic');
    case EqPreset.custom:
      return AppStrings.t(lang, 'eq_preset_custom');
  }
}

String _formatHz(double hz) {
  if (hz >= 1000) {
    final k = hz / 1000;
    final text = k.toStringAsFixed(k >= 10 || k == k.roundToDouble() ? 0 : 1);
    return '$text kHz';
  }
  return '${hz.round()} Hz';
}

/// "+4.5" / "-3" / "0": entero si no tiene decimales.
String _formatNumber(double v) {
  final text = v == v.roundToDouble() ? v.round().toString() : v.toStringAsFixed(1);
  return v > 0 ? '+$text' : text;
}

String _formatDbValue(double v) => '${v > 0 ? '+' : ''}${v.toStringAsFixed(1)} dB';

/// Tarjeta del ecualizador gráfico: selector de preset, botón Restablecer y
/// curva interactiva con 6 nodos arrastrables. Siempre muestra el gráfico; si el
/// ecualizador está apagado se atenúa y no responde al tacto.
class EqualizerCard extends StatefulWidget {
  final AppSettingsService settings;
  final Color accent;

  const EqualizerCard({super.key, required this.settings, required this.accent});

  @override
  State<EqualizerCard> createState() => _EqualizerCardState();
}

class _EqualizerCardState extends State<EqualizerCard> {
  static const double _graphHeight = 220;

  int? _activeIndex;
  bool _dragging = false;

  void _setActive(int? index) {
    if (_activeIndex == index) return;
    setState(() => _activeIndex = index);
  }

  void _preview(_EqGeometry g, int index, double dy) {
    widget.settings.previewEqBandGain(index, g.dbOfY(dy));
  }

  void _finish() {
    _dragging = false;
    unawaited(widget.settings.commitEqualizer());
    _setActive(null);
  }

  Widget _buildHeader(AppLanguage lang, EqualizerSettings eq) {
    final settings = widget.settings;
    return Wrap(
      spacing: 10,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          AppStrings.t(lang, 'eq_presets'),
          style: const TextStyle(color: Colors.grey, fontSize: 13),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: const Color(0xFF2A2A2A),
            borderRadius: BorderRadius.circular(10),
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<EqPreset>(
              value: eq.preset,
              isDense: true,
              dropdownColor: const Color(0xFF282828),
              style: const TextStyle(color: Colors.white, fontSize: 13),
              items: [
                for (final preset in EqPreset.values)
                  DropdownMenuItem(
                    value: preset,
                    child: Text(_presetLabel(lang, preset)),
                  ),
              ],
              onChanged: (v) {
                if (v != null) settings.setEqPreset(v);
              },
            ),
          ),
        ),
        OutlinedButton(
          onPressed: settings.resetEqualizer,
          style: OutlinedButton.styleFrom(
            shape: const StadiumBorder(),
            foregroundColor: Colors.white,
            side: const BorderSide(color: Color(0xFF4A4A4A)),
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.symmetric(horizontal: 14),
          ),
          child: Text(AppStrings.t(lang, 'eq_reset'), style: const TextStyle(fontSize: 13)),
        ),
      ],
    );
  }

  Widget _buildGraph(EqualizerSettings eq) {
    final settings = widget.settings;
    final minDb = settings.eqMinDb;
    final maxDb = settings.eqMaxDb;
    final gains = eq.visualGains(minDb: minDb, maxDb: maxDb);

    return SizedBox(
      height: _graphHeight,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final g = _EqGeometry(
            size: Size(constraints.maxWidth, _graphHeight),
            minDb: minDb,
            maxDb: maxDb,
          );
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (d) {
              final i = g.nearestIndex(d.localPosition.dx);
              _setActive(i);
              _preview(g, i, d.localPosition.dy);
            },
            onTapUp: (_) {
              if (!_dragging) _finish();
            },
            onTapCancel: () {
              if (!_dragging) _finish();
            },
            onVerticalDragStart: (d) {
              _dragging = true;
              final i = g.nearestIndex(d.localPosition.dx);
              _setActive(i);
              _preview(g, i, d.localPosition.dy);
            },
            onVerticalDragUpdate: (d) {
              final i = _activeIndex;
              if (i != null) _preview(g, i, d.localPosition.dy);
            },
            onVerticalDragEnd: (_) => _finish(),
            onVerticalDragCancel: () {
              if (_dragging) _finish();
            },
            child: CustomPaint(
              size: Size(constraints.maxWidth, _graphHeight),
              painter: _EqGraphPainter(
                geometry: g,
                gains: gains,
                accent: widget.accent,
                activeIndex: _activeIndex,
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildFooter(AppLanguage lang) {
    final profile = widget.settings.eqDeviceProfile;
    final text = profile == null
        ? AppStrings.t(lang, 'eq_profile_pending')
        : AppStrings.t(lang, 'eq_hw_info')
            .replaceAll('{n}', '${profile.bandCount}')
            .replaceAll('{min}', _formatNumber(profile.minDb))
            .replaceAll('{max}', _formatNumber(profile.maxDb));
    return Text(
      text,
      style: const TextStyle(color: Colors.grey, fontSize: 11),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = widget.settings;
    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) {
        final lang = settings.language;
        final eq = settings.equalizer;
        return AnimatedOpacity(
          duration: const Duration(milliseconds: 160),
          opacity: eq.enabled ? 1.0 : 0.4,
          child: IgnorePointer(
            ignoring: !eq.enabled,
            child: Container(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
              decoration: BoxDecoration(
                color: const Color(0xFF1F1F1F),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0xFF2E2E2E)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildHeader(lang, eq),
                  const SizedBox(height: 14),
                  _buildGraph(eq),
                  const SizedBox(height: 8),
                  _buildFooter(lang),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Geometría compartida entre el pintado y el tacto (columnas, ejes y conversión dB ↔ píxeles).
class _EqGeometry {
  final Size size;
  final double minDb;
  final double maxDb;
  late final double axisWidth;
  late final Rect plot;

  _EqGeometry({required this.size, required this.minDb, required this.maxDb}) {
    axisWidth = size.width < 300 ? 40.0 : 48.0;
    plot = Rect.fromLTRB(axisWidth, 16, size.width - 10, size.height - 26);
  }

  int get bands => kEqVisualHz.length;
  double get columnWidth => plot.width / bands;

  double xOf(int i) => plot.left + columnWidth * (i + 0.5);

  double yOf(double db) {
    final t = (db - minDb) / (maxDb - minDb);
    return plot.bottom - t.clamp(0.0, 1.0) * plot.height;
  }

  double dbOfY(double y) {
    final t = ((plot.bottom - y) / plot.height).clamp(0.0, 1.0);
    return minDb + t * (maxDb - minDb);
  }

  int nearestIndex(double x) {
    final i = ((x - plot.left) / columnWidth).floor();
    return i.clamp(0, bands - 1);
  }
}

class _EqGraphPainter extends CustomPainter {
  final _EqGeometry geometry;
  final List<double> gains;
  final Color accent;
  final int? activeIndex;

  _EqGraphPainter({
    required this.geometry,
    required this.gains,
    required this.accent,
    required this.activeIndex,
  });

  /// Dibuja [text] en una sola línea, reduciéndolo si no cabe en [maxWidth].
  /// [alignX]: 0.5 centra en [x], 1.0 alinea a la derecha de [x].
  void _drawText(
    Canvas canvas,
    String text,
    double x,
    double y,
    TextStyle style, {
    required double maxWidth,
    double alignX = 0.5,
  }) {
    final tp = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    final scale = tp.width > maxWidth && tp.width > 0 ? maxWidth / tp.width : 1.0;
    canvas.save();
    canvas.translate(x - tp.width * scale * alignX, y - tp.height * scale / 2);
    canvas.scale(scale);
    tp.paint(canvas, Offset.zero);
    canvas.restore();
  }

  Path _buildCurve(List<Offset> pts) {
    final plot = geometry.plot;
    final path = Path()
      ..moveTo(plot.left, pts.first.dy)
      ..lineTo(pts.first.dx, pts.first.dy);
    double clampY(double y) => y.clamp(plot.top, plot.bottom).toDouble();
    for (var i = 0; i < pts.length - 1; i++) {
      final p0 = pts[i == 0 ? 0 : i - 1];
      final p1 = pts[i];
      final p2 = pts[i + 1];
      final p3 = pts[i + 2 < pts.length ? i + 2 : pts.length - 1];
      // Catmull-Rom → Bézier cúbica. Los puntos de control se limitan al área del
      // gráfico para que la curva nunca salga del rango [minDb, maxDb].
      final c1 = Offset(
        p1.dx + (p2.dx - p0.dx) / 6,
        clampY(p1.dy + (p2.dy - p0.dy) / 6),
      );
      final c2 = Offset(
        p2.dx - (p3.dx - p1.dx) / 6,
        clampY(p2.dy - (p3.dy - p1.dy) / 6),
      );
      path.cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, p2.dx, p2.dy);
    }
    path.lineTo(plot.right, pts.last.dy);
    return path;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final g = geometry;
    final plot = g.plot;
    final n = g.bands;

    // Líneas verticales finas por frecuencia.
    final gridPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.08)
      ..strokeWidth = 1;
    for (var i = 0; i < n; i++) {
      canvas.drawLine(Offset(g.xOf(i), plot.top), Offset(g.xOf(i), plot.bottom), gridPaint);
    }

    // Línea de 0 dB.
    final zeroY = g.yOf(0);
    canvas.drawLine(
      Offset(plot.left, zeroY),
      Offset(plot.right, zeroY),
      Paint()
        ..color = Colors.white.withValues(alpha: 0.22)
        ..strokeWidth = 1,
    );

    // Eje izquierdo.
    const axisStyle = TextStyle(color: Color(0xFF9A9A9A), fontSize: 10);
    final axisMax = axisWidth - 6;
    _drawText(canvas, '${_formatNumber(g.maxDb)} dB', axisMax, plot.top, axisStyle,
        maxWidth: axisMax - 2, alignX: 1.0);
    _drawText(canvas, '${_formatNumber(g.minDb)} dB', axisMax, plot.bottom, axisStyle,
        maxWidth: axisMax - 2, alignX: 1.0);
    if ((zeroY - plot.top).abs() > 14 && (plot.bottom - zeroY).abs() > 14) {
      _drawText(canvas, '0 dB', axisMax, zeroY, axisStyle, maxWidth: axisMax - 2, alignX: 1.0);
    }

    // Frecuencias centradas bajo cada columna (una línea, se reducen si no caben).
    for (var i = 0; i < n; i++) {
      _drawText(
        canvas,
        _formatHz(kEqVisualHz[i]),
        g.xOf(i),
        plot.bottom + 13,
        TextStyle(
          color: i == activeIndex ? Colors.white : const Color(0xFF9A9A9A),
          fontSize: 10,
        ),
        maxWidth: g.columnWidth - 2,
      );
    }

    // Curva suave, relleno degradado y nodos.
    final pts = [for (var i = 0; i < n; i++) Offset(g.xOf(i), g.yOf(gains[i]))];
    final curve = _buildCurve(pts);

    final fill = Path.from(curve)
      ..lineTo(plot.right, plot.bottom)
      ..lineTo(plot.left, plot.bottom)
      ..close();
    canvas.drawPath(
      fill,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [accent.withValues(alpha: 0.38), accent.withValues(alpha: 0.0)],
        ).createShader(plot),
    );
    canvas.drawPath(
      curve,
      Paint()
        ..color = accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

    for (var i = 0; i < n; i++) {
      final active = i == activeIndex;
      if (active) {
        canvas.drawCircle(pts[i], 13, Paint()..color = accent.withValues(alpha: 0.25));
      }
      canvas.drawCircle(pts[i], active ? 8 : 6.5, Paint()..color = Colors.white);
      canvas.drawCircle(
        pts[i],
        active ? 8 : 6.5,
        Paint()
          ..color = accent
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
    }

    // Indicador flotante con el valor exacto.
    final a = activeIndex;
    if (a != null) {
      final label = _formatDbValue(gains[a]);
      final tp = TextPainter(
        text: TextSpan(
          text: label,
          style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout();
      final w = tp.width + 16;
      const h = 24.0;
      var cx = pts[a].dx;
      cx = cx.clamp(w / 2 + 2, size.width - w / 2 - 2).toDouble();
      var cy = pts[a].dy - 28;
      if (cy - h / 2 < 0) cy = pts[a].dy + 28;
      final rect = RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(cx, cy), width: w, height: h),
        const Radius.circular(12),
      );
      canvas.drawRRect(rect, Paint()..color = const Color(0xFF2E2E2E));
      canvas.drawRRect(
        rect,
        Paint()
          ..color = accent
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1,
      );
      tp.paint(canvas, Offset(cx - tp.width / 2, cy - tp.height / 2));
    }
  }

  double get axisWidth => geometry.axisWidth;

  @override
  bool shouldRepaint(covariant _EqGraphPainter old) {
    return old.activeIndex != activeIndex ||
        old.accent != accent ||
        old.geometry.size != geometry.size ||
        old.geometry.minDb != geometry.minDb ||
        old.geometry.maxDb != geometry.maxDb ||
        !listEquals(old.gains, gains);
  }
}
