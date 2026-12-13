import 'package:crasy/core/constants/app_routes.dart';
import 'package:crasy/core/theme/app_palette.dart';
import 'package:crasy/core/theme/app_spacing.dart';
import 'package:crasy/core/utils/app_money.dart';
import 'package:crasy/core/widgets/app_background.dart';
import 'package:crasy/core/widgets/flame_waiting.dart';
import 'package:crasy/features/challenges/presentation/providers/challenge_providers.dart';
import 'package:crasy/features/payments/domain/entities/spese_prelievo.dart';
import 'package:crasy/features/payments/domain/entities/wallet.dart';
import 'package:crasy/features/payments/presentation/pages/payout_details_page.dart';
import 'package:crasy/features/payments/presentation/providers/payments_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// **Le impostazioni del portafoglio: dove arrivano i soldi, e con che regole.**
///
/// Prima stava tutto nella pagina del portafoglio, sotto il bottone: la banca,
/// il conto Stripe, il permesso di usare i premi per le missioni, i dati da
/// cambiare. Erano cose giuste messe nel posto sbagliato — chi apre il
/// portafoglio vuole sapere quanto ha, e ci trovava sei righe di spiegazioni
/// prima dei suoi soldi.
///
/// Qui ci sono le risposte a chi si chiede **"su quale conto mi arrivano, e in
/// quanto tempo?"**. La banca e' quella vera, letta da Stripe: vedi
/// `functions/banca.js`.
class WalletSettingsPage extends ConsumerStatefulWidget {
  const WalletSettingsPage({super.key});

  @override
  ConsumerState<WalletSettingsPage> createState() => _WalletSettingsPageState();
}

class _WalletSettingsPageState extends ConsumerState<WalletSettingsPage> {
  /// Mentre si apre la pagina del conto su Stripe: il server prepara il
  /// collegamento, e ci puo' mettere fino a mezzo minuto.
  bool _aproStripe = false;

  /// Mentre si salva il permesso di usare i premi per le missioni.
  bool _salvoIlPermesso = false;

  String? _message;

  /// Apre la pagina del proprio conto su Stripe, dove si cambia la banca.
  ///
  /// **Coperta, mentre si prepara.** Il collegamento lo chiede il server, e
  /// fino a mezzo minuto senza niente a schermo e' un tasto che sembra non
  /// fare niente: lo si ritocca, e ogni tocco apre un'altra pagina.
  Future<void> _apriContoStripe() async {
    setState(() {
      _aproStripe = true;
      _message = null;
    });

    var aperta = false;

    try {
      aperta = await ref.read(paymentsServiceProvider).apriContoStripe();
    } on Object {
      // Non aperta: lo si dice qui sotto.
    }

    if (!mounted) {
      return;
    }

    setState(() {
      _aproStripe = false;

      if (!aperta) {
        _message =
            'Non siamo riusciti ad aprire il tuo conto Stripe. Riprova fra '
            'poco.';
      }
    });
  }

