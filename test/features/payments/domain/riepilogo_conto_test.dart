import 'package:crasy/features/payments/domain/entities/riepilogo_conto.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('da una risposta sola: saldo, arrivi e banca', () {
    final riepilogo = RiepilogoConto.daRisposta({
      'pronto': true,
      'spendibileCents': 1800,
      'inArrivoCents': 540,
      'inArrivoEntro': DateTime(2026, 12, 3).millisecondsSinceEpoch,
      'banca': {
        'banca': 'INTESA SANPAOLO',
        'ultime4': '4821',
        'intestatario': 'Mario Rossi',
      },
    });

    expect(riepilogo.saldo?.spendibileCents, 1800);
    expect(riepilogo.saldo?.inArrivoCents, 540);
    expect(riepilogo.saldo?.inArrivoEntro, DateTime(2026, 12, 3));
    expect(riepilogo.banca?.descrizione, 'INTESA SANPAOLO ···· 4821');
  });

  test('un conto non ancora pronto ha la banca e non il saldo', () {
    final riepilogo = RiepilogoConto.daRisposta({
      'pronto': false,
      'banca': {'ultime4': '4821'},
    });

    expect(riepilogo.saldo, isNull);
    expect(riepilogo.banca?.ultime4, '4821');
  });

  test('senza conto collegato non c\'e\' niente da dire', () {
    final riepilogo = RiepilogoConto.daRisposta({'collegato': false});

    expect(riepilogo.saldo, isNull);
    expect(riepilogo.banca, isNull);
  });
}
