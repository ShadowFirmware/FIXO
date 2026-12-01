import 'package:firebase_auth/firebase_auth.dart';

import '../../../../core/utils/timeouts.dart';
import '../../../../core/errors/auth_failure.dart';
import '../../../../core/errors/profile_failure.dart';
import '../../../auth/domain/entities/app_user.dart';
import '../../../housing/domain/entities/housing.dart';
import '../../../housing/domain/repositories/housing_repository.dart';
import '../../../housing/data/repositories/housing_repository_impl.dart';
import '../datasources/resident_admin_remote_data_source.dart';
import '../../domain/repositories/resident_admin_repository.dart';

class ResidentAdminRepositoryImpl implements ResidentAdminRepository {
  ResidentAdminRepositoryImpl({
    ResidentAdminRemoteDataSource? remote,
    HousingRepository? housings,
  }) : _remote = remote ?? ResidentAdminRemoteDataSource(),
       _housings = housings ?? HousingRepositoryImpl();

  final ResidentAdminRemoteDataSource _remote;
  final HousingRepository _housings;

  @override
  Future<List<Housing>> listAvailableHousings() =>
      _remote.fetchAvailableHousings().orTimeout();

  @override
  Future<List<Housing>> listHousings() => _remote.fetchHousings().orTimeout();

  @override
  Future<List<AppUser>> listResidents() async {
    final models = await _remote.fetchResidents().orTimeout();
    return models.cast<AppUser>();
  }

  @override
  Future<void> registerResident({
    required String name,
    required String email,
    required String phone,
    required String password,
    required String housingId,
  }) async {
    final normalizedEmail = email.trim().toLowerCase();

    final existing = await _remote
        .fetchUserByEmail(normalizedEmail)
        .orTimeout();
    if (existing != null) {
      throw const ProfileFailure(
        'El correo electrónico ya está registrado por otro usuario.',
      );
    }

    final housing = await _housings.getById(housingId);
    if (housing == null || !housing.active || housing.residentId != null) {
      throw const ProfileFailure(
        'La vivienda seleccionada no está disponible.',
      );
    }

    String uid;
    try {
      uid = await _remote
          .createUser(email: normalizedEmail, password: password)
          .orTimeout();
    } on FirebaseAuthException catch (e) {
      throw _mapAuthException(e);
    } on FirebaseException catch (e) {
      throw const {'unavailable', 'deadline-exceeded'}.contains(e.code)
          ? AuthFailure.network
          : AuthFailure.unknown;
    }

    try {
      await _remote
          .createResidentProfile(
            uid: uid,
            name: name.trim(),
            email: normalizedEmail,
            phone: phone.trim(),
            housingId: housingId,
          )
          .orTimeout();
      await _remote
          .assignHousing(housingId: housingId, residentId: uid)
          .orTimeout();
    } on FirebaseException catch (e) {
      throw const {'unavailable', 'deadline-exceeded'}.contains(e.code)
          ? AuthFailure.network
          : AuthFailure.unknown;
    }
  }

  @override
  Future<void> updateResident({
    required String uid,
    required String name,
    required String email,
    required String phone,
    String? housingId,
    String? previousHousingId,
  }) async {
    final normalizedEmail = email.trim().toLowerCase();
    final existing = await _remote
        .fetchUserByEmail(normalizedEmail)
        .orTimeout();
    if (existing != null && existing.uid != uid) {
      throw const ProfileFailure(
        'El correo electr\u00f3nico ya est\u00e1 registrado por otro usuario.',
      );
    }

    if (housingId != null &&
        housingId.isNotEmpty &&
        housingId != previousHousingId) {
      final housing = await _housings.getById(housingId);
      if (housing == null ||
          !housing.active ||
          (housing.residentId != null && housing.residentId != uid)) {
        throw const ProfileFailure(
          'La vivienda seleccionada no est\u00e1 disponible.',
        );
      }
      if (previousHousingId != null && previousHousingId.isNotEmpty) {
        await _remote.unassignHousing(previousHousingId).orTimeout();
      }
      await _remote
          .assignHousing(housingId: housingId, residentId: uid)
          .orTimeout();
    }

    try {
      await _remote
          .updateResidentProfile(
            uid: uid,
            name: name,
            email: normalizedEmail,
            phone: phone,
            housingId: housingId,
          )
          .orTimeout();
    } on FirebaseException catch (e) {
      throw const {'unavailable', 'deadline-exceeded'}.contains(e.code)
          ? AuthFailure.network
          : AuthFailure.unknown;
    }
  }

  Future<void> _deactivateResident({
    required String uid,
    String? housingId,
  }) async {
    try {
      if (housingId != null && housingId.isNotEmpty) {
        await _remote.unassignHousing(housingId).orTimeout();
      }
      await _remote.deactivateUser(uid).orTimeout();
    } on FirebaseException catch (e) {
      throw const {'unavailable', 'deadline-exceeded'}.contains(e.code)
          ? AuthFailure.network
          : AuthFailure.unknown;
    }
  }

  @override
  Future<void> deleteResident({required String uid, String? housingId}) =>
      _deactivateResident(uid: uid, housingId: housingId);

  @override
  Future<void> removeResident({required String uid, String? housingId}) =>
      _deactivateResident(uid: uid, housingId: housingId);

  @override
  Future<void> deactivateResident({required String uid, String? housingId}) =>
      _deactivateResident(uid: uid, housingId: housingId);

  Future<void> _activateResident({required String uid}) async {
    try {
      await _remote.activateUser(uid).orTimeout();
    } on FirebaseException catch (e) {
      throw const {'unavailable', 'deadline-exceeded'}.contains(e.code)
          ? AuthFailure.network
          : AuthFailure.unknown;
    }
  }

  @override
  Future<void> enableResident({required String uid}) =>
      _activateResident(uid: uid);

  @override
  Future<void> activateResident({required String uid}) =>
      _activateResident(uid: uid);

  AuthFailure _mapAuthException(FirebaseAuthException e) {
    switch (e.code) {
      case 'email-already-in-use':
        return const AuthFailure('El correo electrónico ya está registrado.');
      case 'invalid-email':
        return const AuthFailure('El correo electrónico no es válido.');
      case 'weak-password':
        return const AuthFailure('La contraseña es demasiado débil.');
      case 'network-request-failed':
        return AuthFailure.network;
      default:
        return AuthFailure.unknown;
    }
  }
}
