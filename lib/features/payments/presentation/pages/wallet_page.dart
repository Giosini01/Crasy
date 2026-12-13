import 'package:crasy/core/constants/app_routes.dart';
import 'package:crasy/core/theme/app_palette.dart';
import 'package:crasy/core/theme/app_radius.dart';
import 'package:crasy/core/theme/app_spacing.dart';
import 'package:crasy/core/utils/app_date_utils.dart';
import 'package:crasy/core/utils/app_money.dart';
import 'package:crasy/core/widgets/app_background.dart';
import 'package:crasy/core/widgets/crasy_button.dart';
import 'package:crasy/core/widgets/empty_state.dart';
import 'package:crasy/core/widgets/flame_waiting.dart';
import 'package:crasy/features/challenges/presentation/providers/challenge_providers.dart';
import 'package:crasy/features/inviti/presentation/providers/inviti_providers.dart';
import 'package:crasy/features/payments/domain/entities/conto_bancario.dart';
import 'package:crasy/features/payments/domain/entities/prize_status.dart';
import 'package:crasy/features/payments/domain/entities/saldo_spendibile.dart';
import 'package:crasy/features/payments/domain/entities/spese_prelievo.dart';
import 'package:crasy/features/payments/domain/entities/wallet.dart';
import 'package:crasy/features/payments/presentation/providers/payments_providers.dart';
import 'package:crasy/features/payments/presentation/widgets/collega_conto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// **I soldi vinti, e il modo di portarseli via.**
///
/// La schermata risponde a tre domande, in quest'ordine, e a nient'altro:
///
/// 1. **Quanto ho**, e quanto di questo posso usare adesso o e' ancora in
///    arrivo. Le due righe sommano sempre al totale.
/// 2. **Come lo prelevo**, con un bottone solo.
/// 3. **Dov'e' finito il mio ultimo prelievo**: su quale conto, ed entro quando
///    arriva.
///
/// Sotto, i movimenti. Banca, regole, conto Stripe e permesso di usare i premi
/// per le missioni stanno nell'ingranaggio in alto: prima erano tutti qui sotto
/// il bottone, e chi apriva il portafoglio trovava sei righe di spiegazioni
/// prima dei suoi soldi. Vedi `WalletSettingsPage`.
class WalletPage extends ConsumerStatefulWidget {
  const WalletPage({super.key});

  @override
  ConsumerState<WalletPage> createState() => _WalletPageState();
}

class _WalletPageState extends ConsumerState<WalletPage> {
  bool _working = false;
  String? _message;

