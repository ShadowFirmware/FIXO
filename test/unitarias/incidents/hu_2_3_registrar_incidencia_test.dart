import 'dart:convert';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fixo/core/errors/incident_failure.dart';
import 'package:fixo/core/utils/validators.dart';
import 'package:fixo/features/auth/domain/entities/app_user.dart';
import 'package:fixo/features/incidents/data/datasources/evidence_storage_data_source.dart';
import 'package:fixo/features/incidents/data/models/incident_model.dart';
import 'package:fixo/features/incidents/data/repositories/incident_repository_impl.dart';
import 'package:fixo/features/incidents/domain/entities/evidence_file.dart';
import 'package:fixo/features/incidents/domain/entities/incident.dart';
import 'package:fixo/features/incidents/domain/entities/new_incident.dart';
import 'package:fixo/features/incidents/domain/usecases/register_incident.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../auth/fakes.dart';
import 'fakes.dart';

/// HU-2.3 Registrar incidencia.
void main() {
  _incidentModel();
  _incidentValidators();
  _evidenceStorage();
  _registerIncident();
}

/// T-2.3.2 Estructura de datos de una incidencia.
void _incidentModel() {
  test('PU-61 lee una incidencia de la colección incidencias', () {
    final incident = IncidentModel.fromMap('inc-1', {
      'folio': 7,
      'nombre': 'Fuga en baño',
      'tipo': 'agua',
      'detalles': 'Gotea la llave del lavabo',
      'viviendaId': 'vivienda-4b',
      'creadaPor': 'uid-residente',
      'estado': 'pendiente',
      'tecnicoId': null,
      'evidenciasAntes': ['https://foto.jpg'],
      'fechaCreacion': Timestamp.fromDate(DateTime(2026, 10, 20)),
    });

    expect(incident.folio, 7);
    expect(incident.reportNumber, 'INC-0007');
    expect(incident.type, IncidentType.water);
    expect(incident.status, IncidentStatus.pending);
    expect(incident.housingId, 'vivienda-4b');
    expect(incident.evidenceBefore, ['https://foto.jpg']);
    expect(incident.createdAt, DateTime(2026, 10, 20));
  });

  test('PU-62 una incidencia nueva se guarda pendiente y sin técnico', () {
    const incident = IncidentModel(
      id: 'inc-1',
      folio: 1,
      title: 'Sin luz',
      type: IncidentType.electricity,
      description: 'No hay luz en la cocina',
      housingId: 'vivienda-4b',
      createdBy: 'uid-residente',
      status: IncidentStatus.pending,
    );

    final data = incident.toFirestore();

    expect(data['estado'], 'pendiente');
    expect(data['tipo'], 'luz');
    expect(data['tecnicoId'], isNull);
    expect(data['horaEstimada'], isNull);
    // La fecha la pone el servidor, no el reloj del teléfono.
    expect(data['fechaCreacion'], isA<FieldValue>());
  });

  test('PU-63 rechaza tipos o estados que no existen', () {
    final base = {'tipo': 'agua', 'estado': 'pendiente'};

    expect(
      () => IncidentModel.fromMap('x', {...base, 'tipo': 'gas'}),
      throwsFormatException,
    );
    expect(
      () => IncidentModel.fromMap('x', {...base, 'estado': 'abierta'}),
      throwsFormatException,
    );
  });
}

/// T-2.3.5 Validación de los campos de la incidencia.
void _incidentValidators() {
  test('PU-75 el título es obligatorio y tiene de 5 a 80 caracteres', () {
    final cases = {
      '': 'Ingresa un título',
      '   ': 'Ingresa un título',
      'Fuga': 'El título debe tener al menos 5 caracteres',
      'A' * 81: 'El título no debe pasar de 80 caracteres',
      'Fuga en baño': null,
    };

    for (final MapEntry(key: title, value: error) in cases.entries) {
      expect(Validators.incidentTitle(title), error, reason: '"$title"');
    }
  });

  test('PU-76 la descripción es obligatoria y tiene de 10 a 500 '
      'caracteres', () {
    final cases = {
      '': 'Describe el problema',
      'Gotea': 'La descripción debe tener al menos 10 caracteres',
      'A' * 501: 'La descripción no debe pasar de 500 caracteres',
      'Gotea la llave del lavabo': null,
    };

    for (final MapEntry(key: text, value: error) in cases.entries) {
      expect(Validators.incidentDescription(text), error, reason: '"$text"');
    }
  });
}

