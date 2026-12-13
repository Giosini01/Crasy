/// **Le tariffe di un prelievo: i costi di Stripe, pagati da chi preleva.**
///
/// Dal 13 dicembre 2026 chi preleva paga tutto quello che Stripe chiede per il
/// suo bonifico, cosi' CRASY non ci rimette mai:
///
/// - una quota **al primo prelievo del mese** (il conto attivo di Stripe), che
///   gli altri prelievi dello stesso mese non pagano;
/// - a ogni prelievo, una piccola quota fissa e una percentuale.
///
/// Le cifre le manda il server insieme al saldo (`functions/tariffe.js`): qui c'e'
/// solo il ripiego per quando non risponde, uguale a quello del server.
class TariffePrelievo {
  const TariffePrelievo({
    required this.contoAttivoCents,
    required this.bonificoCents,
    required this.bonificoPerDiecimila,
  });

  /// Le stesse di `functions/tariffe.js`, per quando il server non le dice.
  static const predefinite = TariffePrelievo(
    contoAttivoCents: 300,
    bonificoCents: 10,
    bonificoPerDiecimila: 25,
  );

  final int contoAttivoCents;
  final int bonificoCents;
  final int bonificoPerDiecimila;

  /// `0,25%`, scritto come si legge.
  String get percentuale {
    final valore = bonificoPerDiecimila / 100;
    final testo = valore == valore.roundToDouble()
        ? valore.toStringAsFixed(0)
        : valore.toString();

    return '${testo.replaceAll('.', ',')}%';
  }

  /// Le spese di un prelievo di [importoCents]: la stessa formula del server.
  int spese(int importoCents, {required bool primoDelMese}) {
    final importo = importoCents < 0 ? 0 : importoCents;

    return (primoDelMese ? contoAttivoCents : 0) +
        bonificoCents +
        (importo * bonificoPerDiecimila / 10000).ceil();
  }

  static TariffePrelievo daMappa(Object? dati) {
    if (dati is! Map) {
      return predefinite;
    }

    int cifra(String campo, int ripiego) =>
        (dati[campo] as num?)?.toInt() ?? ripiego;

    return TariffePrelievo(
      contoAttivoCents: cifra('contoAttivoCents', predefinite.contoAttivoCents),
      bonificoCents: cifra('bonificoCents', predefinite.bonificoCents),
      bonificoPerDiecimila: cifra(
        'bonificoPerDiecimila',
        predefinite.bonificoPerDiecimila,
      ),
    );
  }
}

/// **Quanto costerebbe prelevare adesso**, detto dal server prima di confermare.
class AnteprimaPrelievo {
  const AnteprimaPrelievo({
    required this.disponibileCents,
    required this.speseCents,
    required this.primoDelMese,
    required this.minimoCents,
  });

  /// Quanto partirebbe dal conto Stripe.
  final int disponibileCents;

  /// Quanto si trattiene: i costi di Stripe di questo prelievo.
  final int speseCents;

  /// Se e' il primo prelievo del mese, quello che paga anche il conto attivo.
  final bool primoDelMese;

  final int minimoCents;

  /// Quanto arriva in banca.
  int get arrivaCents {
    final netto = disponibileCents - speseCents;

    return netto < 0 ? 0 : netto;
  }

  static AnteprimaPrelievo? daMappa(Object? dati) {
    if (dati is! Map) {
      return null;
    }

    final disponibile = dati['disponibileCents'];
    final spese = dati['speseCents'];

    if (disponibile is! num || spese is! num) {
      return null;
    }

    return AnteprimaPrelievo(
      disponibileCents: disponibile.toInt(),
      speseCents: spese.toInt(),
      primoDelMese: dati['primoDelMese'] == true,
      minimoCents: (dati['minimoCents'] as num?)?.toInt() ?? 1000,
    );
  }
}
