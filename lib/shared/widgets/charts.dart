import 'package:material_ui/material_ui.dart';

import '../../core/money/money.dart';

/// Datenreihe für [LineChartView]. Werte in Cent.
class ChartSeries {
  const ChartSeries({required this.label, required this.values, required this.color});
  final String label;
  final List<int> values;
  final Color color;
}

/// Mehrlinien-Diagramm mit Nulllinie, Achsenbeschriftung und Legende.
/// Reine Darstellung – die Werte kommen fertig aus der Domain.
class LineChartView extends StatelessWidget {
  const LineChartView({
    super.key,
    required this.series,
    required this.startLabel,
    required this.endLabel,
    this.height = 220,
    this.markerIndex,
  });

  final List<ChartSeries> series;
  final String startLabel;
  final String endLabel;
  final double height;
  final int? markerIndex;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final all = [for (final s in series) ...s.values];
    if (all.isEmpty) return const SizedBox.shrink();
    var minV = all.reduce((a, b) => a < b ? a : b);
    var maxV = all.reduce((a, b) => a > b ? a : b);
    if (minV > 0) minV = 0;
    if (maxV < 0) maxV = 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: height,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: 84,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(_short(maxV), style: theme.textTheme.labelSmall),
                    Text(_short(minV), style: theme.textTheme.labelSmall),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: CustomPaint(
                  painter: _LinePainter(
                    series: series,
                    minV: minV,
                    maxV: maxV,
                    axis: theme.colorScheme.outlineVariant,
                    marker: theme.colorScheme.tertiary,
                    markerIndex: markerIndex,
                  ),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(left: 90, top: 4),
          child: Row(
            children: [
              Text(startLabel, style: theme.textTheme.labelSmall),
              const Spacer(),
              Text(endLabel, style: theme.textTheme.labelSmall),
            ],
          ),
        ),
        if (series.length > 1)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Wrap(
              spacing: 16,
              runSpacing: 4,
              children: [
                for (final s in series)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(width: 12, height: 3, color: s.color),
                      const SizedBox(width: 6),
                      Text(s.label, style: theme.textTheme.labelSmall),
                    ],
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

String _short(int cents) {
  final euros = cents ~/ 100;
  if (euros.abs() >= 10000) return '${(euros / 1000).round()} T€';
  return Money(euros * 100).format();
}

class _LinePainter extends CustomPainter {
  _LinePainter({
    required this.series,
    required this.minV,
    required this.maxV,
    required this.axis,
    required this.marker,
    this.markerIndex,
  });

  final List<ChartSeries> series;
  final int minV;
  final int maxV;
  final Color axis;
  final Color marker;
  final int? markerIndex;

  @override
  void paint(Canvas canvas, Size size) {
    final span = maxV - minV == 0 ? 1 : maxV - minV;
    final length = series.map((s) => s.values.length).fold<int>(0, (a, b) => a > b ? a : b);
    if (length < 2) return;
    double x(int i) => size.width * i / (length - 1);
    double y(int v) => size.height - size.height * (v - minV) / span;
    canvas.drawLine(Offset(0, y(0)), Offset(size.width, y(0)), Paint()..color = axis);
    final mi = markerIndex;
    if (mi != null && mi >= 0 && mi < length) {
      canvas.drawLine(Offset(x(mi), 0), Offset(x(mi), size.height), Paint()..color = marker);
    }
    for (final s in series) {
      if (s.values.length < 2) continue;
      final path = Path()..moveTo(x(0), y(s.values.first));
      for (var i = 1; i < s.values.length; i++) {
        path.lineTo(x(i), y(s.values[i]));
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = s.color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _LinePainter old) => true;
}

/// Säulendiagramm mit positiven/negativen Werten (z. B. freie Verfügung).
class SignedBarChart extends StatelessWidget {
  const SignedBarChart({super.key, required this.values, required this.labels, this.height = 180});

  final List<int> values;
  final List<String> labels;
  final double height;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (values.isEmpty) return const SizedBox.shrink();
    final maxAbs = values.map((v) => v.abs()).fold<int>(1, (a, b) => a > b ? a : b);
    final hasNegative = values.any((v) => v < 0);
    return SizedBox(
      height: height + 36,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (var i = 0; i < values.length; i++)
            Expanded(
              child: Tooltip(
                message: '${labels[i]}: ${Money(values[i]).format()}',
                child: Column(
                  children: [
                    SizedBox(
                      height: height,
                      child: Column(
                        mainAxisAlignment: hasNegative ? MainAxisAlignment.center : MainAxisAlignment.end,
                        children: [
                          SizedBox(
                            height: hasNegative ? height / 2 : height,
                            child: Align(
                              alignment: Alignment.bottomCenter,
                              child: values[i] > 0
                                  ? _bar(theme.colorScheme.primary,
                                      (hasNegative ? height / 2 : height) * values[i] / maxAbs)
                                  : null,
                            ),
                          ),
                          if (hasNegative)
                            SizedBox(
                              height: height / 2,
                              child: Align(
                                alignment: Alignment.topCenter,
                                child: values[i] < 0
                                    ? _bar(theme.colorScheme.error, (height / 2) * values[i].abs() / maxAbs)
                                    : null,
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(labels[i], style: theme.textTheme.labelSmall, overflow: TextOverflow.clip, maxLines: 1),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _bar(Color color, double h) => FractionallySizedBox(
        widthFactor: 0.7,
        child: Container(
          height: h,
          decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(2)),
        ),
      );
}

/// Waagerechte Balken (z. B. Ausgaben nach Kategorie), optional mit Vergleichswert.
class HorizontalBars extends StatelessWidget {
  const HorizontalBars({super.key, required this.items});

  /// (Label, Wert, optionaler Vergleichswert)
  final List<({String label, Money value, Money? compare})> items;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (items.isEmpty) return const Text('Keine Daten.');
    final maxV = items
        .map((i) => i.compare == null || i.value.cents >= i.compare!.cents ? i.value.cents : i.compare!.cents)
        .fold<int>(1, (a, b) => a > b ? a : b);
    return Column(
      children: [
        for (final item in items)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                SizedBox(width: 130, child: Text(item.label, overflow: TextOverflow.ellipsis)),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, c) => Stack(
                      children: [
                        if (item.compare != null)
                          Container(
                            height: 14,
                            width: c.maxWidth * (item.compare!.cents.clamp(0, maxV) / maxV),
                            color: theme.colorScheme.outlineVariant,
                          ),
                        Container(
                          height: 14,
                          width: c.maxWidth * (item.value.cents.clamp(0, maxV) / maxV),
                          margin: EdgeInsets.only(top: item.compare != null ? 4 : 0),
                          color: item.compare != null && item.value > item.compare!
                              ? theme.colorScheme.error
                              : theme.colorScheme.primary,
                        ),
                      ],
                    ),
                  ),
                ),
                SizedBox(
                  width: 110,
                  child: Text(item.value.format(), textAlign: TextAlign.right),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Farben für Szenarien/Serien.
const List<Color> seriesColors = [
  Color(0xFF2E6B5E),
  Color(0xFFD9822B),
  Color(0xFF5B6FD6),
  Color(0xFFC0448F),
  Color(0xFF8A9A3B),
  Color(0xFF6D4C41),
];
