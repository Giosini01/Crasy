import 'package:crasy/features/payments/domain/entities/conto_bancario.dart';
import 'package:crasy/features/payments/domain/entities/wallet.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('sotto il minimo non si preleva', () {
    expect(const Wallet(balanceCents: 999).canWithdraw, isFalse);
    expect(const Wallet(balanceCents: 1000).canWithdraw, isTrue);
    expect(const Wallet().canWithdraw, isFalse);
  });

  test('il saldo e\' uno solo, ovunque stiano i soldi', () {
    // I premi sul conto Stripe e quelli ancora su CRASY sono gli stessi soldi
    // per chi li guarda: il prelievo si apre sul totale.
    const wallet = Wallet(balanceCents: 1200, suStripeCents: 900);

    expect(wallet.canWithdraw, isTrue);
    expect(wallet.inCustodiaCents, 300);
    expect(const Wallet(balanceCents: 500).inCustodiaCents, 500);
  });

  test('un premio si legge in entrata, un prelievo in uscita', () {
    const prize = WalletMovement(
      id: 'a',
      amountCents: 45000,
      challengeTitle: 'Do something crazy',
    );
    const withdrawal = WalletMovement(id: 'b', amountCents: -45000);

    expect(prize.isPrize, isTrue);
    expect(prize.label, 'DO SOMETHING CRAZY');
    expect(withdrawal.isPrize, isFalse);
    expect(withdrawal.label, 'Prelievo');
  });

  test('un premio senza titolo si chiama comunque in qualche modo', () {
    const movement = WalletMovement(id: 'c', amountCents: 100);

    expect(movement.label, 'Premio vinto');
  });

  group('il prelievo in viaggio', () {
    // Domenica sera: arriva entro mercoledi' 2 dicembre.
    final ieri = WalletMovement(
      id: 'p',
      amountCents: -1200,
      kind: 'withdrawal',
      createdAt: DateTime(2026, 11, 29, 18),
      conto: const ContoBancario(banca: 'INTESA SANPAOLO', ultime4: '4821'),
    );

    test('e\' in viaggio fino al terzo giorno lavorativo compreso', () {
      final wallet = Wallet(movements: [ieri]);
      final inViaggio = wallet.prelievoInViaggio(DateTime(2026, 11, 30, 10));

      expect(inViaggio?.id, 'p');
      expect(inViaggio?.arrivaEntro, DateTime(2026, 12, 2));
      expect(
        wallet.prelievoInViaggio(DateTime(2026, 12, 2, 23, 59))?.id,
        'p',
      );
      expect(wallet.prelievoInViaggio(DateTime(2026, 12, 3, 0, 1)), isNull);
    });

    test('una missione pagata col portafoglio non e\' un prelievo', () {
      final pagata = WalletMovement(
        id: 'm',
        amountCents: -500,
        kind: 'challengePayment',
        createdAt: DateTime(2026, 11, 30, 9),
      );

      expect(pagata.isWithdrawal, isFalse);
      expect(
        Wallet(movements: [pagata]).prelievoInViaggio(DateTime(2026, 11, 30)),
        isNull,
      );
    });

    test('fra due prelievi conta il piu\' recente', () {
      final oggi = WalletMovement(
        id: 'q',
        amountCents: -1500,
        kind: 'withdrawal',
        createdAt: DateTime(2026, 11, 30, 9),
      );

      expect(
        Wallet(
          movements: [ieri, oggi],
        ).prelievoInViaggio(DateTime(2026, 11, 30, 10))?.id,
        'q',
      );
    });

    test('in banca arriva il prelievo meno le spese', () {
      const prelievo = WalletMovement(
        id: 's',
        amountCents: -1200,
        kind: 'withdrawal',
        feeCents: 100,
      );

      expect(prelievo.inBancaCents, 1100);
      expect(
        const WalletMovement(id: 'premio', amountCents: 500).inBancaCents,
        0,
      );
    });

    test('la riga dice su quale conto e\' andato', () {
      expect(ieri.note, 'Verso INTESA SANPAOLO ···· 4821');
      expect(
        const WalletMovement(id: 'v', amountCents: -1000).note,
        isEmpty,
      );
    });
  });

  group('disponibili e in arrivo', () {
    test('le due righe sommano sempre al totale', () {
      final riparto = RipartoDelSaldo.di(totaleCents: 2340, inArrivoCents: 540);

      expect(riparto.disponibiliCents, 1800);
      expect(riparto.inArrivoCents, 540);
    });

    test('in arrivo non supera mai il totale', () {
      final riparto = RipartoDelSaldo.di(totaleCents: 300, inArrivoCents: 900);

      expect(riparto.disponibiliCents, 0);
      expect(riparto.inArrivoCents, 300);
    });

    test('senza niente in arrivo e\' tutto disponibile', () {
      final riparto = RipartoDelSaldo.di(totaleCents: 1200, inArrivoCents: 0);

      expect(riparto.disponibiliCents, 1200);
      expect(riparto.inArrivoCents, 0);
    });
  });

  group('il conto in banca', () {
    test('si riconosce dalla banca e dalle ultime quattro cifre', () {
      expect(
        const ContoBancario(banca: 'INTESA SANPAOLO', ultime4: '4821')
            .descrizione,
        'INTESA SANPAOLO ···· 4821',
      );
      expect(const ContoBancario(ultime4: '4821').descrizione, '···· 4821');
    });

    test('si legge dalla risposta del server, e senza cifre non c\'e\'', () {
      expect(
        ContoBancario.daMappa({
          'banca': 'INTESA SANPAOLO',
          'ultime4': '4821',
          'intestatario': 'Mario Rossi',
        })?.intestatario,
        'Mario Rossi',
      );
      expect(ContoBancario.daMappa({'banca': 'INTESA'}), isNull);
      expect(ContoBancario.daMappa(null), isNull);
      expect(ContoBancario.daMappa('rotto'), isNull);
    });
  });
}
