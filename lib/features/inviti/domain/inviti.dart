/// **Il programma inviti, visto dall'app.**
///
/// Tutto quello che conta lo decide e lo scrive il server (`functions/inviti.js`):
/// il codice, quanti inviti valgono, la missione, il bonus. L'app legge
/// `inviti/{uid}` e `config/referral`, e mostra a che punto si e'. Non c'e' un
/// solo numero qui dentro che un telefono possa cambiare.
library;

import 'package:cloud_firestore/cloud_firestore.dart' show Timestamp;

/// La promozione: accesa o spenta, quanto vale, cosa chiede. La scrive il
/// pannello in `config/referral`; senza documento e' spenta.
class Promozione {
  const Promozione({
    this.attiva = false,
    this.bonusCents = 500,
    this.invitiRichiesti = 5,
    this.premioMinimoCents = 100,
    this.posti = 50,
  });

  factory Promozione.fromMap(Map<String, dynamic>? dati) {
    int intero(Object? valore, int minimo, int massimo, int ripiego) {
      final numero = valore is num ? valore.toInt() : null;

      return numero != null && numero >= minimo && numero <= massimo
          ? numero
          : ripiego;
    }

    return Promozione(
      attiva: dati?['attiva'] == true,
      bonusCents: intero(dati?['bonusCents'], 100, 5000, 500),
      invitiRichiesti: intero(dati?['invitiRichiesti'], 1, 50, 5),
      premioMinimoCents: intero(dati?['premioMinimoCents'], 100, 10000, 100),
      posti: intero(dati?['posti'], 1, 100000, 50),
    );
  }

  final bool attiva;
  final int bonusCents;
  final int invitiRichiesti;
  final int premioMinimoCents;

  /// **Quanti bonus in tutto**: vanno ai primi che completano le condizioni.
  final int posti;

  /// Quanti posti restano, dati [assegnati] bonus. Mai sotto zero.
  int rimasti(int assegnati) => (posti - assegnati).clamp(0, posti);

  static const spenta = Promozione();
}

/// La missione che vale per la promozione.
class MissioneDellaPromozione {
  const MissioneDellaPromozione({
    required this.challengeId,
    required this.titolo,
    required this.premioCents,
  });

  final String challengeId;
  final String titolo;
  final int premioCents;
}

/// Il bonus, quando c'e'.
class BonusInviti {
  const BonusInviti({
    required this.cents,
    required this.transazione,
    this.il,
    this.prelevabile = false,
  });

  final int cents;
  final String transazione;
  final DateTime? il;

  /// Falso finche' non sono chiariti fisco, Stripe e regole della promozione:
  /// e' un credito registrato, non un saldo.
  final bool prelevabile;
}

/// Il documento `inviti/{uid}`.
class StatoInviti {
  const StatoInviti({
    this.codice = '',
    this.invitati = 0,
    this.validi = 0,
    this.invitatoDa = '',
    this.missione,
    this.bonus,
  });

  factory StatoInviti.fromMap(Map<String, dynamic>? dati) {
    final missione = dati?['missione'];
    final bonus = dati?['bonus'];

    return StatoInviti(
      codice: dati?['codice'] as String? ?? '',
      invitati: (dati?['invitati'] as num?)?.toInt() ?? 0,
      validi: (dati?['validi'] as num?)?.toInt() ?? 0,
      invitatoDa: dati?['invitatoDa'] as String? ?? '',
      missione: missione is Map && missione['challengeId'] is String
          ? MissioneDellaPromozione(
              challengeId: missione['challengeId'] as String,
              titolo: missione['titolo'] as String? ?? '',
              premioCents: (missione['premio'] as num?)?.toInt() ?? 0,
            )
          : null,
      bonus: bonus is Map && bonus['stato'] == 'accreditato'
          ? BonusInviti(
              cents: (bonus['cents'] as num?)?.toInt() ?? 0,
              transazione: bonus['transazione'] as String? ?? '',
              il: bonus['il'] is Timestamp
                  ? (bonus['il'] as Timestamp).toDate()
                  : null,
              prelevabile: bonus['prelevabile'] == true,
            )
          : null,
    );
  }

  /// Il codice personale. Vuoto finche' il server non l'ha creato.
  final String codice;

  /// Quanti si sono iscritti con il codice.
  final int invitati;

  /// Quanti di loro hanno confermato email e telefono e finito l'iscrizione.
  final int validi;

  /// Chi ha invitato **questa** persona, se qualcuno.
  final String invitatoDa;

  final MissioneDellaPromozione? missione;
  final BonusInviti? bonus;

  static const vuoto = StatoInviti();
}

/// **Lo stato della promozione, detto in una parola**: e' quello che si legge
/// nella pastiglia in cima al riquadro.
enum StatoDellaPromozione {
  /// Accesa, e ci sono ancora posti.
  attiva('ATTIVA'),

  /// Spenta dal pannello.
  nonAttiva('NON ATTIVA'),

  /// Accesa, ma i posti sono finiti.
  esaurita('POSTI ESAURITI');

  const StatoDellaPromozione(this.label);

  final String label;
}

StatoDellaPromozione statoDellaPromozione(Promozione p, int assegnati) =>
    !p.attiva
    ? StatoDellaPromozione.nonAttiva
    : p.rimasti(assegnati) <= 0
    ? StatoDellaPromozione.esaurita
    : StatoDellaPromozione.attiva;

