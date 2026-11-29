import 'package:crasy/features/challenges/domain/entities/challenge.dart';
import 'package:crasy/features/challenges/domain/entities/challenge_scope.dart';
import 'package:crasy/features/challenges/domain/entities/challenge_sort.dart';
import 'package:crasy/features/classifiche/domain/classifiche.dart';
import 'package:flutter_test/flutter_test.dart';

/// **In che ordine si guardano le missioni.**
///
/// Un ordinamento sbagliato non si schianta e non scrive niente da nessuna
/// parte: mostra una lista plausibile con dentro l'ordine sbagliato, e chi
/// guarda pensa che quelle siano tutte le missioni che ci sono. E' il motivo
/// per cui sta in una funzione sua, provata qui, invece che dentro la
/// schermata.
void main() {
  final ora = DateTime(2026, 10, 1, 12);

  Challenge gara({
    required String id,
    int premio = 0,
    int finisceFra = 1,
    int natoGiorniFa = 0,
    int partecipanti = 0,
    int posti = 0,
    String creatore = '',
  }) {
    return Challenge(
      id: id,
      title: id,
      brief: 'x',
      prizeCents: premio,
      scope: ChallengeScope.global,
      startsAt: ora.subtract(Duration(days: natoGiorniFa)),
      endsAt: ora.add(Duration(hours: finisceFra)),
      participantsCount: partecipanti,
      maxParticipants: posti,
      createdByUserId: creatore,
    );
  }

  final tutte = [
    gara(id: 'media', premio: 500, finisceFra: 5, natoGiorniFa: 1),
    gara(id: 'ricca', premio: 2000, finisceFra: 9, natoGiorniFa: 3),
    gara(id: 'gratis', premio: 0, finisceFra: 2, natoGiorniFa: 0),
  ];

  List<String> nomi(ChallengeSort come) => [
    for (final g in ordina(tutte, come)) g.id,
  ];

  test('in scadenza: prima quella che chiude fra poco', () {
    expect(nomi(ChallengeSort.inScadenza), ['gratis', 'media', 'ricca']);
  });

  test('nuove: l\'ultima arrivata in cima', () {
    expect(nomi(ChallengeSort.recenti), ['gratis', 'media', 'ricca']);
  });

  test('sono quattro, nell\'ordine del menu', () {
    expect(
      [for (final c in ChallengeSort.values) c.label],
      ['NUOVE', 'PIÙ POPOLARI', 'CONSIGLIATE', 'IN SCADENZA'],
    );
  });

  test('la lista di partenza non si tocca', () {
    // Ordinare sul posto quella che arriva dal provider vorrebbe dire cambiare
    // una cosa che non e' nostra: altre schermate la stanno guardando, e si
    // ritroverebbero l'ordine cambiato sotto gli occhi senza motivo.
    final prima = [for (final g in tutte) g.id];

    ordina(tutte, ChallengeSort.recenti);

    expect([for (final g in tutte) g.id], prima);
  });

  test('una lista vuota resta vuota, senza lamentarsi', () {
    expect(ordina(const [], ChallengeSort.popolari), isEmpty);
  });

  group('le scelte che chiedono al server', () {
    const tendenza = Tendenza(
      punteggi: {
        'media': PunteggioDiTendenza(punteggio: 9, fiamme: 2, persone: 4),
        'ricca': PunteggioDiTendenza(punteggio: 1, fiamme: 30, persone: 9),
      },
    );

    List<String> con(ChallengeSort come, {Tendenza t = tendenza}) => [
      for (final g in ordina(tutte, come, tendenza: t, adesso: ora)) g.id,
    ];

    test("le piu' popolari vanno per fiamme", () {
      expect(con(ChallengeSort.popolari), ['ricca', 'media', 'gratis']);
    });

    test('senza numeri dal server ripiegano sulla scadenza', () {
      expect(con(ChallengeSort.popolari, t: Tendenza.vuota), [
        'gratis',
        'media',
        'ricca',
      ]);
    });
  });

  test("senza fiamme, le piu' popolari vanno per partecipanti", () {
    final gare = [
      gara(id: 'poche', partecipanti: 2),
      gara(id: 'tante', partecipanti: 12),
      gara(id: 'medie', partecipanti: 5),
    ];

    expect(
      [for (final g in ordina(gare, ChallengeSort.popolari)) g.id],
      ['tante', 'medie', 'poche'],
    );
  });

  test(
    'le consigliate: chi segui prima, in fondo le piene e quelle in cui sei',
    () {
      final gare = [
        gara(id: 'qualunque', premio: 500, finisceFra: 5),
        gara(id: 'di-un-amico', finisceFra: 5, creatore: 'amico'),
        gara(id: 'piena', premio: 5000, partecipanti: 10, posti: 10),
        gara(id: 'ci-sono', premio: 5000, finisceFra: 5),
      ];

      expect(
        [
          for (final g in ordina(
            gare,
            ChallengeSort.consigliate,
            seguiti: {'amico'},
            giaInGara: {'ci-sono'},
            adesso: ora,
          ))
            g.id,
        ],
        ['di-un-amico', 'qualunque', 'piena', 'ci-sono'],
      );
    },
  );
}
