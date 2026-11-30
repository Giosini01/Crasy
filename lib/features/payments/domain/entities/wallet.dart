import 'package:crasy/core/utils/app_date_utils.dart';
import 'package:crasy/features/payments/domain/entities/conto_bancario.dart';

/// Il portafoglio di una persona.
///
/// **I premi vinti stanno su un conto Stripe a nome suo, non su CRASY.** Il
/// conto si collega una volta, prima della prima gara con dei soldi; da li' in
/// poi ogni premio ci va appena la gara si chiude, e si preleva verso la banca
/// da dieci euro in su — o si usa per lanciare una missione.
///
/// Una parte puo' essere ancora su CRASY, in custodia: premi vinti prima di
/// collegare il conto, o in viaggio verso il conto. E' scritto nel portafoglio
/// dove sono, perche' un portafoglio che non dice dove sono i soldi e' la cosa
/// piu' vicina a una truffa che si possa costruire in buona fede.
class Wallet {
  const Wallet({
    this.balanceCents = 0,
    this.suStripeCents = 0,
    this.withdrawingCents = 0,
    this.movements = const [],
  });

  /// Quanto c'e' dentro, in centesimi: tutto, ovunque stia.
  final int balanceCents;

  /// **Di cui sul conto Stripe a nome suo.** Il resto e' ancora su CRASY, in
  /// custodia, e ci passa appena il conto e' collegato. Serve solo a dire dove
  /// sono i soldi: per chi li guarda sono gli stessi.
  final int suStripeCents;

  /// Quanto e' ancora su CRASY.
  int get inCustodiaCents => balanceCents - suStripeCents;

  /// Quanto e' gia' stato chiesto e sta arrivando sul conto.
  ///
  /// **E' uscito dal saldo ma non e' ancora arrivato**, ed e' giusto che si
  /// veda: chi ha chiesto un prelievo e trova il portafoglio a zero, senza una
  /// riga che glielo spieghi, pensa che i suoi soldi siano spariti. E' anche
  /// la riga che impedisce di chiedere due volte gli stessi soldi.
  final int withdrawingCents;

  /// Da dove viene, dal piu' recente.
  final List<WalletMovement> movements;

  /// Sotto i dieci euro non si preleva.
  ///
  /// Non e' un limite messo per trattenere: un conto aperto su Stripe costa
  /// una piccola quota mensile, e prelevare due euro vorrebbe dire aprirlo per
  /// vedersi mangiare il prelievo. Meglio dirlo prima che dopo.
  static const int minimumWithdrawalCents = 1000;

  bool get canWithdraw => balanceCents >= minimumWithdrawalCents;

  bool get isEmpty => balanceCents <= 0 && movements.isEmpty;

  /// **Entro quanti giorni lavorativi arriva un prelievo in banca.** E' la
  /// promessa che si fa a chi preleva: "al massimo", non "di solito".
  static const int giorniPerIlPrelievo = 3;

  /// **L'ultimo prelievo, finche' non e' passato il giorno in cui arriva.**
  ///
  /// Dopo un prelievo il saldo scende e il movimento finisce in mezzo agli
  /// altri: senza questo riquadro, chi ha appena chiesto i suoi soldi vede un
  /// numero piu' basso e nessuna risposta alle due domande che ha in testa —
  /// dove vanno, e quando arrivano.
  WalletMovement? prelievoInViaggio(DateTime ora) {
    WalletMovement? ultimo;

    for (final movimento in movements) {
      final quando = movimento.createdAt;

      if (!movimento.isWithdrawal || quando == null) {
        continue;
      }

      if (ultimo == null || quando.isAfter(ultimo.createdAt!)) {
        ultimo = movimento;
      }
    }

    final entro = ultimo?.arrivaEntro;

    // **Il giorno promesso conta tutto intero**: "entro giovedi'" vale fino a
    // giovedi' sera.
    if (entro == null ||
        !ora.isBefore(DateTime(entro.year, entro.month, entro.day + 1))) {
      return null;
    }

    return ultimo;
  }
}

/// **Il saldo diviso in due: quello che si usa adesso e quello in arrivo.**
///
/// Le due righe sotto il totale devono **sommare al totale**, sempre. Il totale
/// lo scrive il server su Firestore, la parte in arrivo la dice Stripe, e le due
/// fonti possono non coincidere al centesimo per qualche istante: se "in
/// arrivo" superasse il totale, chi guarda leggerebbe due cifre che non
/// tornano, e una cifra che non torna su un portafoglio si legge come un furto.
class RipartoDelSaldo {
  const RipartoDelSaldo._(this.disponibiliCents, this.inArrivoCents);

  factory RipartoDelSaldo.di({
    required int totaleCents,
    required int inArrivoCents,
  }) {
    final totale = totaleCents < 0 ? 0 : totaleCents;
    final inArrivo = inArrivoCents.clamp(0, totale);

    return RipartoDelSaldo._(totale - inArrivo, inArrivo);
  }