/// A che punto e' la promozione per chi guarda.
enum FaseDellaPromozione {
  /// Non c'e' nessuna promozione accesa.
  spenta,

  /// Mancano gli inviti e la missione.
  daFare,

  /// Gli inviti ci sono: manca la missione.
  mancaLaMissione,

  /// La missione c'e': mancano inviti.
  mancanoGliInviti,

  /// Fatto tutto: il bonus e' arrivato, o sta per arrivare.
  sbloccato,
}

class Avanzamento {
  const Avanzamento({
    required this.fase,
    required this.inviti,
    required this.richiesti,
    required this.missioneFatta,
    required this.bonusArrivato,
  });

  final FaseDellaPromozione fase;

  /// Gli inviti validi, mai oltre quelli richiesti: "7/5" non dice niente di
  /// piu' di "5/5", e sembra un errore.
  final int inviti;
  final int richiesti;
  final bool missioneFatta;
  final bool bonusArrivato;

  bool get invitiFatti => inviti >= richiesti;

  double get frazione => richiesti <= 0 ? 1 : (inviti / richiesti).clamp(0, 1);
}

/// **A che punto e' la promozione**, dalle due cose che la decidono.
///
/// Una missione con il premio sotto il minimo di adesso non vale: il minimo si
/// puo' alzare dal pannello, e chi l'ha fatta prima lo vede scritto.
Avanzamento avanzamentoDi(StatoInviti stato, Promozione promozione) {
  final richiesti = promozione.invitiRichiesti;
  final inviti = stato.validi.clamp(0, richiesti);
  final missione = stato.missione;
  final missioneFatta =
      missione != null && missione.premioCents >= promozione.premioMinimoCents;
  final bonus = stato.bonus != null;

  final fase = bonus
      ? FaseDellaPromozione.sbloccato
      : !promozione.attiva
      ? FaseDellaPromozione.spenta
      : inviti >= richiesti && missioneFatta
      ? FaseDellaPromozione.sbloccato
      : inviti >= richiesti
      ? FaseDellaPromozione.mancaLaMissione
      : missioneFatta
      ? FaseDellaPromozione.mancanoGliInviti
      : FaseDellaPromozione.daFare;

  return Avanzamento(
    fase: fase,
    inviti: inviti,
    richiesti: richiesti,
    missioneFatta: missioneFatta,
    bonusArrivato: bonus,
  );
}

/// L'indirizzo che si manda: apre CRASY se c'e', altrimenti la pagina che
/// porta agli store con il codice in bella vista.
String linkDiInvito(String codice) => 'https://crasyapp.com/invito/?c=$codice';

/// Il messaggio pronto da mandare.
String messaggioDiInvito(String codice) =>
    'Su CRASY si fanno cose folli per vincere premi veri. Entra con il mio '
    'codice $codice: ${linkDiInvito(codice)}';

/// **Un codice scritto da una persona, riportato alla sua forma.** Le stesse
/// regole del server (`normalizzaCodice` in `functions/inviti_regole.js`): sei
/// lettere fra quelle che non si confondono, maiuscole, senza spazi.
String? normalizzaCodice(String? testo) {
  const alfabeto = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
  final pulito = (testo ?? '').toUpperCase().replaceAll(RegExp(r'[\s-]'), '');

  if (pulito.length != 6 ||
      pulito.split('').any((lettera) => !alfabeto.contains(lettera))) {
    return null;
  }

  return pulito;
}

/// **Il codice arrivato con un link**, in attesa dell'iscrizione.
///
/// Si annota quando l'app si apre su `crasyapp.com/invito/?c=...` e si consuma
/// nella schermata d'iscrizione, dove compare gia' scritto. Sta in una
/// variabile e non in un provider per la stessa ragione di
/// `_destinationBeforeLogin` nel router: il reindirizzamento di go_router non
/// e' il posto in cui si aggiorna lo stato dell'app.
abstract final class CodiceInvitoInArrivo {
  static String? _codice;

  static void annota(String? testo) {
    final codice = normalizzaCodice(testo);

    if (codice != null) {
      _codice = codice;
    }
  }

  static String? get codice => _codice;

  static void dimentica() => _codice = null;
}

/// Il motivo per cui un codice non e' stato accettato, detto a una persona.
String motivoInParole(String motivo) => switch (motivo) {
  'codice-scritto-male' => 'Un codice ha sei lettere e numeri. Ricontrollalo.',
  'codice-inesistente' => 'Questo codice non esiste. Ricontrollalo.',
  'auto-invito' => 'Non puoi usare il tuo codice.',
  'gia-attribuito' => 'Hai già usato un codice invito.',
  'troppo-tardi' =>
    'Il codice si usa solo mentre ci si iscrive: ormai è tardi.',
  'troppi-oggi' =>
    'Questo codice ha ricevuto troppi inviti oggi. Riprova domani.',
  _ => 'Non siamo riusciti a usare il codice.',
};

/// I motivi per cui ha senso fermare l'iscrizione e far correggere il campo.
/// Gli altri si dicono e si va avanti: l'iscrizione conta piu' dell'invito.
const motiviDaCorreggere = {
  'codice-scritto-male',
  'codice-inesistente',
  'auto-invito',
};
