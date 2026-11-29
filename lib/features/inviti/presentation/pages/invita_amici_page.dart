import 'package:crasy/core/constants/app_routes.dart';
import 'package:crasy/core/theme/app_palette.dart';
import 'package:crasy/core/theme/app_radius.dart';
import 'package:crasy/core/theme/app_spacing.dart';
import 'package:crasy/core/utils/app_money.dart';
import 'package:crasy/core/widgets/app_background.dart';
import 'package:crasy/core/widgets/brand_mark.dart';
import 'package:crasy/core/widgets/flame_waiting.dart';
import 'package:crasy/features/challenges/presentation/providers/challenge_providers.dart';
import 'package:crasy/features/inviti/domain/inviti.dart';
import 'package:crasy/features/inviti/presentation/providers/inviti_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

/// **INVITA AMICI**: il codice, quanti ne hai portati, e la promozione.
///
/// ## Cosa si vede, in ordine
///
/// 1. **Il codice**, grande, con i due comandi che servono: copiarlo e
///    mandarlo. WhatsApp e Telegram hanno un tasto loro perche' sono dove la
///    gente manda i link; Instagram e il resto passano dal foglio del
///    telefono, che li conosce tutti.
/// 2. **Quanti si sono iscritti con il tuo codice, e quanti valgono.** Sono due
///    numeri diversi, e va detto perche': un invito vale quando l'amico ha
///    confermato email e telefono e finito l'iscrizione.
/// 3. **La promozione, sempre, con il suo stato scritto in cima**: ATTIVA, NON
///    ATTIVA o POSTI ESAURITI. Chi guarda deve sapere se in questo momento il
///    bonus si puo' prendere davvero, e quanti posti restano dei pochi che ci
///    sono. Sotto la barra degli inviti, la missione, il bonus e le condizioni
///    intere.
///
/// **Il bonus non si scrive come denaro disponibile.** Finche' non c'e', e'
/// "da sbloccare"; quando arriva, e' "accreditato" con accanto che non e'
/// ancora prelevabile. Un numero in un portafoglio che non si puo' toccare,
/// scritto come se si potesse, e' la cosa che fa perdere fiducia per sempre.
class InvitaAmiciPage extends ConsumerStatefulWidget {
  const InvitaAmiciPage({super.key});

  @override
  ConsumerState<InvitaAmiciPage> createState() => _InvitaAmiciPageState();
}

class _InvitaAmiciPageState extends ConsumerState<InvitaAmiciPage> {
  /// Il codice chiesto al server, se il documento non lo aveva ancora.
  String _codiceChiesto = '';
  bool _chiedendo = false;
  String? _guasto;

  /// Le feste gia' mostrate in questa apertura: una volta sola, anche se lo
  /// stato arriva tre volte.
  final _festeggiate = <String>{};

  @override
  void initState() {
    super.initState();
    Future(_chiediIlCodiceSeServe);
  }

  Future<void> _chiediIlCodiceSeServe() async {
    final repository = ref.read(invitiRepositoryProvider);
    final gia = ref.read(statoInvitiProvider).valueOrNull?.codice ?? '';

    if (repository == null || gia.isNotEmpty || _chiedendo) {
      return;
    }

    setState(() {
      _chiedendo = true;
      _guasto = null;
    });

    try {
      final codice = await repository.preparaCodice();

      if (mounted) {
        setState(() => _codiceChiesto = codice);
      }
    } on Object {
      if (mounted) {
        setState(
          () => _guasto =
              'Non riusciamo a preparare il tuo codice. Controlla la '
              'connessione e riprova.',
        );
      }
    } finally {
      if (mounted) {
        setState(() => _chiedendo = false);
      }
    }
  }

