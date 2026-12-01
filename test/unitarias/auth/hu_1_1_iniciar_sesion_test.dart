import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:fixo/app/routes/route_names.dart';
import 'package:fixo/core/errors/auth_failure.dart';
import 'package:fixo/core/utils/validators.dart';
import 'package:fixo/features/auth/data/models/user_model.dart';
import 'package:fixo/features/auth/data/repositories/auth_repository_impl.dart';
import 'package:fixo/features/auth/domain/entities/app_user.dart';
import 'package:fixo/features/auth/domain/usecases/sign_in.dart';
import 'package:fixo/features/auth/presentation/providers/login_view_model.dart';
import 'package:fixo/features/auth/presentation/screens/login_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

/// HU-1.1 Iniciar sesión.
void main() {
  _userModel();
  _authRepositoryImpl();
  _loginViewModel();
  _validators();
  _roleRedirect();
  _loginScreen();
}

/// T-1.1.2 Estructura de datos para usuarios y credenciales.
void _userModel() {
  group('UserModel.fromMap', () {
    test('PU-01 lee un residente con todos sus campos', () {
      final suspendedUntil = DateTime(2026, 11, 1);
      final user = UserModel.fromMap('uid-1', {
        'nombre': 'María López',
        'correo': 'maria@correo.com',
        'telefono': '7771112233',
        'rol': 'residente',
        'estadoCuenta': 'suspendida',
        'estadoConducta': 'medio',
        'reportesValidados': 2,
        'suspendidaHasta': Timestamp.fromDate(suspendedUntil),
        'viviendaId': 'vivienda-4b',
      });

      expect(user.uid, 'uid-1');
      expect(user.name, 'María López');
      expect(user.email, 'maria@correo.com');
      expect(user.role, UserRole.resident);
      expect(user.accountStatus, AccountStatus.suspended);
      expect(user.conductStatus, ConductStatus.medium);
      expect(user.validatedReports, 2);
      expect(user.suspendedUntil, suspendedUntil);
      expect(user.housingId, 'vivienda-4b');
    });

    test('PU-02 reconoce los tres roles del sistema', () {
      Map<String, dynamic> withRole(String role) => {
        'rol': role,
        'estadoCuenta': 'activa',
      };

      expect(UserModel.fromMap('a', withRole('admin')).role, UserRole.admin);
      expect(
        UserModel.fromMap('r', withRole('residente')).role,
        UserRole.resident,
      );
      expect(
        UserModel.fromMap('t', withRole('tecnico')).role,
        UserRole.technician,
      );
    });

    test('PU-03 rechaza un documento con rol no válido', () {
      expect(
        () => UserModel.fromMap('x', {
          'rol': 'Residente',
          'estadoCuenta': 'activa',
        }),
        throwsFormatException,
      );
    });

    test('PU-04 rechaza un documento sin estado de cuenta', () {
      expect(
        () => UserModel.fromMap('x', {'rol': 'admin'}),
        throwsFormatException,
      );
    });
  });

  group('UserModel.toFirestore', () {
    test('PU-05 no guarda contraseña ni campos de otros roles', () {
      const admin = UserModel(
        uid: 'a',
        name: 'Admin',
        email: 'admin@correo.com',
        phone: '7771234567',
        role: UserRole.admin,
        accountStatus: AccountStatus.active,
      );

      final data = admin.toFirestore();

      expect(data.keys, isNot(contains('contrasena')));
      expect(data.keys, isNot(contains('password')));
      expect(data.keys, isNot(contains('estadoConducta')));
      expect(data.keys, isNot(contains('viviendaId')));
      expect(data['rol'], 'admin');
      expect(data['estadoCuenta'], 'activa');
    });

    test('PU-06 un técnico nuevo inicia con conducta buena y disponible', () {
      const technician = UserModel(
        uid: 't',
        name: 'Juan',
        email: 'juan@correo.com',
        phone: '7774445566',
        role: UserRole.technician,
        accountStatus: AccountStatus.active,
        specialty: 'plomeria',
      );

      final data = technician.toFirestore();

      expect(data['estadoConducta'], 'bueno');
      expect(data['reportesValidados'], 0);
      expect(data['disponible'], true);
      expect(data['especialidad'], 'plomeria');
    });
  });
}

