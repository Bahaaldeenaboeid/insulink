import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'alarms.dart';
import 'api.dart';
import 'app_state.dart';
import 'config.dart';
import 'devices.dart';
import 'screens/account.dart';
import 'screens/doctor/patients.dart';
import 'screens/home.dart';
import 'strings.dart';
import 'widgets.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final state = AppState(Api(
      store: SecureStore(), apiUrl: Config.apiUrl, authUrl: Config.authUrl, anonKey: Config.anonKey),
      devices: Devices(alarms: !kIsWeb && defaultTargetPlatform == TargetPlatform.android ? AndroidAlarms() : null));
  state.start();
  runApp(InsulinkApp(state: state));
}

class InsulinkApp extends StatelessWidget {
  const InsulinkApp({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) => AppScope(state: state, child: const _App());
}

class _App extends StatelessWidget {
  const _App();

  @override
  Widget build(BuildContext context) {
    final app = AppState.of(context);
    return MaterialApp(
      key: ValueKey(app.stage), // a new stage (for example signed out) closes every open screen
      debugShowCheckedModeBanner: false,
      onGenerateTitle: (c) => S.of(c)('app'),
      locale: app.locale,
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: _theme(Brightness.light),
      darkTheme: _theme(Brightness.dark),
      builder: (context, child) => Column(children: [
        Expanded(child: child!),
        ValueListenableBuilder(
          valueListenable: app.api.connecting,
          builder: (context, slow, _) => slow ? const ConnectingBar() : const SizedBox.shrink(),
        ),
      ]),
      home: switch (app.stage) {
        Stage.loading => const Scaffold(body: Center(child: CircularProgressIndicator())),
        Stage.offline => Scaffold(body: Failed(code: 'network', onRetry: app.refresh)),
        Stage.signedOut => const SignInScreen(),
        Stage.needsProfile => const ProfileScreen(),
        Stage.wrongSide => const WrongSideScreen(),
        Stage.physician => const PatientsScreen(),
        Stage.ready => const HomeScreen(),
      },
    );
  }

  static ThemeData _theme(Brightness b) => ThemeData(
        fontFamilyFallback: const ['NotoNaskhArabic'],
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF00796B), brightness: b),
        inputDecorationTheme: const InputDecorationTheme(border: OutlineInputBorder()),
        filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(minimumSize: const Size(64, 52))),
        outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(minimumSize: const Size(64, 52))),
      );
}
