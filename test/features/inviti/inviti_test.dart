import 'package:crasy/features/inviti/domain/inviti.dart';
import 'package:crasy/features/inviti/presentation/pages/invita_amici_page.dart';
import 'package:flutter_test/flutter_test.dart';

/// **Il programma inviti visto dall'app**: cosa si legge dal server, e a che
/// punto e' la promozione.
void main() {
  const accesa = Promozione(attiva: true);

  StatoInviti stato({int validi = 0, int? premioMissione, bool bonus = false}) {
    return StatoInviti.fromMap({
      'codice': 'AB3K9X',
      'invitati': validi + 1,
      'validi': validi,
      if (premioMissione != null)
        'missione': {
          'challengeId': 'g1',
          'titolo': 'Il cartello',
          'premio': premioMissione,
        },
      if (bonus)
        'bonus': {
          'stato': 'accreditato',
          'cents': 500,
          'transazione': 'bonus_invito_x',
        },
    });
  }

  test('la promozione senza documento e\' spenta, e i valori assurdi no', () {
    expect(Promozione.fromMap(null).attiva, isFalse);

    final strana = Promozione.fromMap({
      'attiva': true,
      'bonusCents': 999999,
      'invitiRichiesti': 0,
    });

    expect(strana.attiva, isTrue);
    expect(strana.bonusCents, 500);
    expect(strana.invitiRichiesti, 5);
  });

  test('le fasi, una per una', () {
    expect(
      avanzamentoDi(stato(), Promozione.spenta).fase,
      FaseDellaPromozione.spenta,
    );
    expect(avanzamentoDi(stato(), accesa).fase, FaseDellaPromozione.daFare);
    expect(
      avanzamentoDi(stato(validi: 5), accesa).fase,
      FaseDellaPromozione.mancaLaMissione,
    );
    expect(
      avanzamentoDi(stato(validi: 2, premioMissione: 100), accesa).fase,
      FaseDellaPromozione.mancanoGliInviti,
    );
    expect(
      avanzamentoDi(stato(validi: 5, premioMissione: 100), accesa).fase,
      FaseDellaPromozione.sbloccato,
    );
  });

  test(
    'gli inviti non vanno oltre il traguardo, e la barra si ferma a uno',
    () {
      final avanti = avanzamentoDi(stato(validi: 8), accesa);

      expect(avanti.inviti, 5);
      expect(avanti.frazione, 1);
      expect(avanzamentoDi(stato(validi: 2), accesa).frazione, 0.4);
    },
  );

  test('una missione sotto il minimo di adesso non vale', () {
    const piuCara = Promozione(attiva: true, premioMinimoCents: 500);

    expect(
      avanzamentoDi(stato(validi: 5, premioMissione: 100), piuCara).fase,
      FaseDellaPromozione.mancaLaMissione,
    );
  });

  test('un bonus arrivato resta sbloccato anche a promozione spenta', () {
    final dopo = avanzamentoDi(stato(bonus: true), Promozione.spenta);

    expect(dopo.fase, FaseDellaPromozione.sbloccato);
    expect(dopo.bonusArrivato, isTrue);
    expect(stato(bonus: true).bonus!.prelevabile, isFalse);
  });

  test('lo stato della promozione: attiva, non attiva, posti esauriti', () {
    expect(statoDellaPromozione(accesa, 0), StatoDellaPromozione.attiva);
    expect(statoDellaPromozione(accesa, 49), StatoDellaPromozione.attiva);
    expect(statoDellaPromozione(accesa, 50), StatoDellaPromozione.esaurita);
    expect(
      statoDellaPromozione(Promozione.spenta, 0),
      StatoDellaPromozione.nonAttiva,
    );
    expect(accesa.posti, 50);
    expect(accesa.rimasti(12), 38);
    expect(accesa.rimasti(80), 0);
  });

  test('il codice si normalizza come sul server', () {
    expect(normalizzaCodice(' ab3-k9x '), 'AB3K9X');
    expect(normalizzaCodice('AB3K9O'), isNull);
    expect(normalizzaCodice(null), isNull);
  });

  test('il codice arrivato con un link si annota solo se e\' un codice', () {
    CodiceInvitoInArrivo.dimentica();
    CodiceInvitoInArrivo.annota('roba');
    expect(CodiceInvitoInArrivo.codice, isNull);

    CodiceInvitoInArrivo.annota('ab3k9x');
    expect(CodiceInvitoInArrivo.codice, 'AB3K9X');

    CodiceInvitoInArrivo.dimentica();
    expect(CodiceInvitoInArrivo.codice, isNull);
  });

  test('il messaggio porta il codice e il link', () {
    final messaggio = messaggioDiInvito('AB3K9X');

    expect(messaggio, contains('AB3K9X'));
    expect(messaggio, contains('https://crasyapp.com/invito/?c=AB3K9X'));
  });

  test('le condizioni dicono i numeri della promozione di adesso', () {
    final testo = condizioniDellaPromozione(
      const Promozione(attiva: true, bonusCents: 700, invitiRichiesti: 3),
    );

    expect(testo, contains('3 amici'));
    expect(testo, contains('€7'));
    expect(testo, contains('non è prelevabile'));
    expect(testo, contains('primi 50'));
  });
}
