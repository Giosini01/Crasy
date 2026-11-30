import 'package:crasy/core/constants/app_routes.dart';
import 'package:crasy/core/theme/app_palette.dart';
import 'package:crasy/core/theme/app_radius.dart';
import 'package:crasy/core/theme/app_spacing.dart';
import 'package:crasy/core/utils/app_money.dart';
import 'package:crasy/core/widgets/flame_waiting.dart';
import 'package:crasy/features/challenges/presentation/providers/challenge_providers.dart';
import 'package:crasy/features/payments/domain/entities/prize_status.dart';
import 'package:crasy/features/payments/domain/entities/wallet.dart';
import 'package:crasy/features/payments/presentation/providers/payments_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// Il portafoglio, in cima al profilo.
///
/// Sta in cima perche' e' l'unica cosa del profilo che **vale del denaro**.
/// **Senza fondo colorato**: il rosa di prima lo faceva sembrare un avviso, e
/// il rosso resta solo sulla cifra, che e' la cosa da vedere.
///
/// Sotto la cifra, quando Stripe lo dice, **quanto si puo' usare adesso e
/// quanto e' ancora in arrivo**: il totale da solo prometteva dei soldi che a
/// volte non si potevano ancora toccare.
///
/// **Dice quanto, e si apre.** Il prelievo stava qui dentro, in un tasto
/// piccolo accanto alla cifra, in mezzo a una schermata che parla di tutt'altro
/// — le foto, le figurine, gli amici. Adesso sta nella sua schermata, con i
/// movimenti per esteso e la registrazione spiegata: questo riquadro e' il modo
/// di accorgersene passando.
///
/// Due posti che fanno la stessa cosa sarebbero due posti da tenere d'accordo,
/// e il giorno in cui una regola cambia ne resta indietro uno.
class WalletCard extends ConsumerWidget {
  const WalletCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final texts = context.texts;
    final portafoglio = ref.watch(walletProvider);
    final wallet = portafoglio.valueOrNull ?? const Wallet();
    final balance = ref.watch(walletBalanceProvider);

    // **Finche' la cifra non arriva, la fiamma al suo posto.** Prima il
    // riquadro partiva da "€ 0,00" con sotto "Qui finiscono i premi che
    // vinci", e un attimo dopo diceva un'altra cosa: chi ha dei soldi qui
    // dentro, per quell'attimo, li vedeva spariti.
    //
    // Senza pagamenti la cifra si conta dai trofei, non dal portafoglio: vedi
    // `walletBalanceProvider`.
    final fonte = paymentsEnabled ? portafoglio : ref.watch(myTrophiesProvider);
    final caricando = !fonte.hasValue && !fonte.hasError;

    // Se non si legge, un trattino e la riga che lo dice: uno zero sarebbe
    // una cifra, e non e' quella vera.
    final guasto = fonte.hasError && !fonte.hasValue;

    // **Disponibili e in arrivo**, solo quando Stripe li dice. Si chiedono
    // solo a chi ha qualcosa: a saldo zero non c'e' niente da dividere.
    final saldo = paymentsEnabled && balance > 0
        ? ref.watch(riepilogoContoProvider).valueOrNull?.saldo
        : null;
    final riparto = saldo == null
        ? null
        : RipartoDelSaldo.di(
            totaleCents: balance,
            inArrivoCents: saldo.inArrivoCents,
          );