  /// **Le due feste**: al quinto invito valido, e quando arriva il bonus. Si
  /// ricordano con lo stesso registro delle rivelazioni dei vincitori, cosi'
  /// non si rivedono riaprendo la schermata.
  Future<void> _festeggiaSeServe(Avanzamento avanzamento) async {
    final userId = ref.read(currentUserIdProvider);
    final registro = ref.read(revealSeenStoreProvider);

    if (userId == null || registro == null) {
      return;
    }

    final festa = avanzamento.bonusArrivato
        ? 'invito_bonus'
        : avanzamento.invitiFatti &&
              avanzamento.fase != FaseDellaPromozione.spenta
        ? 'invito_tutti'
        : null;

    if (festa == null || !_festeggiate.add(festa)) {
      return;
    }

    if (await registro.seen(userId: userId, challengeId: festa)) {
      return;
    }

    await registro.markSeen(userId: userId, challengeId: festa);

    if (!mounted) {
      return;
    }

    final promozione =
        ref.read(promozioneInvitiProvider).valueOrNull ?? Promozione.spenta;

    await _mostraLaFesta(
      context,
      sbloccato: festa == 'invito_bonus',
      bonusCents:
          ref.read(statoInvitiProvider).valueOrNull?.bonus?.cents ??
          promozione.bonusCents,
      richiesti: avanzamento.richiesti,
    );
  }

