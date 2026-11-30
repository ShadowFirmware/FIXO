import '../../../housing/domain/entities/housing.dart';
import '../../../incidents/domain/entities/incident.dart';

/// Incidencia asignada al técnico (HU-3.3), con el lugar y el residente
/// que la reportó, para que sepa a dónde ir y a quién contactar.
class AssignedIncident {
  const AssignedIncident({
    required this.incident,
    required this.housingLabel,
    required this.residentName,
    this.housing,
    this.residentPhone,
    this.residentEmail,
    this.residentRemoved = false,
    this.currentResidentName,
    this.currentResidentPhone,
    this.currentResidentEmail,
  });

  final Incident incident;

  /// Departamento o lugar, por ejemplo "Torre A – 4B".
  final String housingLabel;

  /// Vivienda donde se reportó la incidencia (HU-3.4), o `null` si ya no
  /// existe.
  final Housing? housing;

  /// Nombre del residente que registró la incidencia.
  final String residentName;

  /// Teléfono y correo del residente, o `null` si no los tiene registrados.
  final String? residentPhone;
  final String? residentEmail;

  /// La cuenta del residente que registró la incidencia está dada de baja.
  final bool residentRemoved;

  /// Residente activo de la vivienda, si ya no es quien registró la
  /// incidencia (por ejemplo, porque aquel se dio de baja): es a quien hay
  /// que contactar. `null` si es el mismo o la vivienda no tiene residente.
  final String? currentResidentName;
  final String? currentResidentPhone;
  final String? currentResidentEmail;

  /// La vivienda tiene otro residente distinto de quien reportó.
  bool get hasOtherResident => currentResidentName != null;

  String get id => incident.id;
  IncidentStatus get status => incident.status;
}
