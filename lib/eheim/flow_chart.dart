import 'package:aquarium_core/eheim/filter.dart';
import 'package:material_ui/material_ui.dart';

import 'flow_history.dart';
import 'widgets.dart';

/// Time spans the flow chart can show.
enum FlowChartRange {
  week('Week', Duration(days: 7)),
  month('Month', Duration(days: 30)),
  year('Year', Duration(days: 365)),
  all('All', null);

  const FlowChartRange(this.label, this.span);

  final String label;

  /// Null for everything recorded.
  final Duration? span;
}

/// The hourly flow record of one filter as an interactive line chart: drag
/// across it to read any hour.
class FlowHistoryCard extends StatefulWidget {
  const FlowHistoryCard({
    super.key,
    required this.history,
    required this.macAddress,
    required this.metric,
    this.status,
    this.clock = DateTime.now,
  });

  final FlowHistory history;
  final String macAddress;

  /// The filter's latest status, to say when it gives nothing to record.
  final FilterStatus? status;

  /// Whether to show flows in l/h (true) or gal/h.
  final bool metric;
  final DateTime Function() clock;

  @override
  State<FlowHistoryCard> createState() => _FlowHistoryCardState();
}

class _FlowHistoryCardState extends State<FlowHistoryCard> {
  FlowChartRange _range = FlowChartRange.week;

