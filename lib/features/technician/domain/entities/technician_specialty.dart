import '../../../incidents/domain/entities/incident.dart';

/// Especialidades del técnico. Son las mismas que los tipos de incidencia
/// (HU-3.2: "la especialidad del técnico (ej. Luz, Agua, Estructura)"), así
/// que no hay variantes como "Plomero" o "Plomería" y se puede recomendar
/// al técnico de cada incidencia (HU-4.9).
///
/// Un técnico puede tener varias. En el campo `especialidad` de `usuarios`
/// se guardan sus nombres separados por comas, por ejemplo "Agua, Luz".
enum TechnicianSpecialty {
  electricity('Luz', IncidentType.electricity),
  water('Agua', IncidentType.water),
  structure('Estructura', IncidentType.structure),
  other('Otros', IncidentType.other);

  const TechnicianSpecialty(this.label, this.incidentType);

  /// Texto que se muestra y se guarda.
  final String label;

  /// Tipo de incidencia que atiende.
  final IncidentType incidentType;

  /// Palabras con las que se reconoce cada especialidad, sin acentos ni
  /// mayúsculas. Sirven para leer las que se capturaron como texto libre
  /// antes del catálogo, por ejemplo "Plomero" o "electricidad".
  static const _keywords = {
    electricity: ['luz', 'electric', 'electri'],
    water: ['agua', 'plom', 'fontan', 'hidraul', 'tuber'],
    structure: ['estructur', 'albanil', 'construc', 'obra'],
    other: ['otro', 'general', 'mantenim'],
  };

  /// Especialidades guardadas en [text], sin repetir y en el orden del
  /// catálogo. Lo que no se reconoce se ignora.
  static List<TechnicianSpecialty> parse(String? text) {
    final normalized = _normalize(text ?? '');
    if (normalized.isEmpty) return const [];
    final words = normalized.split(RegExp(r'[^a-z]+'));
    return [
      for (final specialty in values)
        if (words.any(
          (word) =>
              word.isNotEmpty &&
              _keywords[specialty]!.any((key) => word.startsWith(key)),
        ))
          specialty,
    ];
  }

  /// Texto para guardar o mostrar, por ejemplo "Luz, Agua". Vacío si no
  /// hay ninguna.
  static String format(Iterable<TechnicianSpecialty> specialties) {
    final selected = specialties.toSet();
    return [
      for (final specialty in values)
        if (selected.contains(specialty)) specialty.label,
    ].join(', ');
  }

  /// Texto para mostrar la especialidad guardada en [text]: los nombres del
  /// catálogo si se reconoce, o el texto tal cual si es uno anterior que no
  /// se reconoce. `null` si no hay especialidad.
  static String? display(String? text) {
    final specialties = parse(text);
    if (specialties.isNotEmpty) return format(specialties);
    final raw = text?.trim() ?? '';
    return raw.isEmpty ? null : raw;
  }

  /// `true` si alguna de las especialidades guardadas en [text] atiende
  /// incidencias del tipo [type].
  static bool covers(String? text, IncidentType type) =>
      parse(text).any((specialty) => specialty.incidentType == type);

  static String _normalize(String text) {
    const accents = {
      'á': 'a',
      'é': 'e',
      'í': 'i',
      'ó': 'o',
      'ú': 'u',
      'ü': 'u',
      'ñ': 'n',
    };
    final lower = text.toLowerCase().trim();
    return lower.split('').map((c) => accents[c] ?? c).join();
  }
}
