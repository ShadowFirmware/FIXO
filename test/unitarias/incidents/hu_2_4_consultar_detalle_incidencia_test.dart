import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fixo/features/incidents/data/models/incident_model.dart';
import 'package:fixo/features/incidents/presentation/widgets/evidence_gallery.dart';
import 'package:flutter_test/flutter_test.dart';

/// HU-2.4 Consultar detalles de la incidencia.
/// T-2.4.3 Fotografías y videos de la incidencia, y lectura de la solución
/// y el rechazo.
void main() {
  test('PU-88 lee la solución y el rechazo (HU-2.4)', () {
    final resolved = IncidentModel.fromMap('inc-1', {
      'tipo': 'agua',
      'estado': 'resuelta',
      'solucion': 'Se cambió el empaque',
      'evidenciasDespues': ['https://despues.jpg'],
      'fechaResolucion': Timestamp.fromDate(DateTime(2026, 10, 21)),
    });
    final rejected = IncidentModel.fromMap('inc-2', {
      'tipo': 'luz',
      'estado': 'rechazada',
      'comentarioRechazo': 'Es del área común',
      'fechaRechazo': Timestamp.fromDate(DateTime(2026, 10, 20)),
    });

    expect(resolved.solution, 'Se cambió el empaque');
    expect(resolved.evidenceAfter, ['https://despues.jpg']);
    expect(resolved.resolvedAt, DateTime(2026, 10, 21));
    expect(rejected.rejectionComment, 'Es del área común');
    expect(rejected.rejectedAt, DateTime(2026, 10, 20));
  });

  test('PU-89 distingue fotos y videos de Cloudinary y genera la miniatura '
      'del video', () {
    const photo = 'https://res.cloudinary.com/a60rrjpn/image/upload/v1/1.jpg';
    const video = 'https://res.cloudinary.com/a60rrjpn/video/upload/v1/2.mp4';

    expect(EvidenceGallery.isVideo(photo), isFalse);
    expect(EvidenceGallery.isVideo(video), isTrue);
    expect(
      EvidenceGallery.videoThumbnail(video),
      'https://res.cloudinary.com/a60rrjpn/video/upload/v1/2.jpg',
    );
  });
}