  /// The sample the user points at, if any.
  FlowSample? _selected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListenableBuilder(
      listenable: widget.history,
      builder: (context, _) {
        final all = widget.history.samples(widget.macAddress);
        final now = widget.clock();
        final span = _range.span;
        final samples = span == null
            ? all
            : [
                for (final s in all)
                  if (!s.time.isBefore(now.subtract(span))) s,
              ];
        final shown = _selected != null && samples.contains(_selected)
            ? _selected
            : (samples.isEmpty ? null : samples.last);
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Flow history', style: theme.textTheme.titleMedium),
                const SizedBox(height: 4),
                Text(
                  'Flow vs. clean filter, recorded once an hour while the '
                  'app is connected and the filter measures its flow '
                  '(constant flow mode).',
                  style: theme.textTheme.bodySmall,
                ),
                if (widget.status case final status?)
                  if (FlowHistoryBase.notRecordingReason(status)
                      case final reason?) ...[
                    const SizedBox(height: 8),
                    Text(reason, style: theme.textTheme.bodyMedium),
                  ],
                const SizedBox(height: 12),
                SegmentedButton<FlowChartRange>(
                  segments: [
                    for (final r in FlowChartRange.values)
                      ButtonSegment(value: r, label: Text(r.label)),
                  ],
                  selected: {_range},
                  showSelectedIcon: false,
                  onSelectionChanged: (s) => setState(() {
                    _range = s.first;
                    _selected = null;
                  }),
                ),
                const SizedBox(height: 16),
                if (shown == null)
                  SizedBox(
                    height: 120,
                    child: Center(
                      child: Text(
                        all.isEmpty
                            ? 'No readings yet. The first one is recorded '
                                  'as soon as the filter reports its flow.'
                            : 'No readings in this time span.',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  )
                else ...[
                  _Readout(sample: shown, metric: widget.metric),
                  const SizedBox(height: 8),
                  _Chart(
                    samples: samples,
                    start: span == null
                        ? samples.first.time
                        : now.subtract(span),
                    end: now,
                    selected: _selected,
                    onSelect: (s) => setState(() => _selected = s),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

/// The value at the pointed-at (or latest) hour.
class _Readout extends StatelessWidget {
  const _Readout({required this.sample, required this.metric});

  final FlowSample sample;
  final bool metric;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final flow = metric
        ? '${sample.litresPerHour} l/h'
        : '${(sample.litresPerHour / 3.785411784).round()} gal/h';
    return Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Text('${sample.percent} %', style: theme.textTheme.headlineSmall),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            '$flow · ${formatDateTime(sample.time)}',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }
}

/// A date and time as `14 Jan 2027 15:00`.
String formatDateTime(DateTime time) =>
    '${formatDate(time)} ${formatTimeOfDay(time.hour * 60 + time.minute)}';

class _Chart extends StatelessWidget {
  const _Chart({
    required this.samples,
    required this.start,
    required this.end,
    required this.selected,
    required this.onSelect,
  });

  final List<FlowSample> samples;
  final DateTime start;
  final DateTime end;
  final FlowSample? selected;
  final ValueChanged<FlowSample> onSelect;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final percents = samples.map((s) => s.percent);
    final low = percents.reduce((a, b) => a < b ? a : b);
    final high = percents.reduce((a, b) => a > b ? a : b);
    return Semantics(
      label:
          'Chart of flow vs. clean filter: ${samples.length} readings, '
          'from $low % to $high %, latest ${samples.last.percent} %.',
      child: SizedBox(
        height: 200,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final layout = _ChartLayout(
              size: Size(constraints.maxWidth, 200),
              samples: samples,
              start: start,
              end: end,
            );
            void pick(Offset position) {
              final sample = layout.nearest(position.dx);
              if (sample != null && sample != selected) onSelect(sample);
            }

            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (d) => pick(d.localPosition),
              onHorizontalDragStart: (d) => pick(d.localPosition),
              onHorizontalDragUpdate: (d) => pick(d.localPosition),
              child: CustomPaint(
                size: layout.size,
                painter: _ChartPainter(
                  layout: layout,
                  selected: selected,
                  line: colors.primary,
                  grid: colors.outlineVariant,
                  surface: colors.surfaceContainerLow,
                  crosshair: colors.onSurfaceVariant,
                  labelStyle: theme.textTheme.labelSmall!.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Where everything goes in the chart.
class _ChartLayout {
  _ChartLayout({
    required this.size,
    required this.samples,
    required this.start,
    required DateTime end,
  }) : end = end.isAfter(start) ? end : start.add(const Duration(hours: 1)) {
    final percents = samples.map((s) => s.percent);
    final low = percents.reduce((a, b) => a < b ? a : b);
    final high = percents.reduce((a, b) => a > b ? a : b);
    var bottom = ((low - 5) / 10).floor() * 10;
    var top = ((high + 5) / 10).ceil() * 10;
    if (bottom < 0) bottom = 0;
    if (top - bottom < 20) top = bottom + 20;
    minPercent = bottom;
    maxPercent = top;
    final span = top - bottom;
    gridStep = span <= 60 ? 10 : (span <= 120 ? 20 : 50);
  }

  static const left = 40.0;
  static const right = 8.0;
  static const top = 8.0;
  static const bottom = 22.0;

  /// Readings further apart than this are not joined by the line.
  static const maxGap = Duration(hours: 3);

  final Size size;
  final List<FlowSample> samples;
  final DateTime start;
  final DateTime end;
  late final int minPercent;
  late final int maxPercent;
  late final int gridStep;

  Rect get plot =>
      Rect.fromLTRB(left, top, size.width - right, size.height - bottom);

  double x(DateTime time) {
    final share =
        time.difference(start).inSeconds / end.difference(start).inSeconds;
    return plot.left + share.clamp(0.0, 1.0) * plot.width;
  }

  double y(num percent) =>
      plot.bottom -
      (percent - minPercent) / (maxPercent - minPercent) * plot.height;

  Offset point(FlowSample s) => Offset(x(s.time), y(s.percent));

  /// The sample closest to [dx] in time.
  FlowSample? nearest(double dx) {
    FlowSample? best;
    var bestDistance = double.infinity;
    for (final s in samples) {
      final distance = (x(s.time) - dx).abs();
      if (distance < bestDistance) {
        best = s;
        bestDistance = distance;
      }
    }
    return best;
  }
}

class _ChartPainter extends CustomPainter {
  _ChartPainter({
    required this.layout,
    required this.selected,
    required this.line,
    required this.grid,
    required this.surface,
    required this.crosshair,
    required this.labelStyle,
  });

  final _ChartLayout layout;
  final FlowSample? selected;
  final Color line;
  final Color grid;
  final Color surface;
  final Color crosshair;
  final TextStyle labelStyle;

  @override
  void paint(Canvas canvas, Size size) {
    final plot = layout.plot;
    final gridPaint = Paint()
      ..color = grid
      ..strokeWidth = 1;

    // Horizontal grid with percent labels.
    for (
      var p = layout.minPercent;
      p <= layout.maxPercent;
      p += layout.gridStep
    ) {
      final y = layout.y(p);
      canvas.drawLine(Offset(plot.left, y), Offset(plot.right, y), gridPaint);
      _label(canvas, '$p %', Offset(plot.left - 6, y), Alignment.centerRight);
    }

    // Start, middle and end dates.
    final middle = layout.start.add(layout.end.difference(layout.start) ~/ 2);
    for (final (time, align) in [
      (layout.start, Alignment.topLeft),
      (middle, Alignment.topCenter),
      (layout.end, Alignment.topRight),
    ]) {
      _label(
        canvas,
        _shortDate(time),
        Offset(layout.x(time), plot.bottom + 6),
        align,
      );
    }

    // The readings: one path, broken where hours are missing.
    final linePaint = Paint()
      ..color = line
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final dotPaint = Paint()..color = line;
    final samples = layout.samples;
    final path = Path();
    for (var i = 0; i < samples.length; i++) {
      final p = layout.point(samples[i]);
      final joined =
          i > 0 &&
          samples[i].time.difference(samples[i - 1].time) <=
              _ChartLayout.maxGap;
      final joinsNext =
          i + 1 < samples.length &&
          samples[i + 1].time.difference(samples[i].time) <=
              _ChartLayout.maxGap;
      if (joined) {
        path.lineTo(p.dx, p.dy);
      } else {
        path.moveTo(p.dx, p.dy);
        // A reading on its own would be invisible as a line.
        if (!joinsNext) canvas.drawCircle(p, 3, dotPaint);
      }
    }
    canvas.save();
    canvas.clipRect(plot.inflate(2));
    canvas.drawPath(path, linePaint);
    canvas.restore();

    // The pointed-at reading.
    final selected = this.selected;
    if (selected != null) {
      final p = layout.point(selected);
      canvas.drawLine(
        Offset(p.dx, plot.top),
        Offset(p.dx, plot.bottom),
        Paint()
          ..color = crosshair
          ..strokeWidth = 1,
      );
      canvas.drawCircle(p, 6, Paint()..color = surface);
      canvas.drawCircle(p, 4, dotPaint);
    }
  }

  void _label(Canvas canvas, String text, Offset anchor, Alignment align) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: labelStyle),
      textDirection: TextDirection.ltr,
    )..layout();
    final dx = switch (align.x) {
      < 0 => anchor.dx,
      > 0 => anchor.dx - painter.width,
      _ => anchor.dx - painter.width / 2,
    };
    final dy = align.y == 0 ? anchor.dy - painter.height / 2 : anchor.dy;
    painter.paint(canvas, Offset(dx, dy));
    painter.dispose();
  }

  static String _shortDate(DateTime time) {
    final date = formatDate(time);
    return date.substring(0, date.lastIndexOf(' '));
  }

  @override
  bool shouldRepaint(_ChartPainter old) =>
      old.layout.samples != layout.samples ||
      old.layout.size != layout.size ||
      old.layout.start != layout.start ||
      old.selected != selected ||
      old.line != line ||
      old.labelStyle != labelStyle;
}
