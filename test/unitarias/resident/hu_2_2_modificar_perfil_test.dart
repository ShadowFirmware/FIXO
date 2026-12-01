import 'package:firebase_auth/firebase_auth.dart';
import 'package:fixo/core/errors/auth_failure.dart';
import 'package:fixo/core/errors/profile_failure.dart';
import 'package:fixo/core/utils/validators.dart';
import 'package:fixo/features/auth/data/models/user_model.dart';
import 'package:fixo/features/auth/data/repositories/auth_repository_impl.dart';
import 'package:fixo/features/auth/domain/entities/app_user.dart';
import 'package:fixo/features/auth/presentation/providers/auth_session.dart';
import 'package:fixo/features/resident/data/datasources/profile_remote_data_source.dart';
import 'package:fixo/features/resident/data/repositories/profile_repository_impl.dart';
import 'package:fixo/features/resident/presentation/providers/edit_profile_view_model.dart';
import 'package:fixo/features/resident/presentation/providers/profile_view_model.dart';
import 'package:flutter_test/flutter_test.dart';

import '../auth/fakes.dart';
import 'housing_fakes.dart';
import 'fakes.dart';

/// HU-2.2 Modificar perfil del residente.
void main() {
  _editProfileViewModel();
  _profileRepositoryImpl();
  _profileValidators();
  _confirmedEmail();
}

/// HU-2.2 Modificar perfil.
void _editProfileViewModel() {
  late AuthSession session;
  late FakeProfileRepository profiles;

  EditProfileViewModel createViewModel({
    FakeHousingRepository? housings,
    FakeProfileRepository? repository,
  }) {
    final vm = EditProfileViewModel(
      session: session,
      housings: housings ?? FakeHousingRepository(),
      profiles: repository ?? profiles,
    );
    addTearDown(vm.dispose);
    return vm;
  }

  setUp(() {
    session = AuthSession.withRepository(FakeAuthRepository())
      ..start(TestUsers.resident());
    profiles = FakeProfileRepository();
  });

  test('PU-52 el formulario se llena con los datos actuales del '
      'residente', () async {
    final vm = createViewModel();
    await pumpEventQueue();

    expect(vm.initialName, 'María López Hernández');
    expect(vm.initialPhone, '7771112233');
    expect(vm.email, 'maria@correo.com');
    expect(vm.housing, 'Torre A – 4B');
  });

  test('PU-53 la vivienda se muestra aunque no se pueda consultar', () async {
    final failing = createViewModel(
      housings: FakeHousingRepository(error: StateError('sin red')),
    );
    await pumpEventQueue();

    expect(failing.housing, 'No disponible');
  });

  test('PU-54 solo hay cambios si el nombre o el teléfono son '
      'distintos', () {
    final vm = createViewModel();

    vm.edit(name: '  María López Hernández ', phone: '7771112233');
    expect(vm.hasChanges, isFalse);

    vm.edit(name: 'María López', phone: '7771112233');
    expect(vm.hasChanges, isTrue);

    vm.edit(name: 'María López Hernández', phone: '7779998877');
    expect(vm.hasChanges, isTrue);
  });

  test('PU-55 con datos inválidos informa el error y no guarda', () async {
    final vm = createViewModel();

    vm.edit(name: 'María', phone: '777');
    expect(await vm.save(), isFalse);
    expect(vm.errorMessage, 'El teléfono debe tener 10 dígitos');

    vm.edit(name: 'M4ría', phone: '7779998877');
    expect(await vm.save(), isFalse);
    expect(vm.errorMessage, 'El nombre solo puede tener letras');

    expect(profiles.saved, isEmpty);
    expect(session.currentUser!.phone, '7771112233');
  });

  test('PU-56 al guardar se actualiza el perfil mostrado', () async {
    final vm = createViewModel();
    final profile = ProfileViewModel(
      session: session,
      housings: FakeHousingRepository(),
    );
    addTearDown(profile.dispose);

    vm.edit(name: '  María   López ', phone: ' 7779998877 ');
    final saved = await vm.save();

    expect(saved, isTrue);
    expect(profiles.saved.single, (
      uid: 'uid-residente',
      name: 'María López',
      email: 'maria@correo.com',
      phone: '7779998877',
    ));
    expect(profile.name, 'María López');
    expect(profile.phone, '7779998877');
    // Lo que no se edita se conserva.
    expect(session.currentUser!.housingId, 'vivienda-4b');
    expect(vm.hasChanges, isFalse);
  });

  test('PU-57 si falla el guardado se informa y no cambia el perfil', () async {
    final vm = createViewModel(
      repository: FakeProfileRepository(error: ProfileFailure.network),
    );

    vm.edit(name: 'María López', phone: '7779998877');

    expect(await vm.save(), isFalse);
    expect(vm.errorMessage, ProfileFailure.network.message);
    expect(vm.isSaving, isFalse);
    expect(session.currentUser!.name, 'María López Hernández');
  });
}