  /// **La conferma del prelievo, con le spese voce per voce.**
  ///
  /// Le cifre vengono dal server (`statoConto`): quanto partirebbe adesso, le
  /// spese di Stripe che paga chi preleva, se e' il primo prelievo del mese. Se il
  /// server non le ha dette, si scrive la regola con le tariffe, senza inventare
  /// un totale.
  Future<bool> _confermaIlPrelievo() async {
    final riepilogo = ref.read(riepilogoContoProvider).valueOrNull;
    final anteprima = riepilogo?.prelievo;
    final tariffe = riepilogo?.tariffe ?? TariffePrelievo.predefinite;
    final banca = riepilogo?.banca?.descrizione ?? 'la tua banca';
    final entro = AppDateUtils.aggiungiGiorniLavorativi(
      DateTime.now(),
      Wallet.giorniPerIlPrelievo,
    );

    Widget riga(String testo, String cifra, {bool forte = false}) {
      final stile = forte
          ? Theme.of(context).textTheme.titleSmall
          : Theme.of(context).textTheme.bodyMedium;

      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: Text(testo, style: stile)),
            const SizedBox(width: AppSpacing.sm),
            Text(cifra, style: stile),
          ],
        ),
      );
    }

    final si = await showDialog<bool>(
      context: context,
      builder: (finestra) => AlertDialog(
        title: const Text('Confermi il prelievo?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (anteprima != null) ...[
              riga('Prelevi', AppMoney.format(anteprima.disponibileCents)),
              if (anteprima.primoDelMese)
                riga(
                  'Spese Stripe: conto attivo del mese',
                  '−${AppMoney.format(tariffe.contoAttivoCents)}',
                ),
              riga(
                'Spese Stripe: bonifico '
                    '(${AppMoney.format(tariffe.bonificoCents)} + '
                    '${tariffe.percentuale})',
                '−${AppMoney.format(anteprima.speseCents - (anteprima.primoDelMese ? tariffe.contoAttivoCents : 0))}',
              ),
              const Divider(),
              riga(
                'Ti arrivano',
                AppMoney.format(anteprima.arrivaCents),
                forte: true,
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                'Su $banca, entro ${Wallet.giorniPerIlPrelievo} giorni '
                'lavorativi: al più tardi '
                '${AppDateUtils.formatGiornoDellaSettimana(entro)}.',
                style: Theme.of(finestra).textTheme.bodySmall,
              ),
            ] else
              Text(
                'Le spese sono i costi di Stripe per il bonifico, e le paghi '
                'tu: ${AppMoney.format(tariffe.contoAttivoCents)} al primo '
                'prelievo del mese, più ${AppMoney.format(tariffe.bonificoCents)} '
                'e il ${tariffe.percentuale} a ogni prelievo. Arrivano su '
                '$banca entro ${Wallet.giorniPerIlPrelievo} giorni lavorativi.',
              ),
            const SizedBox(height: AppSpacing.sm),
            // **Chi prende questi soldi, detto chiaro.** Non CRASY: Stripe, che
            // custodisce i premi a nome di chi li vince e fa il bonifico.
            Text(
              anteprima == null || anteprima.primoDelMese
                  ? 'Queste spese non le prende CRASY. Le chiede Stripe, la '
                        'società che custodisce i tuoi premi a nome tuo e ti '
                        'fa il bonifico: '
                        '${AppMoney.format(tariffe.contoAttivoCents)} per '
                        'tenere attivo il tuo conto nel mese in cui ricevi '
                        'soldi, più il costo del bonifico. CRASY non ci '
                        'guadagna niente. Il conto attivo si paga una volta '
                        'al mese: gli altri prelievi di questo mese pagano '
                        'solo il bonifico.'
                  : 'Queste spese non le prende CRASY: sono il costo che '
                        'Stripe chiede per il bonifico. Il conto attivo di '
                        'questo mese l\'hai già pagato.',
              style: Theme.of(finestra).textTheme.bodySmall,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(finestra).pop(false),
            child: const Text('Annulla'),
          ),
          TextButton(
            onPressed: () => Navigator.of(finestra).pop(true),
            child: const Text('Preleva'),
          ),
        ],
      ),
    );

    return si == true;
  }

  Future<void> _withdraw() async {
    // **Prima il conto, poi i soldi.** Chi non l'ha ancora collegato non si
    // prende un errore: si prende la spiegazione e il modulo, una volta sola.
    // Vedi `assicuratiIlConto`.
    //
    // **L'attesa qui dentro si vede gia'.** Mentre chiede al server a che
    // punto e' il conto, `assicuratiIlConto` copre lo schermo con la sua
    // fiamma; il velo di questa pagina si accende dopo, sul prelievo.
    if (!await assicuratiIlConto(context, ref) || !mounted) {
      return;
    }

    // **Le spese si leggono prima, non in banca.** Le paga chi preleva, tutte:
    // si dice quanto parte, quanto si trattiene e perche', e quanto arriva.
    if (!await _confermaIlPrelievo() || !mounted) {
      return;
    }

    setState(() {
      _working = true;
      _message = null;
    });

    final payments = ref.read(paymentsServiceProvider);

    try {
      final esito = await payments.withdraw();

      if (!mounted) {
        return;
      }

      final bancaDiPrima = ref.read(riepilogoContoProvider).valueOrNull?.banca;

      ref
        ..invalidate(saldoSpendibileProvider)
        ..invalidate(riepilogoContoProvider);

      final motivo = esito.motivo;

      if (motivo == null) {
        final partiti =
            esito.suStripeCents - esito.speseCents + esito.manualeCents;

        setState(() {
          _working = false;
          _message = _confermaDelPrelievo(
            partitiCents: partiti,
            speseCents: esito.speseCents,
            inArrivoCents: esito.inArrivoCents,
            banca: esito.banca ?? bancaDiPrima,
          );
        });

        return;
      }

      if (motivo == 'account-mancante' || motivo == 'account-incompleto') {
        // Stripe vuole ancora qualcosa: si riapre la sua pagina.
        // Dal telefono, finito il modulo, si torna qui nel portafoglio.
        final pronto = await payments.startPayoutOnboarding(
          schermata: AppRoutes.wallet,
        );

        if (mounted) {
          setState(() {
            _working = false;
            _message = pronto
                ? 'Il conto è a posto: premi di nuovo per prelevare.'
                : 'Stripe ha bisogno di un dato in più. Finisci nella pagina '
                      'che si è aperta, poi torna qui e premi di nuovo.';
          });
        }

        return;
      }

      setState(() {
        _working = false;
        _message = switch (motivo) {
          'in-arrivo' =>
            'I tuoi premi più recenti sono ancora in arrivo: Stripe li rende '
                'prelevabili qualche giorno dopo la vittoria. Riprova fra '
                'qualche giorno.',
          'gia-in-corso' => 'Ne hai già chiesto uno: è in viaggio.',
          'saldo-basso' =>
            'Servono almeno '
                '${AppMoney.format(Wallet.minimumWithdrawalCents)} per '
                'prelevare.',
          _ => 'Non ci siamo riusciti. Riprova fra poco.',
        };
      });
    } on Object catch (_) {
      if (mounted) {
        setState(() {
          _working = false;
          _message = 'Non ci siamo riusciti. Riprova fra poco.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final texts = context.texts;
    final portafoglio = ref.watch(walletProvider);
    final datiInArrivo = ref.watch(payoutDetailsProvider);
    final contoInArrivo = ref.watch(contoProntoProvider);
    final riepilogoInArrivo = ref.watch(riepilogoContoProvider);
    final wallet = portafoglio.valueOrNull ?? const Wallet();
    final dati = datiInArrivo.valueOrNull;
    final contoPronto = contoInArrivo.valueOrNull == true;
    final balance = ref.watch(walletBalanceProvider);
    final bonus = ref.watch(statoInvitiProvider).valueOrNull?.bonus;
    final riepilogo = riepilogoInArrivo.valueOrNull;
    final saldo = riepilogo?.saldo;

    // **Disponibili e in arrivo**, divisi in modo che sommino al totale. Senza
    // conto Stripe i soldi stanno tutti su CRASY e non c'e' niente in arrivo;
    // con il conto, la parte in arrivo la dice Stripe. Se Stripe non risponde
    // le due righe non compaiono: meglio nessuna cifra che una inventata.
    final riparto = !paymentsEnabled || balance <= 0
        ? null
        : saldo != null
        ? RipartoDelSaldo.di(
            totaleCents: balance,
            inArrivoCents: saldo.inArrivoCents,
          )
        : riepilogoInArrivo.hasValue && !contoPronto
        ? RipartoDelSaldo.di(totaleCents: balance, inArrivoCents: 0)
        : null;

    // **Mentre carica, la fiamma: niente zeri.** Prima la pagina si disegnava
    // subito con quello che non era ancora arrivato — "€ 0,00", un bottone
    // spento, "Ancora niente" nei movimenti — e un attimo dopo cambiava tutto.
    // Chi ha dei soldi qui dentro, per quell'attimo, li vede spariti.
    //
    // Il riepilogo di Stripe non si aspetta: arriva dopo, e al suo posto gira
    // una fiamma piccola dentro il riquadro del saldo.
    final essenziali = <AsyncValue<Object?>>[
      portafoglio,
      if (!paymentsEnabled) ref.watch(myTrophiesProvider),
    ];
    final tutte = <AsyncValue<Object?>>[
      ...essenziali,
      if (paymentsEnabled) ...[datiInArrivo, contoInArrivo],
    ];
    final caricando = tutte.any((fonte) => !fonte.hasValue && !fonte.hasError);

    // **Un guasto non e' un'attesa.** Se il saldo non si legge lo si dice,
    // invece di far girare la fiamma per sempre o di scrivere uno zero che
    // non e' vero.
    final guasto = essenziali.any((fonte) => fonte.hasError && !fonte.hasValue);

    final inViaggioAMano = wallet.withdrawingCents;
    final ultimoPrelievo = wallet.prelievoInViaggio(DateTime.now());

    return VeloDiAttesa(
      acceso: _working,
      child: Scaffold(
        appBar: AppBar(
          leading: const BackButton(),
          title: const Text('Portafoglio'),
          actions: [
            if (paymentsEnabled)
              IconButton(
                onPressed: () => context.push(AppRoutes.walletSettings),
                icon: const Icon(Icons.settings_outlined, size: 22),
                tooltip: 'Impostazioni portafoglio',
                color: palette.textPrimary,
              ),
          ],
        ),
        body: AppBackground(
          child: guasto
              ? const Padding(
                  padding: EdgeInsets.symmetric(horizontal: AppSpacing.page),
                  child: EmptyState(
                    title: 'Portafoglio non disponibile',
                    message: 'Non riusciamo a leggerlo. Riprova tra poco.',
                  ),
                )
              : caricando
              ? const Center(child: FiammaCheGira())
              : SafeArea(
                  top: false,
                  bottom: false,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.page,
                      AppSpacing.md,
                      AppSpacing.page,
                      AppSpacing.xxl,
                    ),
                    children: [
                      _Saldo(
                        totaleCents: balance,
                        dove: _dove(wallet),
                        riparto: riparto,
                        saldo: saldo,
                        caricandoRiparto:
                            paymentsEnabled &&
                            balance > 0 &&
                            riepilogoInArrivo.isLoading,
                      ),
                      if (paymentsEnabled) ...[
                        const SizedBox(height: AppSpacing.lg),
                        // **Un prelievo a mano gia' chiesto blocca il bottone.**
                        // Sono soldi rimasti su CRASY, che partono con un
                        // bonifico nostro: chiederli due volte vorrebbe dire due
                        // bonifici per gli stessi soldi.
                        if (inViaggioAMano > 0)
                          _InViaggio(
                            cifraCents: inViaggioAMano,
                            verso: dati != null && dati.isComplete
                                ? dati.ibanTail
                                : 'il tuo conto',
                            entro: null,
                          )
                        else ...[
                          // **Il bottone c'e' sempre, anche spento.** Nascosto
                          // sotto i dieci euro, chi ne ha tre non saprebbe
                          // nemmeno che il prelievo esiste, ne' quanto gli
                          // manca.
                          CrasyButton(
                            label: _etichetta(
                              wallet,
                              balance,
                              riparto,
                              saldo,
                              caricando: riepilogoInArrivo.isLoading,
                            ),
                            loading: _working,
                            onPressed: _prelevabile(wallet, riparto)
                                ? _withdraw
                                : null,
                          ),
                          const SizedBox(height: AppSpacing.xs),
                          Text(
                            // **Le spese con la cifra, quando il server la
                            // dice**: sono i costi di Stripe, e li paga chi
                            // preleva. Vedi `TariffePrelievo`.
                            riepilogo?.prelievo != null && wallet.canWithdraw
                                ? 'Spese Stripe '
                                      '${AppMoney.format(riepilogo!.prelievo!.speseCents)} · '
                                      'ti arrivano '
                                      '${AppMoney.format(riepilogo.prelievo!.arrivaCents)} · '
                                      'entro ${Wallet.giorniPerIlPrelievo} '
                                      'giorni lavorativi'
                                : contoPronto ||
                                      (dati != null && dati.isComplete)
                                ? 'Da ${AppMoney.format(Wallet.minimumWithdrawalCents)} '
                                      'in su · spese di Stripe a carico tuo · '
                                      'arrivano entro '
                                      '${Wallet.giorniPerIlPrelievo} giorni '
                                      'lavorativi'
                                : 'La prima volta servono nome, cognome e '
                                      'IBAN, poi Stripe ti chiede di '
                                      'confermarli: è la legge per chiunque '
                                      'riceva denaro, e si fa una volta sola.',
                            textAlign: TextAlign.center,
                            style: texts.bodySmall?.copyWith(
                              color: palette.textSecondary,
                            ),
                          ),
                        ],
                        if (_message != null) ...[
                          const SizedBox(height: AppSpacing.md),
                          Text(_message!, style: texts.bodyMedium),
                        ],
                        // **L'ultimo prelievo, finche' non e' arrivato.** Su
                        // quale conto e' andato ed entro che giorno: le due
                        // cose che chi ha appena prelevato si chiede.
                        if (inViaggioAMano <= 0 && ultimoPrelievo != null) ...[
                          const SizedBox(height: AppSpacing.lg),
                          _InViaggio(
                            cifraCents: ultimoPrelievo.inBancaCents,
                            verso:
                                ultimoPrelievo.conto?.descrizione ??
                                riepilogo?.banca?.descrizione ??
                                'la banca che hai indicato a Stripe',
                            entro: ultimoPrelievo.arrivaEntro,
                          ),
                        ],
                        // **Il bonus inviti, a parte e detto per quello che
                        // e'.** Non e' nel saldo qui sopra e non si preleva: e'
                        // un credito promozionale registrato.
                        if (bonus != null) ...[
                          const SizedBox(height: AppSpacing.md),
                          _Bonus(cents: bonus.cents),
                        ],
                      ],
                      const SizedBox(height: AppSpacing.xl),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              'MOVIMENTI',
                              style: texts.labelSmall?.copyWith(
                                color: palette.textFaint,
                                letterSpacing: 1.2,
                              ),
                            ),
                          ),
                          // **L'estratto conto sta qui**: il portafoglio mostra
                          // solo i soldi che passano dentro CRASY, e chi cerca
                          // un pagamento fatto con la carta lo cerca da qui.
                          TextButton(
                            onPressed: () => context.push(AppRoutes.ledger),
                            child: Text(
                              'TUTTI',
                              style: texts.labelSmall?.copyWith(
                                color: palette.textPrimary,
                                letterSpacing: 1.1,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (wallet.movements.isEmpty)
                        const EmptyState(
                          title: 'Ancora niente',
                          message:
                              'Qui finiscono i premi che vinci, uno per riga, con la '
                              'missione da cui arrivano.',
                        )
                      else
                        for (final movement in wallet.movements)
                          _Movimento(movement: movement),
                    ],
                  ),
                ),
        ),
      ),
    );
  }

  /// Se il bottone si puo' premere. **L'ultima parola e' del server**: qui si
  /// spegne solo quando si sa gia' che direbbe di no.
  bool _prelevabile(Wallet wallet, RipartoDelSaldo? riparto) {
    if (!wallet.canWithdraw) {
      return false;
    }

    return riparto == null ||
        riparto.disponibiliCents >= Wallet.minimumWithdrawalCents;
  }

  String _etichetta(
    Wallet wallet,
    int balance,
    RipartoDelSaldo? riparto,
    SaldoSpendibile? saldo, {
    required bool caricando,
  }) {
    if (!wallet.canWithdraw) {
      return 'Ti mancano '
          '${AppMoney.format(Wallet.minimumWithdrawalCents - balance)}';
    }

    // **Mentre Stripe risponde, niente cifra.** Scrivere il totale e un attimo
    // dopo la parte disponibile, piu' bassa, sembrerebbero soldi spariti.
    if (riparto == null && caricando) {
      return 'Preleva';
    }

    if (riparto == null) {
      return 'Preleva ${AppMoney.format(balance)}';
    }

    // Abbastanza in tutto, ma quasi tutto ancora in arrivo: si dice quando.
    if (riparto.disponibiliCents < Wallet.minimumWithdrawalCents) {
      return 'Prelevabili ${saldo?.quando ?? 'fra qualche giorno'}';
    }

    return 'Preleva ${AppMoney.format(riparto.disponibiliCents)}';
  }

  /// Dove sono i soldi, adesso, in una riga.
  String _dove(Wallet wallet) {
    if (!paymentsEnabled) {
      return 'I pagamenti non sono ancora attivi, quindi questi soldi te li '
          'deve chi ha lanciato la challenge: CRASY non li ha in cassa e non fa '
          'da garante.';
    }

    if (wallet.balanceCents <= 0) {
      return 'Qui finiscono i premi che vinci, su un conto Stripe a nome tuo: '
          'CRASY non tiene i tuoi soldi.';
    }

    // **Dove sono, detto per quello che e'.** Se una parte e' ancora su
    // CRASY lo si dice: un portafoglio che non dice dove sono i soldi e' la
    // cosa piu' vicina a una truffa che si possa costruire in buona fede.
    if (wallet.inCustodiaCents > 0) {
      return 'Sono tuoi. ${AppMoney.format(wallet.inCustodiaCents)} sono '
          'ancora su CRASY: passano sul tuo conto appena aggiungi il tuo IBAN.';
    }

    return 'Sono tuoi, su un conto Stripe a nome tuo: CRASY non li tiene.';
  }
}

/// Il messaggio dopo un prelievo partito: **quanto, verso dove, entro quando.**
///
/// Prima diceva "arrivano in qualche giorno", e chi aveva prelevato restava con
/// le due domande di prima: su quale conto, e fino a quando aspettare prima di
/// preoccuparsi. La data e' quella del terzo giorno lavorativo: una promessa
/// "al massimo", non una previsione.
String _confermaDelPrelievo({
  required int partitiCents,
  required int speseCents,
  required int inArrivoCents,
  required ContoBancario? banca,
}) {
  final entro = AppDateUtils.aggiungiGiorniLavorativi(
    DateTime.now(),
    Wallet.giorniPerIlPrelievo,
  );

  return [
    'Fatto: ${AppMoney.format(partitiCents)} in viaggio verso '
        '${banca?.descrizione ?? 'la tua banca'}.',
    'Arrivano entro ${Wallet.giorniPerIlPrelievo} giorni lavorativi, al più '
        'tardi ${AppDateUtils.formatGiornoDellaSettimana(entro)}.',
    if (speseCents > 0)
      '${AppMoney.format(speseCents)} sono le spese di Stripe per il bonifico.',
    if (inArrivoCents > 0)
      'Altri ${AppMoney.format(inArrivoCents)} sono ancora in arrivo: li potrai '
          'prelevare fra qualche giorno.',
  ].join(' ');
}

/// **Il totale, e sotto le due parti che lo compongono.**
///
/// Niente fondo colorato: il rosso sta solo sulla cifra, che e' l'unica cosa
/// che deve saltare all'occhio. Il riquadro rosa di prima faceva sembrare
/// tutta la parte alta un avviso.
class _Saldo extends StatelessWidget {
  const _Saldo({
    required this.totaleCents,
    required this.dove,
    required this.riparto,
    required this.saldo,
    required this.caricandoRiparto,
  });

  final int totaleCents;
  final String dove;
  final RipartoDelSaldo? riparto;
  final SaldoSpendibile? saldo;
  final bool caricandoRiparto;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final texts = context.texts;
    final parti = riparto;

    return Container(
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: palette.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'TOTALE',
            style: texts.labelSmall?.copyWith(
              color: palette.textFaint,
              letterSpacing: 1.2,
            ),
          ),
          const SizedBox(height: AppSpacing.xxs),
          Text(
            AppMoney.format(totaleCents),
            style: texts.displayLarge?.copyWith(color: palette.accent),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            dove,
            style: texts.bodySmall?.copyWith(color: palette.textSecondary),
          ),
          if (parti != null) ...[
            const SizedBox(height: AppSpacing.md),
            Divider(color: palette.line, height: 1),
            const SizedBox(height: AppSpacing.sm),
            _Parte(
              piena: true,
              titolo: 'Disponibili adesso',
              sotto: 'Li puoi prelevare o usare per una missione',
              cifraCents: parti.disponibiliCents,
            ),
            const SizedBox(height: AppSpacing.sm),
            _Parte(
              piena: false,
              titolo: 'In arrivo',
              sotto: parti.inArrivoCents > 0
                  ? 'Stripe li rende disponibili '
                        '${saldo?.quando ?? 'fra qualche giorno'}'
                  : 'Niente in arrivo',
              cifraCents: parti.inArrivoCents,
            ),
          ] else if (caricandoRiparto) ...[
            const SizedBox(height: AppSpacing.md),
            const Align(
              alignment: Alignment.centerLeft,
              child: FiammaCheGira(misura: 22),
            ),
          ],
        ],
      ),
    );
  }
}