    return GestureDetector(
      onTap: () => context.push(AppRoutes.wallet),
      behavior: HitTestBehavior.opaque,
      child: Container(
        margin: const EdgeInsets.only(bottom: AppSpacing.md),
        padding: const EdgeInsets.all(AppSpacing.md),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppRadius.lg),
          border: Border.all(color: palette.line),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  'PORTAFOGLIO',
                  style: texts.labelSmall?.copyWith(
                    color: palette.textFaint,
                    letterSpacing: 1.2,
                  ),
                ),
                const Spacer(),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 18,
                  color: palette.textFaint,
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            if (caricando)
              const _CifraInArrivo()
            else ...[
              Text(
                guasto ? '–' : AppMoney.format(balance),
                style: texts.displaySmall?.copyWith(color: palette.accent),
              ),
              const SizedBox(height: AppSpacing.xs),
              if (!guasto && riparto != null)
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: AppMoney.format(riparto.disponibiliCents),
                        style: TextStyle(
                          color: palette.textPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const TextSpan(text: ' disponibili · '),
                      TextSpan(
                        text: AppMoney.format(riparto.inArrivoCents),
                        style: TextStyle(
                          color: palette.textPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const TextSpan(text: ' in arrivo'),
                    ],
                  ),
                  style: texts.bodySmall?.copyWith(
                    color: palette.textSecondary,
                  ),
                )
              else
                Text(
                  guasto
                      ? 'Non riusciamo a leggere il portafoglio. Riprova tra '
                            'poco.'
                      : _note(wallet),
                  style: texts.bodySmall?.copyWith(
                    color: palette.textSecondary,
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  /// La riga sotto il saldo. Dice tre cose diverse in tre situazioni diverse, e
  /// nessuna delle tre e' un ornamento.
  String _note(Wallet wallet) {
    if (!paymentsEnabled) {
      return 'Quanto hai vinto finora. I pagamenti non sono ancora attivi, '
          'quindi questi soldi te li deve chi ha lanciato la challenge: CRASY '
          'non li ha in cassa e non fa da garante.';
    }

    if (wallet.balanceCents <= 0) {
      return 'Qui finiscono i premi che vinci, su un conto Stripe a nome tuo: '
          'CRASY non tiene i tuoi soldi.';
    }

    if (!wallet.canWithdraw) {
      return wallet.inCustodiaCents > 0
          ? 'I soldi sono tuoi: ti arrivano appena aggiungi il tuo IBAN. '
                'Da ${AppMoney.format(Wallet.minimumWithdrawalCents)} in su li '
                'puoi prelevare.'
          : 'I soldi sono tuoi, sul tuo conto Stripe. Da '
                '${AppMoney.format(Wallet.minimumWithdrawalCents)} in su li '
                'puoi prelevare.';
    }

    return 'Puoi prelevarli: tocca qui.';
  }
}

/// Quanto ha vinto una persona, sul suo profilo pubblico.
///
/// Ha la stessa faccia del portafoglio e dice una cosa diversa: quello e' il
/// saldo di adesso, questo e' **il totale di sempre**. Il primo scende quando
/// uno preleva — cioe' proprio nel momento in cui CRASY ha mantenuto la
/// promessa meglio — e sarebbe assurdo che il profilo di chi ha vinto e
/// incassato mille euro dicesse zero.
class PrizeTotalCard extends StatelessWidget {
  const PrizeTotalCard({
    required this.prizeCents,
    this.caricando = false,
    super.key,
  });

  /// Quanto ha vinto. **Nullo se non si sa**: la lettura e' fallita, e al
  /// posto della cifra va un trattino — "€ 0,00" direbbe che non ha mai vinto
  /// niente, che e' un'altra cosa.
  final int? prizeCents;

  /// **Mentre arriva, la fiamma al posto della cifra.** Prima il riquadro
  /// partiva grigio con "€ 0,00" e diventava rosso un attimo dopo: per
  /// quell'attimo, chi aveva vinto mille euro sembrava non averne mai visto
  /// uno.
  final bool caricando;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final texts = context.texts;
    final cents = prizeCents;
    final won = cents != null && cents > 0;

    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        // **Come il portafoglio: un filetto, niente fondo rosa.** Il rosso sta
        // solo sulla cifra, e senza vittorie nemmeno li': il rosso e' il colore
        // dei soldi, e acceso su uno zero sarebbe una promessa mancata.
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: palette.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'HA VINTO',
            style: texts.labelSmall?.copyWith(
              color: won ? palette.accent : palette.textFaint,
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          if (caricando)
            const _CifraInArrivo()
          else
            Text(
              cents == null ? '–' : AppMoney.format(cents),
              style: texts.displaySmall?.copyWith(
                color: won ? palette.accent : palette.textFaint,
              ),
            ),
        ],
      ),
    );
  }
}

/// La fiamma piccola al posto di una cifra che sta arrivando.
///
/// **Alta quanto la cifra che sostituisce**: quando il numero arriva si mette
/// esattamente dove girava la fiamma, e la sua riga non cambia altezza.
class _CifraInArrivo extends StatelessWidget {
  const _CifraInArrivo();

  @override
  Widget build(BuildContext context) {
    return const SizedBox(
      height: 32,
      child: Align(
        alignment: Alignment.centerLeft,
        child: FiammaCheGira(misura: 28),
      ),
    );
  }
}