/// T-2.2.6 Guardado de los cambios del perfil.
void _profileRepositoryImpl() {
  test('PU-58 los errores de Firestore se traducen a mensajes para el '
      'residente', () async {
    final cases = {
      'unavailable': ProfileFailure.network,
      'permission-denied': ProfileFailure.permissionDenied,
      'not-found': ProfileFailure.notFound,
      'internal': ProfileFailure.unknown,
    };

    for (final MapEntry(key: code, value: failure) in cases.entries) {
      final repository = ProfileRepositoryImpl(
        remote: _FailingDataSource(code),
      );
      await expectLater(
        repository.updateContactInfo(
          uid: 'u',
          name: 'Ana',
          email: 'a@b.com',
          phone: '1',
        ),
        throwsA(same(failure)),
        reason: code,
      );
    }
  });
}

/// T-2.2.5 Validación de los campos del perfil.
void _profileValidators() {
  test('PU-59 el nombre debe tener entre 3 y 80 caracteres y solo letras', () {
    final cases = {
      '': 'Ingresa tu nombre',
      '   ': 'Ingresa tu nombre',
      'Al': 'El nombre es demasiado corto',
      'A' * 81: 'El nombre no debe pasar de 80 caracteres',
      'María 123': 'El nombre solo puede tener letras',
      'Ana@Ruiz': 'El nombre solo puede tener letras',
      'María José Núñez': null,
      "Ana O'Connor-Ruiz": null,
    };

    for (final MapEntry(key: name, value: error) in cases.entries) {
      expect(Validators.name(name), error, reason: '"$name"');
    }
  });

  test('PU-60 el teléfono debe tener exactamente 10 dígitos', () {
    final cases = {
      '': 'Ingresa tu teléfono',
      '777111223': 'El teléfono debe tener 10 dígitos',
      '77711122334': 'El teléfono debe tener 10 dígitos',
      '777-111-22': 'El teléfono debe tener 10 dígitos',
      '7771112233': null,
      ' 7771112233 ': null,
    };

    for (final MapEntry(key: phone, value: error) in cases.entries) {
      expect(Validators.phone(phone), error, reason: '"$phone"');
    }
  });
}

/// Datasource que siempre falla con el error indicado.
class _FailingDataSource implements ProfileRemoteDataSource {
  _FailingDataSource(this.code);
  final String code;
  @override
  Future<void> updateContactInfo({
    required String uid,
    required String name,
    required String email,
    required String phone,
  }) async => throw firestoreError(code);
  @override
  Future<void> requestEmailChange({
    required String uid,
    required String email,
  }) async => throw firestoreError(code);
}