  /// Chiede il permesso di usare il saldo Stripe per pagare le missioni, con
  /// lo stesso testo che si accetta nella pagina del conto.
  Future<void> _chiediIlPermesso() async {
    final si = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Usa i premi per le missioni'),
        content: const Text(PayoutDetailsPage.testoAddebito),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Non ora'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Autorizzo'),
          ),
        ],
      ),
    );

    final repository = ref.read(walletRepositoryProvider);
    final userId = ref.read(currentUserIdProvider);

    if (si != true || repository == null || userId == null || !mounted) {
      return;
    }

    // Finche' non e' salvato, al posto dell'interruttore la fiamma: toccato
    // due volte, il permesso si scriverebbe due volte.
    setState(() => _salvoIlPermesso = true);

    try {
      await repository.accettaAddebitoDalSaldo(
        userId,
        PayoutDetailsPage.testoAddebito,
      );
    } on Object {
      if (mounted) {
        setState(
          () => _message = 'Non siamo riusciti a salvarlo. Riprova fra poco.',
        );
      }
    } finally {
      if (mounted) {
        setState(() => _salvoIlPermesso = false);
      }
    }
  }

  /// **Toglie il permesso dato qui sopra.** Si chiede conferma, perche' poi
  /// per pagare una missione col saldo bisogna ridarlo.
  Future<void> _revocaIlPermesso() async {
    final si = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Revochi l’autorizzazione?'),
        content: const Text(
          'CRASY non potrà più usare il tuo saldo Stripe per pagare le '
          'missioni: le pagherai con la carta. Puoi ridarla quando vuoi.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Annulla'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Revoca'),
          ),
        ],
      ),
    );

    final repository = ref.read(walletRepositoryProvider);
    final userId = ref.read(currentUserIdProvider);

    if (si != true || repository == null || userId == null || !mounted) {
      return;
    }

    setState(() => _salvoIlPermesso = true);

    try {
      await repository.revocaAddebitoDalSaldo(userId);
    } on Object {
      if (mounted) {
        setState(
          () => _message = 'Non siamo riusciti a revocarla. Riprova fra poco.',
        );
      }
    } finally {
      if (mounted) {
        setState(() => _salvoIlPermesso = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final texts = context.texts;
    final contoInArrivo = ref.watch(contoProntoProvider);
    final datiInArrivo = ref.watch(payoutDetailsProvider);
    final riepilogoInArrivo = ref.watch(riepilogoContoProvider);
    final permessoInArrivo = ref.watch(addebitoAccettatoProvider);
    final contoPronto = contoInArrivo.valueOrNull == true;
    final dati = datiInArrivo.valueOrNull;
    final banca = riepilogoInArrivo.valueOrNull?.banca;
    final tariffe =
        riepilogoInArrivo.valueOrNull?.tariffe ?? TariffePrelievo.predefinite;

    // **Mentre carica, la fiamma: niente righe che cambiano sotto gli
    // occhi.** La banca arriva da Stripe e ci mette un attimo; scrivere prima
    // "la banca che hai indicato a Stripe" e un secondo dopo il nome vero
    // sarebbe una riga che si corregge da sola.
    final caricando = [
      contoInArrivo,
      datiInArrivo,
      riepilogoInArrivo,
    ].any((fonte) => !fonte.hasValue && !fonte.hasError);

    final nota = texts.bodySmall?.copyWith(color: palette.textSecondary);

    return VeloDiAttesa(
      acceso: _aproStripe,
      child: Scaffold(
        appBar: AppBar(
          leading: const BackButton(),
          title: const Text('Impostazioni portafoglio'),
        ),
        body: AppBackground(
          child: caricando
              ? const Center(child: FiammaCheGira())
              : SafeArea(
                  top: false,
                  bottom: false,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.page,
                      AppSpacing.lg,
                      AppSpacing.page,
                      AppSpacing.xxl,
                    ),
                    children: [
                      const _Titolo('DOVE ARRIVANO I SOLDI'),
                      // **Con il conto Stripe pronto, la banca e' la sua.**
                      // Senza, quella scritta nell'app: e' li' che andra' il
                      // primo prelievo, quando il conto nasce.
                      if (contoPronto) ...[
                        if (banca != null) ...[
                          _Riga(
                            etichetta: 'Intestato a',
                            valore:
                                banca.intestatario ??
                                (dati == null
                                    ? '–'
                                    : '${dati.firstName} ${dati.lastName}'),
                          ),
                          if (banca.banca case final nome?)
                            _Riga(etichetta: 'Banca', valore: nome),
                          _Riga(
                            etichetta: 'IBAN',
                            valore: '···· ${banca.ultime4}',
                          ),
                        ] else
                          Text(
                            'Sulla banca che hai indicato a Stripe: la vedi '
                            'aprendo il tuo conto qui sotto.',
                            style: texts.bodyMedium,
                          ),
                        const SizedBox(height: AppSpacing.sm),
                        Text(
                          'Il conto in banca sta su Stripe, a nome tuo: si '
                          'cambia da lì, dove vedi anche tutto quello che è '
                          'arrivato e partito.',
                          style: nota,
                        ),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton(
                            onPressed: _apriContoStripe,
                            child: const Text('Apri il tuo conto Stripe'),
                          ),
                        ),
                      ] else if (dati != null && dati.isComplete) ...[
                        _Riga(
                          etichetta: 'Intestato a',
                          valore: '${dati.firstName} ${dati.lastName}',
                        ),
                        _Riga(etichetta: 'IBAN', valore: dati.ibanTail),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton(
                            onPressed: () =>
                                context.push(AppRoutes.payoutDetails),
                            child: const Text('Cambia i dati'),
                          ),
                        ),
                      ] else
                        Text(
                          'Non hai ancora indicato un conto: te lo chiediamo '
                          'al primo prelievo, una volta sola.',
                          style: texts.bodyMedium,
                        ),
                      const SizedBox(height: AppSpacing.xl),
                      const _Titolo('TEMPI E REGOLE'),
                      const _Riga(
                        etichetta: 'Quando arrivano',
                        valore:
                            'Entro ${Wallet.giorniPerIlPrelievo} giorni '
                            'lavorativi',
                      ),
                      _Riga(
                        etichetta: 'Prelievo minimo',
                        valore: AppMoney.format(Wallet.minimumWithdrawalCents),
                      ),
                      // **Le spese sono i costi di Stripe, e le paga chi
                      // preleva.** Le cifre le manda il server: vedi
                      // `TariffePrelievo`.
                      _Riga(
                        etichetta: 'Conto attivo del mese',
                        valore:
                            '${AppMoney.format(tariffe.contoAttivoCents)}, al '
                            'primo prelievo',
                      ),
                      _Riga(
                        etichetta: 'Bonifico',
                        valore:
                            '${AppMoney.format(tariffe.bonificoCents)} + '
                            '${tariffe.percentuale}, a ogni prelievo',
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      Text(
                        'Sono i costi che Stripe chiede per mandare i soldi in '
                        'banca, e li paghi tu: CRASY non ci guadagna niente. Il '
                        'conto attivo si paga una volta al mese, anche se '
                        'prelevi più volte. Prima di confermare vedi quanto ti '
                        'arriva.',
                        style: nota,
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      Text(
                        'Un premio pagato con la carta di qualcun altro resta '
                        '"in arrivo" per qualche giorno: Stripe lo rende '
                        'disponibile quando ha incassato quel pagamento.',
                        style: nota,
                      ),
                      // **Il permesso di rimettere i premi in gioco.** I premi
                      // stanno sul conto Stripe: per pagarci una missione CRASY
                      // deve poterli prendere da li', e lo fa solo con un si'
                      // detto una volta.
                      if (contoPronto) ...[
                        const SizedBox(height: AppSpacing.xl),
                        const _Titolo('PREMI E MISSIONI'),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Usa i premi per pagare le missioni',
                                style: texts.bodyMedium,
                              ),
                            ),
                            if (_salvoIlPermesso)
                              const Padding(
                                padding: EdgeInsets.all(AppSpacing.xs),
                                child: FiammaCheGira(misura: 24),
                              )
                            else
                              Switch.adaptive(
                                value: permessoInArrivo.valueOrNull == true,
                                activeThumbColor: palette.accent,
                                onChanged: (acceso) => acceso
                                    ? _chiediIlPermesso()
                                    : _revocaIlPermesso(),
                              ),
                          ],
                        ),
                        Text(
                          'Con questo acceso, una missione la puoi pagare con '
                          'i premi che hai vinto invece che con la carta. Solo '
                          'quando lo scegli tu, una alla volta.',
                          style: nota,
                        ),
                      ],
                      if (_message != null) ...[
                        const SizedBox(height: AppSpacing.lg),
                        Text(_message!, style: texts.bodyMedium),
                      ],
                    ],
                  ),
                ),
        ),
      ),
    );
  }
}

/// Il titolo piccolo di una sezione, come nel resto dell'app.
class _Titolo extends StatelessWidget {
  const _Titolo(this.testo);

  final String testo;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xs),
      child: Text(
        testo,
        style: context.texts.labelSmall?.copyWith(
          color: context.palette.textFaint,
          letterSpacing: 1.2,
        ),
      ),
    );
  }
}

/// Una riga etichetta–valore, con il filetto sotto.
class _Riga extends StatelessWidget {
  const _Riga({required this.etichetta, required this.valore});

  final String etichetta;
  final String valore;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final texts = context.texts;

    return Container(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: palette.line, width: 0.5)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            etichetta,
            style: texts.bodyMedium?.copyWith(color: palette.textSecondary),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Text(
              valore,
              textAlign: TextAlign.end,
              style: texts.bodyMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}