/// T-1.1.3 Validación de credenciales y T-1.1.4 Control de acceso y sesión.
void _authRepositoryImpl() {
  FakeAuthRemoteDataSource dataSourceWith(List<UserModel> users) {
    return FakeAuthRemoteDataSource(
      passwords: {for (final u in users) u.email: TestUsers.password},
      profiles: {for (final u in users) u.uid: u},
    );
  }

  group('Validación de credenciales (T-1.1.3)', () {
    test(
      'PU-07 credenciales válidas devuelven el perfil del usuario',
      () async {
        final repository = AuthRepositoryImpl(
          remote: dataSourceWith([TestUsers.resident()]),
        );

        final user = await repository.signIn(
          email: 'maria@correo.com',
          password: TestUsers.password,
        );

        expect(user.uid, 'uid-residente');
        expect(user.role, UserRole.resident);
      },
    );

    test('PU-08 contraseña incorrecta lanza credenciales no válidas', () async {
      final repository = AuthRepositoryImpl(
        remote: dataSourceWith([TestUsers.resident()]),
      );

      expect(
        repository.signIn(email: 'maria@correo.com', password: 'otra-clave'),
        throwsA(AuthFailure.invalidCredentials),
      );
    });

    test('PU-09 correo no registrado lanza credenciales no válidas', () async {
      final repository = AuthRepositoryImpl(
        remote: dataSourceWith([TestUsers.resident()]),
      );

      expect(
        repository.signIn(
          email: 'nadie@correo.com',
          password: TestUsers.password,
        ),
        throwsA(AuthFailure.invalidCredentials),
      );
    });

    test(
      'PU-10 los errores de credenciales de Firebase muestran el mismo mensaje',
      () async {
        for (final code in [
          'invalid-credential',
          'invalid-email',
          'wrong-password',
          'user-not-found',
          'user-disabled',
        ]) {
          final repository = AuthRepositoryImpl(
            remote: FakeAuthRemoteDataSource(
              signInError: FirebaseAuthException(code: code),
            ),
          );

          await expectLater(
            repository.signIn(email: 'a@b.com', password: 'x'),
            throwsA(AuthFailure.invalidCredentials),
            reason: code,
          );
        }
      },
    );

    test('PU-11 demasiados intentos muestra el mensaje correspondiente', () {
      final repository = AuthRepositoryImpl(
        remote: FakeAuthRemoteDataSource(
          signInError: FirebaseAuthException(code: 'too-many-requests'),
        ),
      );

      expect(
        repository.signIn(email: 'a@b.com', password: 'x'),
        throwsA(AuthFailure.tooManyRequests),
      );
    });

    test('PU-12 sin internet muestra el mensaje de conexión', () {
      final repository = AuthRepositoryImpl(
        remote: FakeAuthRemoteDataSource(
          signInError: FirebaseAuthException(code: 'network-request-failed'),
        ),
      );

      expect(
        repository.signIn(email: 'a@b.com', password: 'x'),
        throwsA(AuthFailure.network),
      );
    });

    test(
      'PU-13 cuenta sin documento en usuarios se rechaza y cierra sesión',
      () async {
        final remote = FakeAuthRemoteDataSource(
          passwords: {'huerfano@correo.com': TestUsers.password},
        );
        final repository = AuthRepositoryImpl(remote: remote);

        await expectLater(
          repository.signIn(
            email: 'huerfano@correo.com',
            password: TestUsers.password,
          ),
          throwsA(AuthFailure.notRegistered),
        );
        expect(remote.signOutCalls, 1);
        expect(remote.currentUid, isNull);
      },
    );

    test('PU-14 sin permiso para leer usuarios cierra la sesión', () async {
      final remote = FakeAuthRemoteDataSource(
        passwords: {'maria@correo.com': TestUsers.password},
        profiles: {'uid-residente': TestUsers.resident()},
        fetchError: firestoreError('permission-denied'),
      );
      final repository = AuthRepositoryImpl(remote: remote);

      await expectLater(
        repository.signIn(
          email: 'maria@correo.com',
          password: TestUsers.password,
        ),
        throwsA(AuthFailure.unknown),
      );
      expect(remote.signOutCalls, 1);
    });
  });

  group('Control de acceso (T-1.1.4)', () {
    Future<AppUser> signInAs(UserModel user) {
      return AuthRepositoryImpl(remote: dataSourceWith([user]))
          .signIn(email: user.email, password: TestUsers.password);
    }

    test('PU-15 cuenta dada de baja no puede iniciar sesión', () {
      expect(
        signInAs(TestUsers.resident(status: AccountStatus.removed)),
        throwsA(AuthFailure.accountRemoved),
      );
    });

    test('PU-16 cuenta deshabilitada no puede iniciar sesión', () {
      expect(
        signInAs(TestUsers.resident(status: AccountStatus.disabled)),
        throwsA(AuthFailure.accountDisabled),
      );
    });

    test('PU-17 cuenta suspendida vigente no puede iniciar sesión', () {
      final until = DateTime.now().add(const Duration(days: 5));

      expect(
        signInAs(
          TestUsers.resident(
            status: AccountStatus.suspended,
            suspendedUntil: until,
          ),
        ),
        throwsA(
          isA<AuthFailure>().having(
            (f) => f.message,
            'message',
            contains('suspendida hasta el'),
          ),
        ),
      );
    });

    test('PU-18 suspensión vencida permite iniciar sesión', () async {
      final user = await signInAs(
        TestUsers.resident(
          status: AccountStatus.suspended,
          suspendedUntil: DateTime.now().subtract(const Duration(days: 1)),
        ),
      );

      expect(user.uid, 'uid-residente');
    });

    test('PU-19 cuenta rechazada deja la sesión cerrada', () async {
      final remote = dataSourceWith([
        TestUsers.resident(status: AccountStatus.removed),
      ]);

      await expectLater(
        AuthRepositoryImpl(remote: remote)
            .signIn(email: 'maria@correo.com', password: TestUsers.password),
        throwsA(isA<AuthFailure>()),
      );
      expect(remote.currentUid, isNull);
    });
  });

  group('Sesión (T-1.1.4)', () {
    test('PU-20 sin sesión guardada restoreSession devuelve null', () async {
      final repository = AuthRepositoryImpl(remote: FakeAuthRemoteDataSource());

      expect(await repository.restoreSession(), isNull);
    });

    test('PU-21 con sesión guardada recupera al usuario', () async {
      final repository = AuthRepositoryImpl(
        remote: FakeAuthRemoteDataSource(
          profiles: {'uid-admin': TestUsers.admin},
          currentUid: 'uid-admin',
        ),
      );

      final user = await repository.restoreSession();

      expect(user?.role, UserRole.admin);
    });

    test(
      'PU-22 sesión guardada de una cuenta dada de baja no se recupera',
      () async {
        final remote = FakeAuthRemoteDataSource(
          profiles: {
            'uid-residente': TestUsers.resident(status: AccountStatus.removed),
          },
          currentUid: 'uid-residente',
        );

        expect(
          await AuthRepositoryImpl(remote: remote).restoreSession(),
          isNull,
        );
        expect(remote.currentUid, isNull);
      },
    );

    test('PU-23 cerrar sesión borra la sesión guardada', () async {
      final remote = FakeAuthRemoteDataSource(currentUid: 'uid-admin');

      await AuthRepositoryImpl(remote: remote).signOut();

      expect(remote.currentUid, isNull);
    });
  });
}

