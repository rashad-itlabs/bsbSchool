import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'core/di/injection_container.dart';
import 'core/l10n/l10n.dart';
import 'core/l10n/locale_controller.dart';
import 'core/push/push_service.dart';
import 'dr/widgets/child_blocked_gate.dart';
import 'dr/widgets/debt_lock_gate.dart';
import 'features/app_update/presentation/cubit/app_update_cubit.dart';
import 'features/app_update/presentation/widgets/update_gate.dart';
import 'features/auth/presentation/bloc/auth_bloc.dart';
import 'features/notifications/presentation/notification_prefs.dart';
import 'dr/screens/add_child_screen.dart';
import 'dr/screens/home_shell.dart';
import 'dr/screens/language_screen.dart';
import 'dr/screens/login_screen.dart';
import 'dr/screens/teacher/teacher_shell.dart';
import 'dr/theme/dr_theme.dart';
import 'dr/theme/theme_controller.dart';
import 'dart:async';

import 'firebase_options.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Month and weekday names for every language the app ships.
  await initializeDateFormatting();
  await initDependencies();
  await ThemeController.instance.load();
  await LocaleController.instance.load();
  await NotificationPrefs.instance.load();
  // Firebase before the push service, which talks to it from `init`; both
  // after the prefs and the locale, which the push service reads. The
  // permission prompt is deliberately not here — [AuthBloc] asks once the
  // parent has signed in, so the dialog has a reason on screen.
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );
  await sl<PushService>().init();
  runApp(const BsbSchoolApp());
}

class BsbSchoolApp extends StatelessWidget {
  const BsbSchoolApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiBlocProvider(
      providers: [
        BlocProvider<AuthBloc>(
          create: (_) => sl<AuthBloc>()..add(const AuthCheckRequested()),
        ),
        // Above the theme/locale rebuild, so the check runs once per launch
        // rather than every time one of those changes.
        BlocProvider<AppUpdateCubit>(
          create: (_) => sl<AppUpdateCubit>()..check(),
        ),
      ],
      child: AnimatedBuilder(
        animation: Listenable.merge([
          ThemeController.instance,
          LocaleController.instance,
        ]),
        builder: (context, _) {
          return MaterialApp(
            onGenerateTitle: (context) => context.l10n.appTitle,
            debugShowCheckedModeBanner: false,
            theme: DrTheme.light,
            darkTheme: DrTheme.dark,
            themeMode: ThemeController.instance.mode,
            // null hands the choice to the device; `localeResolutionCallback`
            // then closes the list with Azerbaijani rather than English.
            locale: LocaleController.instance.locale,
            supportedLocales: AppL10n.supportedLocales,
            localizationsDelegates: AppL10n.localizationsDelegates,
            localeResolutionCallback: (device, supported) {
              return LocaleController.instance.resolve([?device]);
            },
            // The version gate wraps everything: a build the backend no
            // longer supports never reaches the login screen either.
            home: const _L10nBridge(
              child: UpdateGate(child: AuthGate()),
            ),
          );
        },
      ),
    );
  }
}

/// Keeps [L] pointed at the translations now on screen, so services and
/// repositories can word their errors in the language the parent chose.
class _L10nBridge extends StatelessWidget {
  final Widget child;

  const _L10nBridge({required this.child});

  @override
  Widget build(BuildContext context) {
    L.current = AppL10n.of(context);
    return child;
  }
}

/// Switches between the login screen and the app based on [AuthBloc] state.
class AuthGate extends StatelessWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<AuthBloc, AuthState>(
      buildWhen: (p, c) =>
          p.status != c.status ||
          p.user?.isTeacher != c.user?.isTeacher ||
          p.user?.needsChild != c.user?.needsChild,
      builder: (context, state) {
        switch (state.status) {
          // case AuthStatus.authenticated:
          //   final user = state.user;
          //   if (user?.isTeacher ?? false) return const TeacherShell();
          //   // A parent with no student linked yet has nothing to show in the
          //   // dashboard — collect an admission number first.
          //   if (user?.needsChild ?? false) return const AddChildScreen();
          //   return const HomeShell();
          case AuthStatus.authenticated:
            final user = state.user;
            if (user?.isTeacher ?? false) return const TeacherShell();
            if (user?.needsChild ?? false) return const AddChildScreen();
            // Withdrawn child first (its modal wins), then «In Debt» — the
            // poller keeps both current (`/selectChild` carries `debt_lock`).
            return const _ChildStatusPoller(
              child: ChildBlockedGate(
                child: DebtLockGate(child: HomeShell()),
              ),
            );
          case AuthStatus.unknown:
            return const Scaffold(
              body: Center(child: CircularProgressIndicator()),
            );
          case AuthStatus.loading:
          case AuthStatus.unauthenticated:
            return const _LanguageGate();
        }
      },
    );
  }
}

/// Login olmuş valideyn ekranı açıq olduqca uşağın statusunu serverdən
/// dövri yoxlayır, tətbiq arxa fondan qayıdanda isə dərhal.
class _ChildStatusPoller extends StatefulWidget {
  final Widget child;
  const _ChildStatusPoller({required this.child});

  @override
  State<_ChildStatusPoller> createState() => _ChildStatusPollerState();
}


class _ChildStatusPollerState extends State<_ChildStatusPoller>
    with WidgetsBindingObserver {
  static const _interval = Duration(seconds: 5);
  Timer? _timer;

  void _reload() {
    if (!mounted) return;
    context.read<AuthBloc>().add(const AuthUserReloadRequested());
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _timer = Timer.periodic(_interval, (_) => _reload());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _reload();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Stands between a signed-out app and its login form on a fresh install.
///
/// The language picker only makes sense here: an account that is already
/// signed in has been through it, and an upgrade from a build that predates
/// the picker must not interrupt someone mid-session — [LocaleController]
/// treats a language already on disk as an answer.
///
/// It listens to [LocaleController] itself rather than leaning on the rebuild
/// at the app root: `home` is a const widget, so that rebuild stops short of
/// this subtree and the picker would stay on screen after being answered.
class _LanguageGate extends StatelessWidget {
  const _LanguageGate();

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: LocaleController.instance,
      builder: (context, _) => LocaleController.instance.hasChosenLanguage
          ? const LoginScreen()
          : const LanguageScreen(),
    );
  }
}
