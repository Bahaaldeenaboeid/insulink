import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;

import 'api.dart';
import 'app_state.dart';
import 'models.dart';
import 'strings.dart';

/// Larger text and clearer cards than the Material defaults: many patients read this without their glasses.
ThemeData appTheme(Brightness b) {
  final light = b == Brightness.light;
  final colors = ColorScheme.fromSeed(seedColor: const Color(0xFF00796B), brightness: b);
  return ThemeData(
    colorScheme: colors,
    fontFamilyFallback: const ['NotoNaskhArabic'],
    scaffoldBackgroundColor: light ? colors.surfaceContainerLow : colors.surface,
    appBarTheme: AppBarTheme(backgroundColor: light ? colors.surfaceContainerLow : colors.surface),
    textTheme: const TextTheme(
      bodySmall: TextStyle(fontSize: 14),
      bodyMedium: TextStyle(fontSize: 16),
      bodyLarge: TextStyle(fontSize: 17),
      labelLarge: TextStyle(fontSize: 16),
      titleMedium: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: light ? colors.surfaceContainerLowest : colors.surfaceContainerHigh,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: light ? colors.outlineVariant : colors.outline)),
    ),
    inputDecorationTheme: const InputDecorationTheme(border: OutlineInputBorder()),
    filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(minimumSize: const Size(64, 52))),
    outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(minimumSize: const Size(64, 52))),
  );
}

/// Dates use the digits 0–9 in both languages, like the glucose values and most meters.
String fmtTime(BuildContext c, DateTime t) => (DateFormat.Hm(S.of(c).lang)..useNativeDigits = false).format(t);
String fmtDay(BuildContext c, DateTime t) => (DateFormat.yMMMEd(S.of(c).lang)..useNativeDigits = false).format(t);

/// Keeps "650 mg/dL" in this order inside Arabic text (Unicode left-to-right isolate).
String ltr(String text) => '\u2066$text\u2069';

void showError(BuildContext context, Object error) {
  final code = error is ApiError ? error.code : 'unknown';
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(S.of(context).error(code))));
}

/// "Connecting to the server…" while the free server wakes up (NFR-04).
class ConnectingBar extends StatelessWidget {
  const ConnectingBar({super.key});
  @override
  Widget build(BuildContext context) => Material(
        color: Theme.of(context).colorScheme.secondaryContainer,
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2)),
              const SizedBox(width: 12),
              Flexible(child: Text(S.of(context)('connecting'))),
            ]),
          ),
        ),
      );
}

class Failed extends StatelessWidget {
  const Failed({super.key, required this.code, required this.onRetry});
  final String code;
  final VoidCallback onRetry;
  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.cloud_off, size: 40),
            const SizedBox(height: 12),
            Text(S.of(context).error(code), textAlign: TextAlign.center),
            const SizedBox(height: 12),
            OutlinedButton(onPressed: onRetry, child: Text(S.of(context)('retry'))),
          ]),
        ),
      );
}

/// Closes the page of [context] after a request, but nothing else if the user already left it.
void closePage(BuildContext context, [Object? result]) {
  if (context.mounted && (ModalRoute.of(context)?.isCurrent ?? false)) Navigator.of(context).pop(result);
}

/// A button that cannot be pressed twice while its action runs. If it fails, the reason appears above it.
class ActionButton extends StatefulWidget {
  const ActionButton({super.key, required this.label, required this.onPressed, this.outlined = false});
  final String label;
  final bool outlined;
  final Future<void> Function()? onPressed;
  @override
  State<ActionButton> createState() => _ActionButtonState();
}

class _ActionButtonState extends State<ActionButton> {
  bool _busy = false;
  String? _error;

  Future<void> _run() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onPressed!();
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.code);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final red = Theme.of(context).colorScheme.error;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 12, children: [
      if (_error case final code?)
        Semantics(
          liveRegion: true, // read aloud by screen readers
          child: Row(spacing: 8, children: [
            Icon(Icons.error_outline, color: red),
            Expanded(child: Text(S.of(context).error(code), style: TextStyle(color: red))),
          ]),
        ),
      (widget.outlined ? OutlinedButton.new : FilledButton.new)(
        onPressed: _busy || widget.onPressed == null ? null : _run,
        child: _busy
            ? const SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2.5))
            : Text(widget.label),
      ),
    ]);
  }
}

/// Light or dark. Until it is pressed, the app follows the phone or browser.
class ThemeButton extends StatelessWidget {
  const ThemeButton({super.key});
  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return IconButton(
      icon: Icon(dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined),
      tooltip: S.of(context)(dark ? 'theme_light' : 'theme_dark'),
      onPressed: () => AppState.of(context).setDark(!dark),
    );
  }
}

