import 'package:flutter/material.dart';

import '../api.dart';
import '../app_state.dart';
import '../models.dart';
import '../strings.dart';
import '../widgets.dart';

enum EntryFilter {
  all('all', Icons.list),
  readings('readings', Icons.water_drop_outlined),
  meals('meals', Icons.restaurant),
  exercise('exercise', Icons.directions_walk),
  insulin('insulin', Icons.vaccines_outlined),
  notes('notes', Icons.notes);

  const EntryFilter(this.key, this.icon);
  final String key;
  final IconData icon;

  bool matches(Reading r) => switch (this) {
        all || readings => true,
        meals => r.meals.isNotEmpty,
        exercise => r.exercise != null,
        insulin => r.insulin.isNotEmpty,
        notes => r.note != null,
      };
}

/// One day: a strip with its 24 hours, and below it every reading in the part of the day it belongs to (FR-11).
class TimelineScreen extends StatefulWidget {
  const TimelineScreen({super.key});
  @override
  State<TimelineScreen> createState() => _TimelineScreenState();
}

class _TimelineScreenState extends State<TimelineScreen> {
  DateTime _day = DateUtils.dateOnly(DateTime.now());
  EntryFilter _filter = EntryFilter.all;
  List<List<Reading>>? _hours;
  String? _error;
  bool _started = false;

  bool get _isToday => DateUtils.isSameDay(_day, DateTime.now());

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      _load();
    }
  }

  Future<void> _load() async {
    final day = _day;
    setState(() {
      _hours = null;
      _error = null;
    });
    try {
      final hours = await AppState.of(context).api.timeline(day);
      if (mounted && day == _day) setState(() => _hours = hours); // ignore answers for a day already left
    } on ApiError catch (e) {
      if (mounted && day == _day) setState(() => _error = e.code);
    }
  }

  void _show(DateTime day) {
    if (day.isAfter(DateTime.now())) return;
    _day = DateUtils.dateOnly(day);
    _load();
  }

  Future<void> _pick() async {
    final d = await showDatePicker(
        context: context, initialDate: _day, firstDate: DateTime(2024), lastDate: DateTime.now());
    if (d != null && mounted) _show(d);
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return Scaffold(
      appBar: AppBar(title: Text(s('timeline'))),
      body: SafeArea(
        child: Column(children: [
          Row(children: [
            IconButton(
                icon: const Icon(Icons.chevron_left),
                tooltip: s('previous_day'),
                onPressed: () => _show(DateUtils.addDaysToDate(_day, -1))),
            Expanded(
              child: TextButton(
                  onPressed: _pick,
                  child: Text(_isToday ? '${s('today')} · ${fmtDay(context, _day)}' : fmtDay(context, _day),
                      textAlign: TextAlign.center)),
            ),
            IconButton(
                icon: const Icon(Icons.chevron_right),
                tooltip: s('next_day'),
                onPressed: _isToday ? null : () => _show(DateUtils.addDaysToDate(_day, 1))),
          ]),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Wrap(spacing: 8, runSpacing: 4, children: [
              for (final f in EntryFilter.values)
                ChoiceChip(
                  avatar: Icon(f.icon, size: 18),
                  showCheckmark: false,
                  label: Text(s(f.key)),
                  selected: f == _filter,
                  onSelected: (_) => setState(() => _filter = f),
                ),
            ]),
          ),
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onHorizontalDragEnd: (d) {
                final v = (d.primaryVelocity ?? 0) * (rtl ? -1 : 1);
                if (v.abs() > 200) _show(DateUtils.addDaysToDate(_day, v > 0 ? -1 : 1));
              },
              child: _body(s),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _body(S s) {
    if (_error != null) return Failed(code: _error!, onRetry: _load);
    final hours = _hours;
    if (hours == null) return const Center(child: CircularProgressIndicator());
    final shown = [for (final h in hours) [...h.where(_filter.matches)]];
    final titles = Theme.of(context).textTheme.titleMedium;
    return PageBody(children: [
      if (shown.every((h) => h.isEmpty))
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 48),
          child: Column(spacing: 12, children: [
            Icon(Icons.event_note, size: 48, color: Theme.of(context).colorScheme.onSurfaceVariant),
            Text(s('nothing'), textAlign: TextAlign.center, style: titles),
          ]),
        )
      else
        _DayStrip(shown),
      for (final (key, icon, from, to) in const [
        ('part_night', Icons.bedtime_outlined, 0, 5),
        ('part_morning', Icons.wb_twilight, 5, 12),
        ('part_afternoon', Icons.wb_sunny_outlined, 12, 17),
        ('part_evening', Icons.nights_stay_outlined, 17, 24),
      ])
        if (shown.sublist(from, to).expand((h) => h).toList() case final entries when entries.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(spacing: 8, children: [Icon(icon), Text(s(key), style: titles)]),
          ),
          for (final r in entries) _Entry(r, _filter),
        ],
    ]);
  }
}

