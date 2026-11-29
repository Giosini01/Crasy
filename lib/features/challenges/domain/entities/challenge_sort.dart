import 'package:crasy/features/challenges/domain/entities/challenge.dart';
import 'package:crasy/features/classifiche/domain/classifiche.dart';

/// **In che ordine si guardano le missioni aperte.**
///
/// La lista arriva dal database ordinata per scadenza, ed e' l'ordine giusto
/// per chi apre l'app senza un'idea precisa: davanti c'e' quello che sta per
/// chiudere, cioe' l'unica cosa che smette di essere possibile se non la fai
/// adesso. Chi invece sta cercando i soldi, o le cose appena uscite, con
/// quell'ordine deve scorrere e sperare.
///
/// **Si riordina qui, non nel database.** Le missioni aperte sono poche
/// decine: riordinarle sul telefono costa niente ed e' immediato — il dito
/// tocca e la lista e' gia' cambiata. Chiederlo a Firestore vorrebbe dire un
/// indice nuovo per ogni ordinamento, una richiesta di rete a ogni tocco, e
/// una lista che sfarfalla mentre arriva. Il giorno in cui le missioni aperte
/// saranno migliaia questa scelta andra' rifatta, e si vedra' da qui.
///
/// ## Quattro, e non di piu'
///
/// Per un giorno sono state nove — trend, piu' partecipate, premio alto e basso,
/// meno recenti — ed era un elenco da leggere invece che una scelta da fare.
/// Restano le quattro domande che uno si fa davvero: cosa c'e' di nuovo, cosa
/// piace, cosa fa per me, cosa sta per chiudere.
///
/// Le piu' popolari contano le fiamme che scrive il server in
/// `classifiche/tendenza` (vedi `functions/classifiche.js`); senza quel
/// documento ripiegano sui partecipanti e poi sulla scadenza, invece di
/// mischiare la lista a caso.
enum ChallengeSort {
  /// Le ultime arrivate.
  recenti('NUOVE'),

  /// Quelle con piu' fiamme in tutto, poi quelle con piu' partecipanti.
  popolari('PIÙ POPOLARI'),

  /// **Consigliate per te**: chi segui, cosa sta crescendo, se c'e' posto, se
  /// ci sei gia'. Si calcola sul telefono con quello che l'app ha gia' in
  /// mano; non si raccoglie niente di nuovo su nessuno.
  consigliate('CONSIGLIATE'),

  /// Quella che chiude prima. E' l'ordine con cui la lista nasce, e quello a
  /// cui si torna con "ripristina".
  inScadenza('IN SCADENZA');

  const ChallengeSort(this.label);

  final String label;
}

/// Rimette in fila le missioni secondo [come].
///
/// Restituisce sempre una lista nuova: ordinare sul posto quella che arriva dal
/// provider vorrebbe dire modificare una cosa che non e' nostra, e il difetto
/// che ne nasce — una lista che cambia ordine da sola sotto un'altra schermata
/// — e' di quelli che si inseguono per giorni.
///
/// [tendenza] serve alle piu' popolari e alle consigliate; [seguiti] e
/// [giaInGara] alle consigliate. Tutti facoltativi: senza, quelle voci si
/// comportano come la scadenza a parita' di tutto il resto.
List<Challenge> ordina(
  List<Challenge> missioni,
  ChallengeSort come, {
  Tendenza tendenza = Tendenza.vuota,
  Set<String> seguiti = const {},
  Set<String> giaInGara = const {},
  DateTime? adesso,
}) {
  final fila = [...missioni];
  int perScadenza(Challenge a, Challenge b) => a.endsAt.compareTo(b.endsAt);

  switch (come) {
    case ChallengeSort.inScadenza:
      fila.sort(perScadenza);
    case ChallengeSort.popolari:
      int f(Challenge c) => tendenza.punteggi[c.id]?.fiamme ?? 0;

      fila.sort((a, b) {
        final differenza = f(b).compareTo(f(a));

        if (differenza != 0) {
          return differenza;
        }

        final partecipanti = b.participantsCount.compareTo(a.participantsCount);

        return partecipanti != 0 ? partecipanti : perScadenza(a, b);
      });
    case ChallengeSort.consigliate:
      final ora = adesso ?? DateTime.now();
      final punti = {
        for (final c in fila)
          c.id: punteggioConsigliato(
            c,
            tendenza: tendenza,
            seguiti: seguiti,
            giaInGara: giaInGara,
            adesso: ora,
          ),
      };

      fila.sort((a, b) {
        final differenza = punti[b.id]!.compareTo(punti[a.id]!);

        return differenza != 0 ? differenza : perScadenza(a, b);
      });
    case ChallengeSort.recenti:
      fila.sort((a, b) => b.startsAt.compareTo(a.startsAt));
  }

  return fila;
}

/// **Quanto una gara e' consigliata a chi guarda.** Una somma di poche cose,
/// tutte gia' in mano all'app:
///
/// - **chi l'ha lanciata e' qualcuno che segui** (+3): e' la ragione piu' forte
///   per entrare in una gara;
/// - **sta crescendo** (fino a +2, in proporzione alla piu' calda della lista);
/// - **c'e' qualcosa in palio** (fino a +1,5, dieci euro valgono uno);
/// - **c'e' gia' gente ma non e' piena** (+0,5): una gara vuota non convince,
///   una piena non si puo' giocare;
/// - **il tempo giusto** (+0,5 fra una e ventiquattro ore; -1 sotto la mezz'ora,
///   che non basta a uscire di casa).
///
/// In fondo, sempre: quelle **piene** e quelle a cui **sei gia' dentro** — una
/// gara a cui non si puo' piu' partecipare non e' un consiglio.
double punteggioConsigliato(
  Challenge c, {
  required Tendenza tendenza,
  required Set<String> seguiti,
  required Set<String> giaInGara,
  required DateTime adesso,
}) {
  if (giaInGara.contains(c.id) || c.isFull) {
    return -100;
  }

  var punti = 0.0;

  if (c.createdByUserId.isNotEmpty && seguiti.contains(c.createdByUserId)) {
    punti += 3;
  }

  final massimo = tendenza.punteggi.values.fold<double>(
    0,
    (m, p) => p.punteggio > m ? p.punteggio : m,
  );
  final mio = tendenza.punteggi[c.id]?.punteggio ?? 0;

  if (massimo > 0) {
    punti += 2 * (mio / massimo);
  }

  punti += (c.prizeCents / 1000).clamp(0, 1.5);

  if (c.participantsCount > 0) {
    punti += 0.5;
  }

  final resta = c.endsAt.difference(adesso);

  if (resta < const Duration(minutes: 30)) {
    punti -= 1;
  } else if (resta <= const Duration(hours: 24) &&
      resta >= const Duration(hours: 1)) {
    punti += 0.5;
  }

  return punti;
}
