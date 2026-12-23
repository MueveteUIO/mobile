/// Transport modes present in Quito's network (`mode` field in the dataset).
enum TransitMode {
  /// Metro de Quito.
  metro('metro', 'Metro'),

  /// Trolebús (Metrobus-Q).
  trolebus('trolebus', 'Trolebús'),

  /// Ecovía (Metrobus-Q).
  ecovia('ecovia', 'Ecovía'),

  /// Other BRT corridors (Corredor Sur Oriental/Occidental, Central Norte).
  corredor('corredor', 'Corredor'),

  /// Regular urban bus.
  busUrbano('bus_urbano', 'Bus urbano'),

  /// Feeder bus to a BRT terminal.
  alimentador('alimentador', 'Alimentador'),

  /// Inter-parish bus to the valleys.
  interparroquial('interparroquial', 'Interparroquial'),

  /// Any unknown value found in the dataset.
  other('other', 'Otro');

  const TransitMode(this.key, this.label);

  /// Value used in JSON.
  final String key;

  /// Spanish display label.
  final String label;

  /// Where no GPS reaches: every station of the Metro is under the ground.
  bool get underground => this == metro;

  /// Parses a JSON value; unknown values map to [TransitMode.other].
  static TransitMode fromJson(Object? value) {
    final s = value?.toString().trim().toLowerCase().replaceAll('-', '_');
    for (final m in values) {
      if (m.key == s || m.name.toLowerCase() == s) return m;
    }
    return switch (s) {
      'trole' || 'trolebús' => TransitMode.trolebus,
      'ecovía' => TransitMode.ecovia,
      'bus' || 'urbano' => TransitMode.busUrbano,
      _ => TransitMode.other,
    };
  }

  /// Whether this mode runs on segregated lanes / rails (BRT or metro).
  bool get isRapid =>
      this == metro || this == trolebus || this == ecovia || this == corredor;
}
