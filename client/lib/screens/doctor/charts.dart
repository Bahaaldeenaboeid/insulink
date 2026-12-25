import 'dart:math';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../models.dart';
import '../../strings.dart';
import '../../widgets.dart';

(Color blue, Color red) _colors(BuildContext c) => Theme.of(c).brightness == Brightness.light
    ? (const Color(0xFF2A78D6), const Color(0xFFD03B3B))
    : (const Color(0xFF5598E7), const Color(0xFFE66767));

/// Every reading as a dot, over time or by hour of the day (FR-16). The dots are the stored readings, nothing is averaged.
class GlucoseChart extends StatelessWidget {
  const GlucoseChart({super.key, required this.readings, required this.limits, this.days, this.unusual = const {}});
  final List<Reading> readings;
  final Limits? limits;
  final int? days; // null = by hour of the day
  final Set<String> unusual;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context), theme = Theme.of(context), scheme = theme.colorScheme, byHour = days == null;
    final (blue, red) = _colors(context);
    final small = theme.textTheme.bodySmall!, ink = scheme.onSurfaceVariant;
    final now = DateTime.now(), l = limits;
    final sorted = [...readings]..sort((a, b) => a.at.compareTo(b.at));
    final maxY = max(300.0, (sorted.map((r) => r.valueMgdl ?? 0).fold(0.0, max) / 100).ceil() * 100.0);
    final minX = byHour ? 0.0 : now.subtract(Duration(days: days!)).millisecondsSinceEpoch.toDouble();
    final maxX = byHour ? 24.0 : now.millisecondsSinceEpoch.toDouble();
    double x(DateTime t) => (byHour ? t.hour + t.minute / 60 : t.millisecondsSinceEpoch.toDouble()).clamp(minX, maxX);

    final spots = [
      for (final r in sorted) FlSpot(x(r.at), r.valueMgdl ?? (r.flag == 'above_range' ? maxY : 0)), // HI at the top, LO at the bottom
    ];
    final order = [for (var i = 0; i < spots.length; i++) i]..sort((a, b) => spots[a].x.compareTo(spots[b].x));
    final plotted = [for (final i in order) spots[i]], shown = [for (final i in order) sorted[i]];
    final meals = [for (final r in sorted) for (final m in r.meals) FlSpot(x(m.at ?? r.at), maxY * 0.02)]
      ..sort((a, b) => a.x.compareTo(b.x));
    bool outside(Reading r) => l == null ? r.valueMgdl == null : l.side(r) != 0;

    HorizontalLine limit(double y, String label) => HorizontalLine(
          y: y,
          color: ink,
          strokeWidth: 1.5,
          dashArray: [6, 4],
          label: HorizontalLineLabel(show: true, alignment: Alignment.topRight, style: small, labelResolver: (_) => '$label ${plain(y)}'),
        );
    Widget legend(Widget mark, String key) => Row(mainAxisSize: MainAxisSize.min, spacing: 6, children: [mark, Text(s(key), style: small)]);
    Widget dot(Color fill, Color ring) => Container(
        width: 11, height: 11, decoration: BoxDecoration(color: fill, shape: BoxShape.circle, border: Border.all(color: ring, width: 2)));

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 12, children: [
          Text(s(byHour ? 'chart_hour' : 'chart_time'), style: theme.textTheme.titleMedium),
          Wrap(spacing: 16, runSpacing: 4, children: [
            legend(dot(blue, blue), 'lg_reading'),
            legend(dot(scheme.surface, red), 'lg_outside'),
            legend(Container(width: 9, height: 9, color: ink), 'lg_meal'),
          ]),
          SizedBox(
            height: 280,
            child: Directionality(
              textDirection: TextDirection.ltr, // time runs left to right in both languages
              child: LineChart(
                duration: Duration.zero,
                LineChartData(
                  minX: minX,
                  maxX: maxX,
                  minY: 0,
                  maxY: maxY,
                  clipData: const FlClipData.none(),
                  borderData: FlBorderData(show: false),
                  gridData: FlGridData(
                      drawVerticalLine: false,
                      horizontalInterval: 100,
                      getDrawingHorizontalLine: (_) => FlLine(color: scheme.outlineVariant, strokeWidth: 1)),
                  extraLinesData: ExtraLinesData(extraLinesOnTop: false, horizontalLines: [
                    if (l != null) ...[limit(l.low, s('s_low')), limit(l.high, s('s_high'))],
                  ]),
                  titlesData: FlTitlesData(
                    topTitles: const AxisTitles(),
                    rightTitles: const AxisTitles(),
                    leftTitles: AxisTitles(
                        sideTitles: SideTitles(
                            showTitles: true, reservedSize: 40, interval: 100, getTitlesWidget: (v, _) => Text(plain(v), style: small))),
                    bottomTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 28,
                        interval: byHour ? 4 : const Duration(days: 1).inMilliseconds * (days! / 7).ceilToDouble(),
                        minIncluded: byHour,
                        maxIncluded: byHour,
                        getTitlesWidget: (v, meta) => SideTitleWidget(
                          meta: meta,
                          child: Text(
                              byHour
                                  ? '${v.toInt()}:00'
                                  : DateFormat('d/M', 'en').format(DateTime.fromMillisecondsSinceEpoch(v.toInt())),
                              style: small),
                        ),
                      ),
                    ),
                  ),
                  lineTouchData: LineTouchData(
                    touchSpotThreshold: 16,
                    distanceCalculator: (a, b) => (a - b).distance,
                    touchTooltipData: LineTouchTooltipData(
                      fitInsideHorizontally: true,
                      fitInsideVertically: true,
                      maxContentWidth: 260,
                      getTooltipColor: (_) => scheme.inverseSurface,
                      getTooltipItems: (touched) => [
                        for (final t in touched)
                          if (t.barIndex != 0 || t != touched.first)
                            null
                          else
                            LineTooltipItem(_describe(context, shown[t.spotIndex]), small.copyWith(color: scheme.onInverseSurface),
                                textDirection: Directionality.of(context)),
                      ],
                    ),
                  ),
                  lineBarsData: [
                    LineChartBarData(
                      spots: plotted,
                      color: byHour ? Colors.transparent : blue.withValues(alpha: 0.35), // by hour: dots of different days
                      barWidth: byHour ? 0 : 2,
                      dotData: FlDotData(
                        getDotPainter: (_, _, _, i) => outside(shown[i])
                            ? FlDotCirclePainter(radius: 5, color: scheme.surface, strokeColor: red, strokeWidth: 2.5)
                            : FlDotCirclePainter(radius: 4.5, color: blue, strokeColor: scheme.surface, strokeWidth: 1.5),
                      ),
                    ),
                    LineChartBarData(
                      spots: meals,
                      color: Colors.transparent,
                      barWidth: 0,
                      dotData: FlDotData(getDotPainter: (_, _, _, _) => FlDotSquarePainter(size: 7, color: ink, strokeWidth: 0)),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ]),
      ),
    );
  }

  String _describe(BuildContext c, Reading r) {
    final s = S.of(c);
    return [
      ltr(r.valueMgdl == null ? r.display : '${plain(r.valueMgdl!)} mg/dL'),
      '${fmtDay(c, r.at)} · ${fmtTime(c, r.at)}',
      s(r.context),
      if (unusual.contains(r.id)) s('unusual'),
      for (final m in r.meals) m.description,
    ].join('\n');
  }
}