/// Arabic or English, for physicians. Not shown to patients.
class LanguageButton extends StatelessWidget {
  const LanguageButton({super.key});
  @override
  Widget build(BuildContext context) => !AppState.of(context).canSwitchLanguage
      ? const SizedBox.shrink()
      : TextButton.icon(
          onPressed: AppState.of(context).toggleLanguage,
          icon: const Icon(Icons.language),
          label: Text(S.of(context)('language')),
        );
}

/// A scrolling page with a comfortable width on tablets and in the browser.
class PageBody extends StatelessWidget {
  const PageBody({super.key, required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 16, children: children),
            ),
          ),
        ),
      );
}

/// Abnormal readings: always an icon and a word, never colour alone (SRS 4.1).
class StatusBadge extends StatelessWidget {
  const StatusBadge(this.status, {super.key});
  final GlucoseStatus status;
  @override
  Widget build(BuildContext context) {
    final (icon, key, color) = switch (status) {
      GlucoseStatus.veryLow => (Icons.keyboard_double_arrow_down, 's_very_low', const Color(0xFFB71C1C)),
      GlucoseStatus.low => (Icons.arrow_downward, 's_low', const Color(0xFF9A4A00)),
      GlucoseStatus.high => (Icons.arrow_upward, 's_high', const Color(0xFF9A4A00)),
      GlucoseStatus.veryHigh => (Icons.keyboard_double_arrow_up, 's_very_high', const Color(0xFFB71C1C)),
      GlucoseStatus.postMeal => (Icons.restaurant, 's_post_meal', const Color(0xFF4A5A00)),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(16)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 18, color: Colors.white),
        const SizedBox(width: 4),
        Text(S.of(context)(key), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
      ]),
    );
  }
}

/// "180 mg/dL" with its status.
class GlucoseValue extends StatelessWidget {
  const GlucoseValue(this.reading, {super.key, this.large = false});
  final Reading reading;
  final bool large;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Wrap(spacing: 10, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
      Text.rich(
        TextSpan(children: [
          TextSpan(text: reading.display, style: large ? t.displaySmall : t.headlineSmall),
          if (reading.valueMgdl != null) TextSpan(text: ' ${reading.unit}', style: t.bodyMedium),
        ]),
        textDirection: TextDirection.ltr,
      ),
      if (reading.status case final s?) StatusBadge(s),
    ]);
  }
}

IconData adviceIcon(String category) => switch (category) {
      'food' => Icons.restaurant,
      'exercise' => Icons.directions_walk,
      _ => Icons.event_repeat,
    };

/// "ICR 10 · ISF 50", who approved it and when.
class TherapyLine extends StatelessWidget {
  const TherapyLine(this.therapy, {super.key, this.large = false});
  final Therapy therapy;
  final bool large;
  @override
  Widget build(BuildContext context) {
    final t = therapy, text = Theme.of(context).textTheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(ltr([if (t.icr != null) 'ICR ${plain(t.icr!)}', if (t.isf != null) 'ISF ${plain(t.isf!)}'].join(' · ')),
          style: large ? text.headlineSmall : text.titleMedium),
      Text('${t.physician} · ${fmtDay(context, t.at)}'),
    ]);
  }
}

class PlanDetails extends StatelessWidget {
  const PlanDetails(this.plan, {super.key});
  final CarePlan plan;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    // 0 = Monday; 1 January 2024 was a Monday
    String day(int d) => DateFormat.EEEE(s.lang).format(DateTime(2024, 1, 1 + d));
    final delivery = switch (plan.mode) {
      'realtime' => s('d_realtime'),
      'daily' => s('d_daily', {'t': plan.time!}),
      _ => s('d_days', {'d': plan.weekdays.map(day).join(s.lang == 'ar' ? '، ' : ', '), 't': plan.time!}),
    };
    Widget row(IconData icon, String label, String value) => ListTile(
        contentPadding: EdgeInsets.zero, leading: Icon(icon), title: Text(value), subtitle: Text(label));
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      row(Icons.medical_services_outlined, s('physician'), plan.physician),
      row(Icons.event, s('care_until'), plan.end == null ? s('open_ended') : s('until', {'a': fmtDay(context, plan.end!)})),
      row(Icons.schedule_send, s('delivery'), delivery),
      if (plan.criticalNow && plan.mode != 'realtime') Text(s('critical_now')),
      row(Icons.payments_outlined, s('price'),
          plan.amount == null ? s('no_price') : s(plan.period!, {'a': ltr('${plain(plan.amount!)} ${plan.currency}')})),
      if (!plan.priceAccepted && plan.amount != null) Text(s('price_waiting')),
    ]);
  }
}