  void _copia(String codice) {
    Clipboard.setData(ClipboardData(text: codice));
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text('Codice copiato.'),
          duration: Duration(seconds: 2),
        ),
      );
  }

  Future<void> _condividi(String codice) async {
    final box = context.findRenderObject() as RenderBox?;

    await SharePlus.instance.share(
      ShareParams(
        text: messaggioDiInvito(codice),
        subject: 'Entra su CRASY',
        sharePositionOrigin: box == null
            ? null
            : box.localToGlobal(Offset.zero) & box.size,
      ),
    );
  }

  Future<void> _apri(Uri indirizzo, String codice) async {
    final aperto = await launchUrl(
      indirizzo,
      mode: LaunchMode.externalApplication,
    );

    if (!aperto) {
      await _condividi(codice);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final texts = context.texts;
    final stato = ref.watch(statoInvitiProvider);
    final promozione =
        ref.watch(promozioneInvitiProvider).valueOrNull ?? Promozione.spenta;
    final avanzamento = ref.watch(avanzamentoInvitiProvider);
    final inviti = stato.valueOrNull ?? StatoInviti.vuoto;
    final codice = inviti.codice.isNotEmpty ? inviti.codice : _codiceChiesto;

    ref.listen(avanzamentoInvitiProvider, (_, adesso) {
      if (adesso != null) {
        _festeggiaSeServe(adesso);
      }
    });

    return Scaffold(
      appBar: AppBar(
        leading: const BackButton(),
        title: const Text('Invita amici'),
      ),
      body: AppBackground(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.page,
            AppSpacing.md,
            AppSpacing.page,
            AppSpacing.xxl,
          ),
          children: [
            const DisplayTitle('PORTA DENTRO\nI TUOI AMICI'),
            const SizedBox(height: AppSpacing.xs),
            const HighlightedText(
              'Manda il tuo codice: chi si iscrive con quello entra fra i '
              'tuoi inviti.',
              highlight: 'il tuo codice',
            ),
            const SizedBox(height: AppSpacing.xl),
            _CodiceGrande(
              codice: codice,
              caricando: codice.isEmpty && (_chiedendo || stato.isLoading),
              guasto: codice.isEmpty ? _guasto : null,
              riprova: _chiediIlCodiceSeServe,
              copia: codice.isEmpty ? null : () => _copia(codice),
            ),
            const SizedBox(height: AppSpacing.md),
            if (codice.isNotEmpty) ...[
              _TastoCondividi(
                icona: Icons.ios_share_rounded,
                testo: 'CONDIVIDI IL CODICE',
                principale: true,
                onTap: () => _condividi(codice),
              ),
              const SizedBox(height: AppSpacing.xs),
              Row(
                children: [
                  Expanded(
                    child: _TastoCondividi(
                      icona: Icons.chat_rounded,
                      testo: 'WHATSAPP',
                      onTap: () => _apri(
                        Uri.parse(
                          'https://wa.me/?text='
                          '${Uri.encodeComponent(messaggioDiInvito(codice))}',
                        ),
                        codice,
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(
                    child: _TastoCondividi(
                      icona: Icons.send_rounded,
                      testo: 'TELEGRAM',
                      onTap: () => _apri(
                        Uri.parse(
                          'https://t.me/share/url?url='
                          '${Uri.encodeComponent(linkDiInvito(codice))}'
                          '&text=${Uri.encodeComponent('Entra su CRASY con il mio codice $codice')}',
                        ),
                        codice,
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(
                    child: _TastoCondividi(
                      icona: Icons.camera_alt_rounded,
                      testo: 'INSTAGRAM',
                      // Instagram non accetta un testo da un indirizzo: si passa
                      // dal foglio del telefono, che sa aprirlo in un messaggio.
                      onTap: () => _condividi(codice),
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: AppSpacing.xl),
            _Numeri(invitati: inviti.invitati, validi: inviti.validi),
            const SizedBox(height: AppSpacing.xl),
            if (avanzamento != null)
              _Promozione(
                avanzamento: avanzamento,
                promozione: promozione,
                stato: inviti,
                assegnati: ref.watch(bonusAssegnatiProvider).valueOrNull ?? 0,
              ),
            const SizedBox(height: AppSpacing.xl),
            Text(
              'Chi ti ha invitato lo sa solo CRASY: serve a contare gli '
              'inviti, e non si vede sul profilo di nessuno.',
              style: texts.bodySmall?.copyWith(color: palette.textFaint),
            ),
          ],
        ),
      ),
    );
  }
}

/// Il codice, grande e spaziato, con il tasto per copiarlo.
class _CodiceGrande extends StatelessWidget {
  const _CodiceGrande({
    required this.codice,
    required this.caricando,
    required this.guasto,
    required this.riprova,
    required this.copia,
  });

  final String codice;
  final bool caricando;
  final String? guasto;
  final VoidCallback riprova;
  final VoidCallback? copia;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final texts = context.texts;

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.lg,
      ),
      decoration: BoxDecoration(
        border: Border.all(color: palette.line),
        borderRadius: BorderRadius.circular(AppRadius.lg),
      ),
      child: Column(
        children: [
          Text(
            'IL TUO CODICE',
            style: texts.labelSmall?.copyWith(color: palette.accent),
          ),
          const SizedBox(height: AppSpacing.sm),
          if (caricando)
            const SizedBox(height: 48, child: Center(child: FiammaCheGira()))
          else if (guasto != null)
            Column(
              children: [
                Text(
                  guasto!,
                  textAlign: TextAlign.center,
                  style: texts.bodySmall?.copyWith(
                    color: palette.textSecondary,
                  ),
                ),
                TextButton(onPressed: riprova, child: const Text('RIPROVA')),
              ],
            )
          else
            GestureDetector(
              onTap: copia,
              behavior: HitTestBehavior.opaque,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  codice.isEmpty ? '······' : codice.split('').join(' '),
                  style: texts.displayMedium?.copyWith(
                    fontWeight: FontWeight.w900,
                    letterSpacing: 4,
                    color: palette.textPrimary,
                  ),
                ),
              ),
            ),
          const SizedBox(height: AppSpacing.sm),
          TextButton.icon(
            onPressed: copia,
            icon: Icon(Icons.copy_rounded, size: 16, color: palette.accent),
            label: Text(
              'COPIA',
              style: texts.labelSmall?.copyWith(
                color: palette.accent,
                letterSpacing: 1.2,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TastoCondividi extends StatelessWidget {
  const _TastoCondividi({
    required this.icona,
    required this.testo,
    required this.onTap,
    this.principale = false,
  });

  final IconData icona;
  final String testo;
  final VoidCallback onTap;
  final bool principale;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final colore = principale ? palette.onAccent : palette.textPrimary;

    return Material(
      color: principale ? palette.accentDeep : Colors.transparent,
      borderRadius: BorderRadius.circular(AppRadius.lg),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        child: Container(
          height: principale ? 52 : 46,
          alignment: Alignment.center,
          decoration: principale
              ? null
              : BoxDecoration(
                  border: Border.all(color: palette.line),
                  borderRadius: BorderRadius.circular(AppRadius.lg),
                ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icona, size: 17, color: colore),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  testo,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.texts.labelSmall?.copyWith(
                    color: colore,
                    letterSpacing: 1.1,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// INVITATI e VALIDI, uno accanto all'altro, con la frase che dice la
/// differenza.
class _Numeri extends StatelessWidget {
  const _Numeri({required this.invitati, required this.validi});

  final int invitati;
  final int validi;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final texts = context.texts;

    Widget numero(String etichetta, int quanti) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$quanti',
            style: texts.displaySmall?.copyWith(fontWeight: FontWeight.w900),
          ),
          Text(
            etichetta,
            style: texts.labelSmall?.copyWith(color: palette.textFaint),
          ),
        ],
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            numero('SI SONO ISCRITTI', invitati),
            numero('VALGONO', validi),
          ],
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          'Un invito vale quando il tuo amico ha confermato l’email, '
          'verificato il telefono e finito l’iscrizione.',
          style: texts.bodySmall?.copyWith(color: palette.textSecondary),
        ),
      ],
    );
  }
}

/// **La promozione**: la cifra, la barra, i due passi, le condizioni.
class _Promozione extends StatelessWidget {
  const _Promozione({
    required this.avanzamento,
    required this.promozione,
    required this.stato,
    required this.assegnati,
  });

  final Avanzamento avanzamento;
  final Promozione promozione;
  final StatoInviti stato;

  /// Quanti bonus sono gia' stati dati a tutti.
  final int assegnati;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final texts = context.texts;
    final bonus = stato.bonus;
    final cifra = AppMoney.format(bonus?.cents ?? promozione.bonusCents);
    final sbloccato = bonus != null;
    final statoPromo = statoDellaPromozione(promozione, assegnati);
    final accesa = statoPromo == StatoDellaPromozione.attiva;
    final rimasti = promozione.rimasti(assegnati);

    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: accesa || sbloccato ? palette.accentTint : palette.surfaceMuted,
        borderRadius: BorderRadius.circular(AppRadius.lg),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                'LA PROMOZIONE',
                style: texts.labelSmall?.copyWith(
                  color: accesa ? palette.accent : palette.textSecondary,
                ),
              ),
              const Spacer(),
              // **Lo stato, in una pastiglia.** Rossa e piena quando si puo'
              // prendere davvero; grigia quando no. E' la prima cosa da sapere
              // prima di mettersi a invitare.
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.sm,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: accesa ? palette.accent : palette.background,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: accesa ? palette.accent : palette.line,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        color: accesa ? palette.onAccent : palette.textFaint,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      statoPromo.label,
                      style: texts.labelSmall?.copyWith(
                        fontSize: 10,
                        letterSpacing: 1.1,
                        fontWeight: FontWeight.w800,
                        color: accesa
                            ? palette.onAccent
                            : palette.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                cifra,
                style: texts.displayMedium?.copyWith(
                  color: palette.accent,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  sbloccato ? 'sbloccati' : 'da sbloccare',
                  style: texts.titleSmall?.copyWith(
                    color: palette.textSecondary,
                  ),
                ),
              ),
            ],
          ),
          // **Pochi posti, e si dice quanti.** E' una promozione per pochi:
          // scriverlo e' onesto, ed e' anche la ragione per muoversi adesso.
          const SizedBox(height: 2),
          Text(
            switch (statoPromo) {
              StatoDellaPromozione.attiva =>
                'Solo per i primi ${promozione.posti} · '
                    '${rimasti == 1 ? 'resta 1 posto' : 'restano $rimasti posti'}',
              StatoDellaPromozione.esaurita =>
                'I ${promozione.posti} posti sono finiti.',
              StatoDellaPromozione.nonAttiva =>
                'In questo momento non è attiva: gli inviti si contano lo '
                    'stesso, il bonus no.',
            },
            style: texts.bodySmall?.copyWith(
              color: accesa ? palette.textPrimary : palette.textSecondary,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          _BarraDegliInviti(avanzamento: avanzamento),
          const SizedBox(height: AppSpacing.md),
          _Passo(
            fatto: avanzamento.invitiFatti,
            titolo: 'Invita ${avanzamento.richiesti} amici',
            sotto: avanzamento.invitiFatti
                ? 'Fatto: ${avanzamento.richiesti} su ${avanzamento.richiesti}.'
                : 'Ne valgono ${avanzamento.inviti} su '
                      '${avanzamento.richiesti}.',
          ),
          _Passo(
            fatto: avanzamento.missioneFatta,
            titolo:
                'Lancia una missione pubblica da almeno '
                '${AppMoney.format(promozione.premioMinimoCents)}',
            sotto: avanzamento.missioneFatta
                ? 'Fatta: «${stato.missione!.titolo}».'
                : 'Conta quando la gara si chiude e il premio arriva a chi '
                      'ha vinto.',
            azione: avanzamento.missioneFatta
                ? null
                : TextButton(
                    onPressed: () => context.push(AppRoutes.create),
                    child: Text(
                      'LANCIA',
                      style: texts.labelSmall?.copyWith(
                        color: palette.accent,
                        letterSpacing: 1.2,
                      ),
                    ),
                  ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            switch (avanzamento.fase) {
              _ when bonus == null && !accesa =>
                'Il bonus si può prendere solo mentre la promozione è attiva.',
              FaseDellaPromozione.sbloccato when bonus != null =>
                'Bonus accreditato: $cifra di credito promozionale, '
                    'registrato nei tuoi movimenti. Non è ancora prelevabile.',
              FaseDellaPromozione.sbloccato =>
                'Hai fatto tutto: il bonus sta arrivando.',
              FaseDellaPromozione.mancaLaMissione =>
                'Gli amici ci sono. Manca solo la missione.',
              FaseDellaPromozione.mancanoGliInviti =>
                'La missione c’è. Mancano '
                    '${avanzamento.richiesti - avanzamento.inviti} amici.',
              _ => 'Due passi, in qualunque ordine.',
            },
            style: texts.bodySmall?.copyWith(
              color: palette.textPrimary,
              fontWeight: FontWeight.w700,
            ),
          ),
          Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              tilePadding: EdgeInsets.zero,
              childrenPadding: const EdgeInsets.only(bottom: AppSpacing.xs),
              title: Text(
                'CONDIZIONI DELLA PROMOZIONE',
                style: texts.labelSmall?.copyWith(
                  color: palette.textSecondary,
                  letterSpacing: 1.1,
                ),
              ),
              children: [
                Text(
                  condizioniDellaPromozione(promozione),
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

/// **Le condizioni intere**, scritte dai numeri della promozione di adesso.
String condizioniDellaPromozione(Promozione p) {
  final bonus = AppMoney.format(p.bonusCents);
  final minimo = AppMoney.format(p.premioMinimoCents);

  return [
    '1. Il bonus è di $bonus, una volta sola per account, e solo per i primi '
        '${p.posti} che completano le due condizioni qui sotto. Finiti i posti '
        'la promozione si chiude.',
    '2. Servono ${p.invitiRichiesti} amici iscritti con il tuo codice. Un '
        'amico conta quando ha confermato l’email, verificato il numero di '
        'telefono e finito l’iscrizione. Un numero di telefono vale per un '
        'invito solo, anche se l’account viene cancellato e rifatto.',
    '3. Serve anche una missione pubblica lanciata da te, con un premio di '
        'almeno $minimo pagato davvero. Conta quando la gara si chiude e il '
        'premio arriva a chi ha vinto: una missione annullata o rimborsata '
        'non conta.',
    '4. Il codice si inserisce mentre ci si iscrive, e poi non si cambia. Non '
        'si può usare il proprio, né quello di un account con la stessa email.',
    '5. Il bonus è un credito promozionale registrato nei tuoi movimenti. Per '
        'ora non è prelevabile e non si somma al portafoglio: ti diremo noi '
        'quando e come si potrà usare.',
    '6. CRASY può sospendere o cambiare la promozione in qualunque momento. '
        'Gli inviti già validi restano tuoi; un account usato per aggirare le '
        'regole perde il bonus.',
  ].join('\n\n');
}

/// La barra degli inviti: un tratto per amico, che si riempie da sinistra.
class _BarraDegliInviti extends StatelessWidget {
  const _BarraDegliInviti({required this.avanzamento});

  final Avanzamento avanzamento;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final texts = context.texts;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              '${avanzamento.inviti}/${avanzamento.richiesti}',
              style: texts.titleMedium?.copyWith(fontWeight: FontWeight.w900),
            ),
            const SizedBox(width: AppSpacing.xs),
            Text(
              'AMICI',
              style: texts.labelSmall?.copyWith(color: palette.textFaint),
            ),
          ],
        ),
        const SizedBox(height: 6),
        TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: avanzamento.frazione),
          duration: const Duration(milliseconds: 900),
          curve: Curves.easeOutCubic,
          builder: (context, t, _) {
            return LayoutBuilder(
              builder: (context, vincoli) {
                const spazio = 4.0;
                final tratti = avanzamento.richiesti.clamp(1, 20);
                final largo =
                    (vincoli.maxWidth - spazio * (tratti - 1)) / tratti;
                final pieni = t * tratti;

                return Row(
                  children: [
                    for (var i = 0; i < tratti; i++) ...[
                      if (i > 0) const SizedBox(width: spazio),
                      Container(
                        width: largo,
                        height: 10,
                        decoration: BoxDecoration(
                          color: palette.background,
                          borderRadius: BorderRadius.circular(5),
                        ),
                        alignment: Alignment.centerLeft,
                        child: FractionallySizedBox(
                          widthFactor: (pieni - i).clamp(0.0, 1.0),
                          child: Container(
                            decoration: BoxDecoration(
                              color: palette.accent,
                              borderRadius: BorderRadius.circular(5),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                );
              },
            );
          },
        ),
      ],
    );
  }
}

class _Passo extends StatelessWidget {
  const _Passo({
    required this.fatto,
    required this.titolo,
    required this.sotto,
    this.azione,
  });

  final bool fatto;
  final String titolo;
  final String sotto;
  final Widget? azione;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final texts = context.texts;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: Row(
        children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 300),
            width: 26,
            height: 26,
            decoration: BoxDecoration(
              color: fatto ? palette.accent : palette.background,
              shape: BoxShape.circle,
              border: Border.all(color: fatto ? palette.accent : palette.line),
            ),
            child: fatto
                ? Icon(Icons.check_rounded, size: 16, color: palette.onAccent)
                : null,
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(titolo, style: texts.titleSmall),
                Text(
                  sotto,
                  style: texts.bodySmall?.copyWith(
                    color: palette.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          ?azione,
        ],
      ),
    );
  }
}

/// **La festa**: al quinto amico ("manca solo la missione") e allo sblocco del
/// bonus. Si chiude con un tocco ovunque.
Future<void> _mostraLaFesta(
  BuildContext context, {
  required bool sbloccato,
  required int bonusCents,
  required int richiesti,
}) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Chiudi',
    barrierColor: Colors.black54,
    transitionDuration: const Duration(milliseconds: 450),
    pageBuilder: (contesto, _, _) => _Festa(
      sbloccato: sbloccato,
      bonusCents: bonusCents,
      richiesti: richiesti,
    ),
    transitionBuilder: (contesto, animazione, _, figlio) {
      final curva = CurvedAnimation(
        parent: animazione,
        curve: Curves.elasticOut,
        reverseCurve: Curves.easeIn,
      );

      return FadeTransition(
        opacity: animazione,
        child: ScaleTransition(scale: curva, child: figlio),
      );
    },
  );
}

class _Festa extends StatelessWidget {
  const _Festa({
    required this.sbloccato,
    required this.bonusCents,
    required this.richiesti,
  });

  final bool sbloccato;
  final int bonusCents;
  final int richiesti;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final texts = context.texts;

    return Center(
      child: Material(
        color: palette.background,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.xl,
            AppSpacing.xl,
            AppSpacing.xl,
            AppSpacing.md,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                sbloccato ? 'BONUS SBLOCCATO' : '$richiesti/$richiesti AMICI',
                style: texts.labelSmall?.copyWith(color: palette.accent),
              ),
              const SizedBox(height: AppSpacing.md),
              TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: 1),
                duration: const Duration(milliseconds: 1100),
                curve: Curves.easeOutBack,
                builder: (context, t, figlio) => Transform.rotate(
                  angle: (1 - t) * (sbloccato ? -1.2 : -0.6),
                  child: Transform.scale(scale: 0.5 + 0.5 * t, child: figlio),
                ),
                child: Container(
                  width: 124,
                  height: 124,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: palette.accent,
                    shape: BoxShape.circle,
                  ),
                  child: sbloccato
                      ? FittedBox(
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Text(
                              AppMoney.format(bonusCents),
                              style: texts.displaySmall?.copyWith(
                                color: palette.onAccent,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                        )
                      : Icon(
                          Icons.group_add_rounded,
                          size: 56,
                          color: palette.onAccent,
                        ),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              Text(
                sbloccato ? 'Ce l’hai fatta.' : 'Gli amici ci sono.',
                style: texts.displaySmall,
              ),
              const SizedBox(height: AppSpacing.xxs),
              Text(
                sbloccato
                    ? 'Il bonus è registrato nei tuoi movimenti. Ti diremo noi '
                          'quando si potrà usare.'
                    : 'Manca solo la missione: lanciane una pubblica con un '
                          'premio.',
                textAlign: TextAlign.center,
                style: texts.bodyMedium?.copyWith(color: palette.textSecondary),
              ),
              const SizedBox(height: AppSpacing.md),
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(
                  'CHIUDI',
                  style: texts.labelLarge?.copyWith(color: palette.accent),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
