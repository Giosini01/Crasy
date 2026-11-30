/// **Il conto in banca su cui arrivano i soldi di un prelievo.**
///
/// Si legge da Stripe, non dall'IBAN scritto nell'app: quello viene copiato su
/// Stripe una volta sola, quando il conto nasce, e chi poi cambia banca lo fa
/// dalla pagina di Stripe. Vedi `functions/banca.js`.
///
/// Delle cifre se ne vedono quattro: su una schermata che qualcuno puo'
/// guardare da sopra la spalla, un IBAN intero e' piu' di quanto serva per
/// riconoscere il proprio conto.
class ContoBancario {
  const ContoBancario({required this.ultime4, this.banca, this.intestatario});

  /// Come la scrive Stripe, spesso in maiuscolo: `INTESA SANPAOLO`.
  final String? banca;

  final String ultime4;
  final String? intestatario;

  /// `INTESA SANPAOLO ···· 4821`, o solo le cifre se la banca non si sa.
  String get descrizione {
    final nome = banca?.trim() ?? '';

    return nome.isEmpty ? '···· $ultime4' : '$nome ···· $ultime4';
  }

  /// Dalla risposta del server. **Senza le cifre non c'e' un conto**: una
  /// banca senza numero non dice a nessuno dove sono andati i suoi soldi.
  static ContoBancario? daMappa(Object? dati) {
    if (dati is! Map) {
      return null;
    }

    final ultime4 = dati['ultime4'];

    if (ultime4 is! String || ultime4.isEmpty) {
      return null;
    }

    String? testo(String campo) {
      final valore = dati[campo];

      return valore is String && valore.trim().isNotEmpty ? valore : null;
    }

    return ContoBancario(
      ultime4: ultime4,
      banca: testo('banca'),
      intestatario: testo('intestatario'),
    );
  }
}