/// T-1.1.3 Validación de credenciales y T-1.1.6 Mensajes de error.
void _loginViewModel() {
  LoginViewModel viewModelWith(FakeAuthRepository repository) =>
      LoginViewModel(signIn: SignIn(repository));

  test(
    'PU-24 inicio de sesión exitoso devuelve el usuario sin error',
    () async {
      final viewModel = viewModelWith(
        FakeAuthRepository(user: TestUsers.technician),
      );

      final user = await viewModel.signIn(
        email: 'juan@correo.com',
        password: TestUsers.password,
      );

      expect(user?.role, UserRole.technician);
      expect(viewModel.errorMessage, isNull);
      expect(viewModel.isLoading, isFalse);
    },
  );

  test(
    'PU-25 credenciales inválidas dejan el mensaje de error (T-1.1.6)',
    () async {
      final viewModel = viewModelWith(
        FakeAuthRepository(error: AuthFailure.invalidCredentials),
      );

      final user = await viewModel.signIn(
        email: 'maria@correo.com',
        password: 'incorrecta',
      );

      expect(user, isNull);
      expect(
        viewModel.errorMessage,
        'El correo o la contraseña no son válidos.',
      );
      expect(viewModel.isLoading, isFalse);
    },
  );

  test('PU-26 un error inesperado muestra un mensaje genérico', () async {
    final viewModel = viewModelWith(
      FakeAuthRepository(error: StateError('fallo')),
    );

    await viewModel.signIn(email: 'a@b.com', password: 'x');

    expect(viewModel.errorMessage, AuthFailure.unknown.message);
  });

  test('PU-27 indica que está cargando mientras valida', () async {
    final viewModel = viewModelWith(FakeAuthRepository(user: TestUsers.admin));
    final loadingStates = <bool>[];
    viewModel.addListener(() => loadingStates.add(viewModel.isLoading));

    await viewModel.signIn(email: 'admin@correo.com', password: 'x');

    expect(loadingStates, [true, false]);
  });
}

