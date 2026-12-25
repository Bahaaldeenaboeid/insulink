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

/// One day divided into 24 hours, every reading at its hour (FR-11).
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
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(spacing: 8, children: [
              for (final f in EntryFilter.values)
                FilterChip(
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
    final empty = !hours.any((h) => h.any(_filter.matches));
    return ListView(padding: const EdgeInsets.all(12), children: [
      if (empty)
        Padding(padding: const EdgeInsets.all(12), child: Text(s('nothing'), textAlign: TextAlign.center)),
      for (final (hour, entries) in hours.indexed)
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(
            width: 56,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text('${hour.toString().padLeft(2, '0')}:00', textDirection: TextDirection.ltr),
            ),
          ),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const Divider(height: 24),
              for (final r in entries.where(_filter.matches)) _Entry(r, _filter),
            ]),
          ),
        ]),
    ]);
  }
}

class _Entry extends StatelessWidget {
  const _Entry(this.r, this.filter);
  final Reading r;
  final EntryFilter filter;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    bool show(EntryFilter f) => filter == EntryFilter.all || filter == f;
    Widget line(EntryFilter type, DateTime? at, List<String?> parts) => Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(type.icon, size: 18),
            const SizedBox(width: 8),
            Expanded(child: Text([if (at != null) fmtTime(context, at), ...parts.nonNulls].join(' · '))),
          ]),
        );
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          GlucoseValue(r),
          Text('${fmtTime(context, r.at)} · ${s(r.context)} · ${s('src_${r.source}')}'),
          if (show(EntryFilter.meals))
            for (final m in r.meals)
              line(EntryFilter.meals, m.at,
                  [m.description, m.portion, if (m.carbs != null) s('grams', {'a': plain(m.carbs!)})]),
          if (show(EntryFilter.exercise))
            if (r.exercise case final x?)
              line(EntryFilter.exercise, x.at,
                  [x.type, s('min', {'a': '${x.minutes}'}), if (x.intensity != null) s(x.intensity!)]),
          if (show(EntryFilter.insulin))
            for (final i in r.insulin)
              line(EntryFilter.insulin, i.at, [s(i.kind!), s('n_units', {'a': plain(i.units!)})]),
          if (show(EntryFilter.notes) && r.note != null) line(EntryFilter.notes, null, [r.note]),
        ]),
      ),
    );
  }
}