/// T-2.3.4 Carga de las evidencias en Cloudinary.
void _evidenceStorage() {
  late Directory temp;
  late EvidenceFile photo;
  late EvidenceFile video;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('evidencias');
    photo = EvidenceFile(
      path: (File('${temp.path}/foto.jpg')..writeAsBytesSync([1, 2])).path,
      isVideo: false,
    );
    video = EvidenceFile(
      path: (File('${temp.path}/video.mp4')..writeAsBytesSync([3, 4])).path,
      isVideo: true,
    );
  });

  tearDown(() => temp.deleteSync(recursive: true));

  EvidenceStorageDataSource storageWith(MockClient client) =>
      EvidenceStorageDataSource(
        client: client,
        cloudName: 'demo',
        uploadPreset: 'fixo_unsigned',
      );

  test('PU-77 sube fotos y videos a Cloudinary y devuelve sus URLs', () async {
    final requests = <http.BaseRequest>[];
    final storage = storageWith(
      MockClient((request) async {
        requests.add(request);
        final kind = request.url.pathSegments[2];
        return http.Response(
          jsonEncode({'secure_url': 'https://res.cloudinary.com/$kind'}),
          200,
        );
      }),
    );

    final urls = await storage.uploadBefore('inc-1', [photo, video]);

    expect(urls, [
      'https://res.cloudinary.com/image',
      'https://res.cloudinary.com/video',
    ]);
    expect(requests.map((r) => r.url.path), [
      '/v1_1/demo/image/upload',
      '/v1_1/demo/video/upload',
    ]);
  });

  test('PU-78 si Cloudinary rechaza el archivo o no hay conexión se '
      'lanza un error', () async {
    final rejected = storageWith(
      MockClient((_) async => http.Response('{"error": {}}', 400)),
    );
    await expectLater(
      rejected.uploadBefore('inc-1', [photo]),
      throwsA(
        isA<EvidenceUploadException>().having((e) => e.network, 'red', false),
      ),
    );

    final offline = storageWith(
      MockClient((_) async => throw const SocketException('sin red')),
    );
    await expectLater(
      offline.uploadBefore('inc-1', [photo]),
      throwsA(
        isA<EvidenceUploadException>().having((e) => e.network, 'red', true),
      ),
    );
  });
}

/// T-2.3.6 a T-2.3.9 Registro de la incidencia.
void _registerIncident() {
  const data = NewIncident(
    title: '  Fuga en baño ',
    type: IncidentType.water,
    description: ' Gotea la llave del lavabo ',
    evidence: [photo, video],
  );

  late FakeIncidentRemoteDataSource remote;
  late FakeNotifications notifications;

  RegisterIncident registerWith({
    FakeIncidentRemoteDataSource? incidents,
    FakeEvidenceStorage? storage,
  }) => RegisterIncident(
    IncidentRepositoryImpl(
      remote: incidents ?? remote,
      storage: storage ?? FakeEvidenceStorage(),
      notifications: notifications,
    ),
  );

  setUp(() {
    remote = FakeIncidentRemoteDataSource(lastFolio: 6);
    notifications = FakeNotifications(adminIds: ['admin-1', 'admin-2']);
  });

  test('PU-64 registra la incidencia pendiente, con folio y en la vivienda '
      'del residente', () async {
    final incident = await registerWith()(
      resident: TestUsers.resident(),
      data: data,
    );

    expect(incident.reportNumber, 'INC-0007');
    expect(incident.status, IncidentStatus.pending);
    expect(incident.housingId, 'vivienda-4b');
    expect(incident.createdBy, 'uid-residente');
    expect(incident.title, 'Fuga en baño');
    expect(incident.description, 'Gotea la llave del lavabo');
    expect(incident.evidenceBefore, [
      'https://storage/incidencia-1/1.jpg',
      'https://storage/incidencia-1/2.mp4',
    ]);
  });

  test('PU-65 cada incidencia recibe un folio distinto', () async {
    final register = registerWith();
    final first = await register(resident: TestUsers.resident(), data: data);
    final second = await register(resident: TestUsers.resident(), data: data);

    expect(second.folio, first.folio + 1);
    expect(second.id, isNot(first.id));
  });

  test('PU-66 se avisa a los administradores de la nueva incidencia', () async {
    final incident = await registerWith()(
      resident: TestUsers.resident(),
      data: data,
    );

    final notice = notifications.notices.single;
    expect(notice.adminIds, ['admin-1', 'admin-2']);
    expect(notice.incidentId, incident.id);
    expect(notice.title, 'Fuga en baño');
  });

  test('PU-67 sin vivienda asignada o sin ser residente no se registra', () {
    const withoutHousing = AppUser(
      uid: 'uid-sin-vivienda',
      name: 'Ana Ruiz',
      email: 'ana@correo.com',
      phone: '7770000000',
      role: UserRole.resident,
      accountStatus: AccountStatus.active,
    );
    final register = registerWith();

    expect(
      () => register(resident: withoutHousing, data: data),
      throwsA(same(IncidentFailure.noHousing)),
    );
    expect(
      () => register(resident: TestUsers.technician, data: data),
      throwsA(same(IncidentFailure.notResident)),
    );
    expect(remote.created, isEmpty);
  });

  test('PU-68 si fallan las evidencias o Firestore se informa y no se '
      'registra', () async {
    await expectLater(
      registerWith(
        storage: FakeEvidenceStorage(error: const EvidenceUploadException()),
      )(resident: TestUsers.resident(), data: data),
      throwsA(same(IncidentFailure.evidenceUpload)),
    );
    await expectLater(
      registerWith(
        incidents: FakeIncidentRemoteDataSource(
          error: firestoreError('unavailable'),
        ),
      )(resident: TestUsers.resident(), data: data),
      throwsA(same(IncidentFailure.network)),
    );

    expect(remote.created, isEmpty);
    expect(notifications.notices, isEmpty);
  });
}