/// T-1.1.6 Mensajes de error en el formulario de inicio de sesión.
void _validators() {
  group('Validators.email', () {
    test('PU-28 correo vacío pide ingresar el correo', () {
      expect(Validators.email(''), 'Ingresa tu correo');
      expect(Validators.email('   '), 'Ingresa tu correo');
      expect(Validators.email(null), 'Ingresa tu correo');
    });

    test('PU-29 correo con formato incorrecto se rechaza', () {
      for (final email in ['maria', 'maria@', 'maria@correo', '@correo.com']) {
        expect(Validators.email(email), 'Correo no válido', reason: email);
      }
    });

    test('PU-30 correo válido no muestra error', () {
      expect(Validators.email('maria@correo.com'), isNull);
      expect(Validators.email('  20233tn111@utez.edu.mx  '), isNull);
    });
  });

  group('Validators.requiredPassword', () {
    test('PU-31 contraseña vacía pide ingresar la contraseña', () {
      expect(Validators.requiredPassword(''), 'Ingresa tu contraseña');
      expect(Validators.requiredPassword(null), 'Ingresa tu contraseña');
    });

    test('PU-32 contraseña escrita no muestra error', () {
      expect(Validators.requiredPassword('Password123'), isNull);
    });
  });
}

/// T-1.1.5 Redirigir al usuario según su rol.
void _roleRedirect() {
  test('PU-33 el residente va a la pantalla del residente', () {
    expect(RouteNames.homeFor(UserRole.resident), RouteNames.residentShell);
  });

  test('PU-34 el técnico va a la pantalla del técnico', () {
    expect(RouteNames.homeFor(UserRole.technician), RouteNames.technicianHome);
  });

  test('PU-35 el administrador va a la pantalla del administrador', () {
    expect(RouteNames.homeFor(UserRole.admin), RouteNames.adminHome);
  });
}

/// T-1.1.1 Pantalla de inicio de sesión (antes en test/widget_test.dart).
void _loginScreen() {
  Future<void> pumpLogin(WidgetTester tester) =>
      tester.pumpWidget(const MaterialApp(home: LoginScreen()));

  testWidgets('Muestra el formulario de inicio de sesión', (tester) async {
    await pumpLogin(tester);

    expect(find.text('¡Bienvenido!'), findsOneWidget);
    expect(find.text('Correo electrónico'), findsOneWidget);
    expect(find.text('Contraseña'), findsOneWidget);
    expect(find.text('Iniciar sesión'), findsOneWidget);
  });

  testWidgets('Muestra errores si se envía el formulario vacío', (
    tester,
  ) async {
    await pumpLogin(tester);

    await tester.tap(find.text('Iniciar sesión'));
    await tester.pump();

    expect(find.text('Ingresa tu correo'), findsOneWidget);
    expect(find.text('Ingresa tu contraseña'), findsOneWidget);
  });

  testWidgets('Muestra error si el correo no tiene formato válido', (
    tester,
  ) async {
    await pumpLogin(tester);

    await tester.enterText(find.byType(TextFormField).first, 'maria');
    await tester.tap(find.text('Iniciar sesión'));
    await tester.pump();

    expect(find.text('Correo no válido'), findsOneWidget);
  });
}