/// Una delle due parti del saldo: il pallino pieno per quello che c'e' adesso,
/// vuoto per quello che deve ancora arrivare.
class _Parte extends StatelessWidget {
  const _Parte({
    required this.piena,
    required this.titolo,
    required this.sotto,
    required this.cifraCents,
  });

  final bool piena;
  final String titolo;
  final String sotto;
  final int cifraCents;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final texts = context.texts;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 5),
          child: Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: piena ? palette.accent : null,
              border: Border.all(color: palette.accent, width: 1.5),
            ),
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(titolo, style: texts.labelMedium),
              Text(
                sotto,
                style: texts.bodySmall?.copyWith(color: palette.textFaint),
              ),
            ],
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        Text(
          AppMoney.format(cifraCents),
          style: texts.titleSmall?.copyWith(
            color: piena ? palette.textPrimary : palette.textSecondary,
          ),
        ),
      ],
    );
  }
}

/// **Un prelievo in viaggio**: quanto, verso quale conto, entro quando.
class _InViaggio extends StatelessWidget {
  const _InViaggio({
    required this.cifraCents,
    required this.verso,
    required this.entro,
  });

  final int cifraCents;
  final String verso;

  /// Il giorno entro cui arriva. Nullo per un bonifico a mano, che non ha un
  /// giorno di partenza scritto.
  final DateTime? entro;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final texts = context.texts;
    final giorno = entro;

    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: palette.surfaceMuted,
        borderRadius: BorderRadius.circular(AppRadius.lg),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.schedule_rounded, size: 20, color: palette.textPrimary),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'PRELIEVO IN VIAGGIO',
                  style: texts.labelSmall?.copyWith(
                    color: palette.textFaint,
                    letterSpacing: 1.2,
                  ),
                ),
                const SizedBox(height: AppSpacing.xxs),
                Text(
                  '${AppMoney.format(cifraCents)} verso $verso',
                  style: texts.titleSmall,
                ),
                const SizedBox(height: 2),
                Text(
                  giorno == null
                      ? 'Arrivano entro ${Wallet.giorniPerIlPrelievo} giorni '
                            'lavorativi.'
                      : 'Arrivano entro ${Wallet.giorniPerIlPrelievo} giorni '
                            'lavorativi: al più tardi '
                            '${AppDateUtils.formatGiornoDellaSettimana(giorno)}.',
                  style: texts.bodySmall?.copyWith(
                    color: palette.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Il bonus inviti: fuori dal saldo, e detto per quello che e'.
class _Bonus extends StatelessWidget {
  const _Bonus({required this.cents});

  final int cents;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;

    return GestureDetector(
      onTap: () => context.push(AppRoutes.invita),
      behavior: HitTestBehavior.opaque,
      child: Container(
        padding: const EdgeInsets.all(AppSpacing.sm),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppRadius.md),
          border: Border.all(color: palette.line),
        ),
        child: Row(
          children: [
            Icon(Icons.card_giftcard_rounded, size: 18, color: palette.accent),
            const SizedBox(width: AppSpacing.xs),
            Expanded(
              child: Text(
                'Bonus inviti ${AppMoney.format(cents)}: credito '
                'promozionale, non ancora prelevabile e fuori dal saldo.',
                style: context.texts.bodySmall,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Una riga del portafoglio: quanto, da dove, quando.
class _Movimento extends StatelessWidget {
  const _Movimento({required this.movement});

  final WalletMovement movement;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final texts = context.texts;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  movement.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: texts.labelMedium,
                ),
                if (movement.createdAt case final quando?) ...[
                  const SizedBox(height: 1),
                  Text(
                    // **Cosa e', accanto a quando.** Una missione pagata col
                    // portafoglio ha il titolo della gara in testa, come un
                    // premio vinto; un prelievo dice su quale conto e' andato.
                    movement.note.isEmpty
                        ? AppDateUtils.shortTimeAgo(quando)
                        : '${movement.note} · '
                              '${AppDateUtils.shortTimeAgo(quando)}',
                    style: texts.labelSmall?.copyWith(color: palette.textFaint),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          // **Il segno c'e' sempre**, anche davanti a un premio: senza, un
          // accredito e un prelievo della stessa cifra sono due righe uguali.
          Text(
            '${movement.isPrize ? '+' : ''}'
            '${AppMoney.format(movement.amountCents)}',
            style: texts.titleSmall?.copyWith(
              color: movement.isPrize ? palette.accent : palette.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}