  final int disponibiliCents;
  final int inArrivoCents;
}

/// Una riga del portafoglio: un premio entrato o un prelievo uscito.
class WalletMovement {
  const WalletMovement({
    required this.id,
    required this.amountCents,
    this.kind = '',
    this.challengeTitle = '',
    this.createdAt,
    this.conto,
    this.feeCents = 0,
  });

  final String id;

  /// Le spese trattenute su un prelievo: vedi `prendiLeSpese` sul server.
  final int feeCents;

  /// **Quanto arriva davvero in banca** da un prelievo: quello uscito dal
  /// saldo, meno le spese. E' la cifra che uno ritrovera' sull'estratto conto,
  /// ed e' quella da dirgli.
  int get inBancaCents {
    final netto = -amountCents - feeCents;

    return isWithdrawal && netto > 0 ? netto : 0;
  }

  /// **Su quale conto e' partito un prelievo**, scritto sulla riga quando parte.
  /// Nullo per tutto il resto, e per i prelievi di prima che si scrivesse.
  final ContoBancario? conto;

  /// Che movimento e': `prize`, `withdrawal`, `challengePayment`.
  ///
  /// **Serve perche' i negativi non sono piu' una cosa sola.** Finche' l'unico
  /// modo di far scendere il saldo era prelevare, bastava il segno: meno vuol
  /// dire prelievo. Da quando si puo' pagare una missione col portafoglio i
  /// negativi sono due, e il segno non li distingue piu' — ogni missione pagata
  /// compariva nell'elenco come "Prelievo", cioe' come soldi andati sul conto
  /// quando invece erano rimasti qui dentro.
  ///
  /// Vuoto sulle righe scritte prima che questo campo esistesse: li' si torna a
  /// decidere con il segno, che per quelle e' ancora giusto.
  final String kind;

  /// Positivo per i premi, negativo per i prelievi.
  final int amountCents;

  final String challengeTitle;
  final DateTime? createdAt;

  bool get isPrize => amountCents > 0;

  /// Se questa riga e' una missione pagata col portafoglio.
  bool get isChallengePayment => kind == 'challengePayment';

  /// Se e' un premio tornato indietro: gara annullata, o nessun partecipante.
  bool get isRefund => kind == 'refund';

  /// **Se sono soldi partiti verso la banca.** Sulle righe vecchie, senza
  /// `kind`, si decide col segno, come fa [label].
  bool get isWithdrawal =>
      kind == 'withdrawal' || (kind.isEmpty && amountCents < 0);

  /// Entro che giorno arriva in banca, se e' un prelievo: vedi
  /// [Wallet.giorniPerIlPrelievo].
  DateTime? get arrivaEntro {
    final quando = createdAt;

    if (!isWithdrawal || quando == null) {
      return null;
    }

    return AppDateUtils.aggiungiGiorniLavorativi(
      quando,
      Wallet.giorniPerIlPrelievo,
    );
  }

  String get label {
    if (isPrize) {
      // **Un rimborso e' positivo come un premio, ma non e' una vittoria.**
      // Senza questa riga una gara annullata comparirebbe nel portafoglio
      // scritta uguale a una vinta, e la bacheca direbbe una cosa falsa.
      if (isRefund) {
        return challengeTitle.isEmpty
            ? 'Premio restituito'
            : challengeTitle.toUpperCase();
      }

      return challengeTitle.isEmpty
          ? 'Premio vinto'
          : challengeTitle.toUpperCase();
    }

    if (isChallengePayment) {
      // Il titolo della missione, come per i premi: chi guarda il portafoglio
      // cerca **per quale gara** sono usciti quei soldi, non la parola
      // "pagamento". La riga sotto dira' che e' un premio messo in palio.
      return challengeTitle.isEmpty
          ? 'Premio messo in palio'
          : challengeTitle.toUpperCase();
    }

    return 'Prelievo';
  }

  /// La riga piccola sotto il titolo, dove serve a distinguere.
  ///
  /// Sui premi vinti non c'e': il titolo in maiuscolo e il segno piu' dicono
  /// gia' tutto. Su una missione pagata serve, perche' senza si legge come una
  /// gara vinta con l'importo negativo — che non vuol dire niente.
  String get note {
    if (isChallengePayment) {
      return 'Premio messo in palio';
    }

    if (isRefund) {
      return "Rimborso: la gara è stata annullata";
    }

    // **Un prelievo dice dove e' andato.** E' la prima cosa che si chiede chi
    // ritrova la riga una settimana dopo, con l'estratto conto in mano.
    if (isWithdrawal && conto != null) {
      return 'Verso ${conto!.descrizione}';
    }

    return '';
  }
}