/// Correo nuevo confirmado con la sesión abierta: se aplica sin cerrar la
/// sesión, o se pide entrar de nuevo si Firebase ya la cerró.
void _confirmedEmail() {
  /// Residente que pidió cambiar su correo a `nuevo@correo.com`.
  UserModel residentWithPending() => const UserModel(
    uid: 'uid-residente',
    name: 'María López Hernández',
    email: 'maria@correo.com',
    phone: '7771112233',
    role: UserRole.resident,
    accountStatus: AccountStatus.active,
    housingId: 'vivienda-4b',
    pendingEmail: 'nuevo@correo.com',
    pendingEmailLinkSent: true,
  );

  /// Sesión abierta con el correo que tiene Authentication.
  FakeAuthRemoteDataSource remote(String authEmail, {UserModel? user}) {
    final profile = user ?? residentWithPending();
    return FakeAuthRemoteDataSource(
      profiles: {profile.uid: profile},
      currentUid: profile.uid,
      currentEmail: authEmail,
    );
  }

  group('correo confirmado con la sesión abierta', () {
    test('PU-750 si ya se abrió el enlace, se aplica el correo nuevo sin '
        'cerrar la sesión', () async {
      final source = remote('nuevo@correo.com');
      final user = await AuthRepositoryImpl(remote: source)
          .syncConfirmedEmail('uid-residente');

      expect(source.reloadCalls, 1);
      expect(source.confirmedEmails, {'uid-residente': 'nuevo@correo.com'});
      expect(user?.email, 'nuevo@correo.com');
      expect(source.signOutCalls, 0);
    });

    test('PU-751 sin cambio pendiente o sin abrir el enlace no cambia '
        'nada', () async {
      final withoutPending = remote(
        'maria@correo.com',
        user: const UserModel(
          uid: 'uid-residente',
          name: 'María López Hernández',
          email: 'maria@correo.com',
          phone: '7771112233',
          role: UserRole.resident,
          accountStatus: AccountStatus.active,
        ),
      );
      expect(
        await AuthRepositoryImpl(remote: withoutPending)
            .syncConfirmedEmail('uid-residente'),
        isNull,
      );
      // Sin cambio pendiente ni siquiera se consulta Authentication.
      expect(withoutPending.reloadCalls, 0);

      final notConfirmed = remote('maria@correo.com');
      expect(
        await AuthRepositoryImpl(remote: notConfirmed)
            .syncConfirmedEmail('uid-residente'),
        isNull,
      );
      expect(notConfirmed.reloadCalls, 1);
      expect(notConfirmed.confirmedEmails, isEmpty);
    });

    test('PU-752 si Firebase cerró la sesión por el cambio, se pide entrar '
        'con el correo nuevo; sin conexión se reintenta después', () async {
      final ended = remote('maria@correo.com')
        ..reloadError = FirebaseAuthException(code: 'user-token-expired');
      await expectLater(
        AuthRepositoryImpl(remote: ended).syncConfirmedEmail('uid-residente'),
        throwsA(
          isA<AuthFailure>().having(
            (f) => f.message,
            'message',
            contains('nuevo@correo.com'),
          ),
        ),
      );
      expect(ended.signOutCalls, 1);

      final offline = remote('maria@correo.com')
        ..reloadError = FirebaseAuthException(code: 'network-request-failed');
      expect(
        await AuthRepositoryImpl(remote: offline)
            .syncConfirmedEmail('uid-residente'),
        isNull,
      );
      expect(offline.signOutCalls, 0);
    });

    test('PU-753 al abrir la app se aplica el correo confirmado; si la '
        'sesión ya no es válida, se pide iniciar sesión', () async {
      final confirmed = remote('nuevo@correo.com');
      final user = await AuthRepositoryImpl(remote: confirmed).restoreSession();
      expect(confirmed.reloadCalls, 1);
      expect(user?.email, 'nuevo@correo.com');
      expect(confirmed.confirmedEmails, {'uid-residente': 'nuevo@correo.com'});

      final ended = remote('maria@correo.com')
        ..reloadError = FirebaseAuthException(code: 'user-token-expired');
      expect(await AuthRepositoryImpl(remote: ended).restoreSession(), isNull);
      expect(ended.signOutCalls, 1);

      // Sin conexión entra con lo que ya tiene.
      final offline = remote('maria@correo.com')
        ..reloadError = FirebaseAuthException(code: 'network-request-failed');
      expect(
        (await AuthRepositoryImpl(remote: offline).restoreSession())?.email,
        'maria@correo.com',
      );
    });

    test('PU-754 la sesión muestra el correo nuevo o se cierra con el motivo; '
        'el perfil lo revisa al abrirse', () async {
      final repository = FakeAuthRepository()
        ..syncedUser = residentWithPending().copyWithEmail('nuevo@correo.com');
      final session = AuthSession.withRepository(repository)
        ..start(residentWithPending());
      var changes = 0;
      session.addListener(() => changes++);

      await session.syncConfirmedEmail();
      expect(session.currentUser?.email, 'nuevo@correo.com');
      expect(changes, 1);
      expect(session.endedMessage, isNull);

      repository
        ..syncedUser = null
        ..syncError = AuthFailure.emailChanged('nuevo@correo.com');
      await session.syncConfirmedEmail();
      expect(session.isAuthenticated, isFalse);
      expect(session.endedMessage, contains('nuevo@correo.com'));
      session.clearEndedMessage();
      expect(session.endedMessage, isNull);

      // Sin sesión no se revisa nada.
      final calls = repository.syncedUids.length;
      await session.syncConfirmedEmail();
      expect(repository.syncedUids, hasLength(calls));

      // Al abrir el perfil se revisa el correo.
      final profileRepository = FakeAuthRepository();
      final profileSession = AuthSession.withRepository(profileRepository)
        ..start(residentWithPending());
      final viewModel = ProfileViewModel(
        session: profileSession,
        housings: FakeHousingRepository(),
      );
      addTearDown(viewModel.dispose);
      await pumpEventQueue();
      expect(profileRepository.syncedUids, ['uid-residente']);
    });
  });
}
