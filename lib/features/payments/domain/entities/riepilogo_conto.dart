import 'package:crasy/features/payments/domain/entities/conto_bancario.dart';
import 'package:crasy/features/payments/domain/entities/saldo_spendibile.dart';
import 'package:crasy/features/payments/domain/entities/spese_prelievo.dart';

/// **Quello che Stripe dice del conto di una persona, in una risposta sola.**
///
/// Quanto si puo' spendere adesso, quanto e' in arrivo e su quale banca vanno
/// i prelievi arrivano tutti da `statoConto`: chiederli separati vorrebbe dire
/// due giri sul server, e due attese, per la stessa schermata.
class RiepilogoConto {
  const RiepilogoConto({
    this.saldo,
    this.banca,
    this.prelievo,
    this.tariffe = TariffePrelievo.predefinite,
  });

  /// Dalla risposta di `statoConto`. Ognuna delle due parti puo' mancare da
  /// sola: un conto non ancora pronto ha una banca e nessun saldo, e uno
  /// Stripe che non risponde sul saldo lascia comunque leggere la banca.
  factory RiepilogoConto.daRisposta(Map<Object?, Object?> dati) {
    final spendibile = dati['spendibileCents'];
    final entro = dati['inArrivoEntro'];

    return RiepilogoConto(
      saldo: spendibile is num
          ? SaldoSpendibile(
              spendibileCents: spendibile.toInt(),
              inArrivoCents: (dati['inArrivoCents'] as num?)?.toInt() ?? 0,
              inArrivoEntro: entro is num
                  ? DateTime.fromMillisecondsSinceEpoch(entro.toInt())
                  : null,
            )
          : null,
      banca: ContoBancario.daMappa(dati['banca']),
      prelievo: AnteprimaPrelievo.daMappa(dati['prelievo']),
      tariffe: TariffePrelievo.daMappa(dati['tariffePrelievo']),
    );
  }

  /// Quanto costerebbe prelevare adesso. Nullo se Stripe non ha detto il saldo.
  final AnteprimaPrelievo? prelievo;

  /// Le tariffe dei prelievi, come le manda il server.
  final TariffePrelievo tariffe;

  /// Nullo quando non si sa: vedi `PaymentsService.saldoSpendibile`.
  final SaldoSpendibile? saldo;

  /// Nullo quando Stripe non la dice: l'app scrive allora "la banca che hai
  /// indicato a Stripe", che e' vero comunque.
  final ContoBancario? banca;
}
