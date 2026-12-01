import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';

import '../../../../core/constants/firestore_collections.dart';
import '../../../../firebase_options.dart';
import '../../../auth/data/models/user_model.dart';
import '../models/account_activation_plan.dart';
import '../models/email_change_plan.dart';

class TechnicianAdminRemoteDataSource {
  TechnicianAdminRemoteDataSource({
    FirebaseFirestore? firestore,
    FirebaseAuth? secondaryAuth,
  }) : _firestoreOverride = firestore,
       _secondaryAuthOverride = secondaryAuth;

  final FirebaseFirestore? _firestoreOverride;
  final FirebaseAuth? _secondaryAuthOverride;

  FirebaseFirestore get _firestore =>
      _firestoreOverride ?? FirebaseFirestore.instance;

  Future<String> createUser({
    required String email,
    required String password,
  }) async {
    final auth = _secondaryAuthOverride ?? await _secondaryAuth();
    try {
      final credential = await auth.createUserWithEmailAndPassword(
        email: email,
        password: password,
      );
      final uid = credential.user!.uid;
      await auth.signOut();
      return uid;
    } on FirebaseAuthException {
      rethrow;
    }
  }

  Future<FirebaseAuth> _secondaryAuth() async {
    FirebaseApp app;
    try {
      app = Firebase.app('TechnicianRegistration');
    } catch (_) {
      app = await Firebase.initializeApp(
        name: 'TechnicianRegistration',
        options: DefaultFirebaseOptions.currentPlatform,
      );
    }
    return FirebaseAuth.instanceFor(app: app);
  }

  Future<List<UserModel>> fetchTechnicians() async {
    final snapshot = await _firestore
        .collection(FirestoreCollections.users)
        .where('rol', isEqualTo: 'tecnico')
        .get();
    return snapshot.docs.map(UserModel.fromFirestore).toList();
  }

  Future<UserModel?> fetchUserByEmail(String email) async {
    final snapshot = await _firestore
        .collection(FirestoreCollections.users)
        .where('correo', isEqualTo: email.trim().toLowerCase())
        .limit(1)
        .get();
    if (snapshot.docs.isEmpty) return null;
    return UserModel.fromFirestore(snapshot.docs.first);
  }

  Future<void> createTechnicianProfile({
    required String uid,
    required String name,
    required String email,
    required String phone,
    required String specialty,
  }) async {
    final now = DateTime.now();
    await _firestore.collection(FirestoreCollections.users).doc(uid).set({
      'nombre': name,
      'correo': email.trim().toLowerCase(),
      'telefono': phone.trim(),
      'rol': 'tecnico',
      'estadoCuenta': 'activa',
      'estadoConducta': 'bueno',
      'especialidad': specialty.trim(),
      'disponible': true,
      'reportesValidados': 0,
      'creadoEn': now.toIso8601String(),
      'fechaRegistro': now,
    });
  }

  Future<void> updateTechnicianProfile({
    required String uid,
    required String name,
    required String email,
    required String phone,
    String? specialty,
  }) async {
    final ref = _firestore.collection(FirestoreCollections.users).doc(uid);
    final current = (await ref.get()).data()?['correo'] as String?;
    // El correo de acceso no se puede cambiar desde aquí: queda pendiente
    // hasta que el usuario confirme el enlace (ver [EmailChangePlan]).
    final data = <String, dynamic>{
      'nombre': name,
      'telefono': phone.trim(),
      ...EmailChangePlan.update(currentEmail: current, newEmail: email),
    };
    if (specialty != null) data['especialidad'] = specialty.trim();
    await ref.update(data);
  }

  Future<void> deleteTechnicianProfile(String uid) async {
    await _firestore.collection(FirestoreCollections.users).doc(uid).delete();
  }

  Future<void> deactivateUser(String uid) async {
    await _firestore.collection(FirestoreCollections.users).doc(uid).update({
      'estadoCuenta': 'baja',
      'disponible': false,
    });
  }

  /// Vuelve a habilitar al técnico [uid] y, si su cuenta estaba
  /// deshabilitada, le avisa en la misma transacción (HU-7.4).
  Future<void> activateUser(String uid) {
    final ref = _firestore.collection(FirestoreCollections.users).doc(uid);
    return _firestore.runTransaction((transaction) async {
      final user = (await transaction.get(ref)).data();
      final notice = AccountActivationPlan.notice(uid: uid, user: user);
      transaction.update(ref, AccountActivationPlan.update(technician: true));
      if (notice != null) {
        transaction.set(
          _firestore.collection(FirestoreCollections.notifications).doc(),
          notice,
        );
      }
    });
  }
}
