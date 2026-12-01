import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import '../core/config/app_environment.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/app_theme.dart';
import '../features/auth/presentation/providers/auth_session.dart';
import '../features/notifications/presentation/providers/notification_alerts.dart';
import 'routes/app_router.dart';
import 'routes/route_names.dart';

class FixoApp extends StatefulWidget {
  const FixoApp({super.key, this.session});

  /// Solo para pruebas; normalmente se usa [AuthSession.instance].
  final AuthSession? session;

  @override
  State<FixoApp> createState() => _FixoAppState();
}

class _FixoAppState extends State<FixoApp> with WidgetsBindingObserver {
  final _navigatorKey = GlobalKey<NavigatorState>();
  final _messengerKey = GlobalKey<ScaffoldMessengerState>();

  late final AuthSession _session = widget.session ?? AuthSession.instance;

  /// Notificaciones del teléfono con los avisos nuevos (HU-6.1).
  late final _alerts = NotificationAlerts(navigatorKey: _navigatorKey);

  @override
  void initState() {
    super.initState();
    _alerts.attach();
    WidgetsBinding.instance.addObserver(this);
    _session.addListener(_onSessionChanged);
  }

  @override
  void dispose() {
    _session.removeListener(_onSessionChanged);
    WidgetsBinding.instance.removeObserver(this);
    _alerts.dispose();
    super.dispose();
  }

  /// Al volver a la app se revisa si el usuario ya abrió el enlace de su
  /// correo nuevo, por ejemplo desde la aplicación de correo.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _session.syncConfirmedEmail();
  }

  /// Si la sesión se cerró sin que el usuario lo pidiera (por ejemplo,
  /// porque Firebase la invalidó al confirmar el correo nuevo), se vuelve al
  /// inicio de sesión y se explica por qué.
  void _onSessionChanged() {
    final message = _session.endedMessage;
    if (message == null || _session.isAuthenticated) return;
    _session.clearEndedMessage();
    _navigatorKey.currentState?.pushNamedAndRemoveUntil(
      RouteNames.login,
      (_) => false,
    );
    _messengerKey.currentState
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(duration: const Duration(seconds: 8), content: Text(message)),
      );
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: _navigatorKey,
      scaffoldMessengerKey: _messengerKey,
      title: AppEnvironment.current.isProduction ? 'FIXO' : 'FIXO Dev',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      // Textos del sistema (calendario, copiar y pegar) en español.
      locale: const Locale('es', 'MX'),
      supportedLocales: const [Locale('es', 'MX')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      initialRoute: RouteNames.splash,
      // Evita que Flutter apile una ruta '/' inexistente debajo del arranque,
      // lo que provocaba una flecha de regreso sin destino.
      onGenerateInitialRoutes: (initialRoute) => [
        AppRouter.onGenerateRoute(RouteSettings(name: initialRoute)),
      ],
      onGenerateRoute: AppRouter.onGenerateRoute,
      // En desarrollo, una franja en la esquina evita confundirla con la
      // app de producción.
      builder: AppEnvironment.current.isProduction
          ? null
          : (context, child) => Banner(
              message: 'DEV',
              location: BannerLocation.topEnd,
              color: AppColors.orange,
              child: child ?? const SizedBox.shrink(),
            ),
    );
  }
}
