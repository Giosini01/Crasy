import 'package:crasy/features/payments/domain/entities/riepilogo_conto.dart';
import 'package:crasy/features/payments/domain/entities/spese_prelievo.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'la stessa formula del server: conto attivo al primo prelievo del mese',
    () {
      const t = TariffePrelievo.predefinite;

      expect(t.spese(1000, primoDelMese: true), 313);
      expect(t.spese(1000, primoDelMese: false), 13);
      expect(t.spese(100000, primoDelMese: true), 560);
      expect(t.percentuale, '0,25%');
    },
  );

  test('l\'anteprima dice quanto arriva in banca', () {
    final riepilogo = RiepilogoConto.daRisposta({
      'prelievo': {
        'disponibileCents': 1080,
        'speseCents': 313,
        'primoDelMese': true,
        'minimoCents': 1000,
      },
      'tariffePrelievo': {
        'contoAttivoCents': 300,
        'bonificoCents': 10,
        'bonificoPerDiecimila': 25,
      },
    });

    expect(riepilogo.prelievo?.arrivaCents, 767);
    expect(riepilogo.prelievo?.primoDelMese, isTrue);
    expect(riepilogo.tariffe.contoAttivoCents, 300);
  });

  test(
    'senza le tariffe dal server, quelle di ripiego; senza saldo, niente anteprima',
    () {
      final riepilogo = RiepilogoConto.daRisposta({'collegato': false});

      expect(riepilogo.prelievo, isNull);
      expect(riepilogo.tariffe.contoAttivoCents, 300);
    },
  );
}