/// Share of readings below, within and above the limits.
class LimitShares extends StatelessWidget {
  const LimitShares({super.key, required this.readings, required this.limits});
  final List<Reading> readings;
  final Limits limits;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context), t = Theme.of(context).textTheme, total = readings.length;
    int count(int side) => readings.where((r) => limits.side(r) == side).length;
    final parts = [
      (count(-1), 'below_limits', Icons.arrow_downward, const Color(0xFFD03B3B)),
      (count(0), 'in_limits', Icons.check, const Color(0xFF0CA30C)),
      (count(1), 'above_limits', Icons.arrow_upward, const Color(0xFFEC835A)),
    ];
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 12, children: [
          Row(spacing: 2, children: [
            for (final (n, _, _, color) in parts)
              if (n > 0) Expanded(flex: n, child: Container(height: 16, color: color)),
          ]),
          Wrap(spacing: 32, runSpacing: 12, children: [
            for (final (n, label, icon, color) in parts)
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${(100 * n / total).round()}%', style: t.headlineSmall),
                Row(mainAxisSize: MainAxisSize.min, spacing: 4, children: [Icon(icon, size: 18, color: color), Text('${s(label)} ($n)')]),
              ]),
          ]),
          Text(s('of_readings', {'a': '$total'}), style: t.bodySmall),
        ]),
      ),
    );
  }
}