/// The 24 hours of the day, midnight on the left as in the charts. A filled hour has an entry, "!" marks an abnormal reading.
class _DayStrip extends StatelessWidget {
  const _DayStrip(this.hours);
  final List<List<Reading>> hours;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ExcludeSemantics(
      // the cards below say the same in words
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Column(spacing: 4, children: [
          Row(spacing: 2, children: [
            for (final h in hours)
              Expanded(
                child: Container(
                  height: 28,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(4),
                    color: h.any((r) => r.status != null)
                        ? colors.error
                        : h.isNotEmpty
                            ? colors.primary
                            : colors.surfaceContainerHighest,
                  ),
                  child: h.any((r) => r.status != null)
                      ? FittedBox(child: Text('!', style: TextStyle(color: colors.onError, fontWeight: FontWeight.bold)))
                      : null,
                ),
              ),
          ]),
          Row(children: [
            for (final h in ['00:00', '06:00', '12:00', '18:00'])
              Expanded(child: Text(h, style: Theme.of(context).textTheme.bodySmall)),
          ]),
        ]),
      ),
    );
  }
}

class _Entry extends StatelessWidget {
  const _Entry(this.r, this.filter);
  final Reading r;
  final EntryFilter filter;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context), theme = Theme.of(context), colors = theme.colorScheme;
    bool show(EntryFilter f) => filter == EntryFilter.all || filter == f;

    /// What it was in large letters, the details below. Its own time only if it differs from the reading's.
    Widget line(EntryFilter type, String title, [DateTime? at, List<String?> parts = const []]) {
      final details = [...parts.nonNulls, if (at != null && fmtTime(context, at) != fmtTime(context, r.at)) s('at_time', {'a': fmtTime(context, at)})];
      return Row(crossAxisAlignment: CrossAxisAlignment.start, spacing: 12, children: [
        CircleAvatar(
            radius: 18,
            backgroundColor: colors.secondaryContainer,
            foregroundColor: colors.onSecondaryContainer,
            child: Icon(type.icon, size: 20)),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: theme.textTheme.bodyLarge),
            if (details.isNotEmpty)
              Text(details.join(' · '), style: theme.textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant)),
          ]),
        ),
      ]);
    }

    final details = [
      if (show(EntryFilter.meals))
        for (final m in r.meals)
          line(EntryFilter.meals, m.description, m.at, [m.portion, if (m.carbs != null) s('grams', {'a': plain(m.carbs!)})]),
      if (show(EntryFilter.exercise))
        if (r.exercise case final x?)
          line(EntryFilter.exercise, x.type, x.at, [s('min', {'a': '${x.minutes}'}), if (x.intensity != null) s(x.intensity!)]),
      if (show(EntryFilter.insulin))
        for (final i in r.insulin) line(EntryFilter.insulin, s('n_units', {'a': plain(i.units!)}), i.at, [s(i.kind!)]),
      if (show(EntryFilter.notes) && r.note != null) line(EntryFilter.notes, r.note!),
    ];
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 12, children: [
          Row(spacing: 8, children: [
            Text(fmtTime(context, r.at), style: theme.textTheme.titleMedium),
            Expanded(child: Text(s(r.context), style: theme.textTheme.bodyLarge)),
            if (r.source != 'text')
              Icon(r.source == 'voice' ? Icons.mic : Icons.photo_camera,
                  size: 20, color: colors.onSurfaceVariant, semanticLabel: s('src_${r.source}')),
          ]),
          GlucoseValue(r, large: true),
          if (details.isNotEmpty) ...[const Divider(height: 1), ...details],
        ]),
      ),
    );
  }
}
