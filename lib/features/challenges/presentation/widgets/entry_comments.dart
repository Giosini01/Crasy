import 'package:crasy/core/constants/app_routes.dart';
import 'package:crasy/core/theme/app_palette.dart';
import 'package:crasy/core/theme/app_spacing.dart';
import 'package:crasy/core/utils/app_date_utils.dart';
import 'package:crasy/core/widgets/flame_waiting.dart';
import 'package:crasy/features/challenges/domain/entities/challenge_entry.dart';
import 'package:crasy/features/challenges/domain/entities/entry_comment.dart';
import 'package:crasy/features/challenges/domain/menzioni.dart';
import 'package:crasy/features/challenges/presentation/controllers/comment_controller.dart';
import 'package:crasy/features/challenges/presentation/providers/challenge_providers.dart';
import 'package:crasy/features/friends/domain/entities/friendship.dart';
import 'package:crasy/features/friends/presentation/providers/friends_providers.dart';
import 'package:crasy/features/friends/presentation/widgets/friend_avatar.dart';
import 'package:crasy/features/friends/presentation/widgets/verified_tick.dart';
import 'package:crasy/features/moderation/domain/report_reason.dart';
import 'package:crasy/features/moderation/presentation/providers/moderation_providers.dart';
import 'package:crasy/features/moderation/presentation/widgets/report_sheet.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// Le persone da proporre dopo la chiocciola: i tuoi amici subito, chi segui
/// subito dopo, le altre persone dalla seconda lettera. Vedi `menzioni.dart`.
///
/// Sta qui e non fra i provider della ricerca perche' e' un'altra cosa: quella
/// cerca **per andare** su un profilo, questa cerca **per nominare** dentro una
/// riga che si sta scrivendo.
final _tagSuggestionsProvider = FutureProvider.autoDispose
    .family<
      ({
        List<Menzionabile> amici,
        List<Menzionabile> seguiti,
        List<Menzionabile> altri,
      }),
      String
    >((ref, prefisso) async {
      final io = ref.watch(currentUserIdProvider);
      final bloccati = ref.watch(blockedNowProvider);
      final amici = amiciDaProporre(
        amici: [
          for (final amico
              in ref.watch(myFriendsProvider).valueOrNull ?? const <Friend>[])
            (userId: amico.userId, username: amico.username),
        ],
        prefisso: prefisso,
        io: io,
        bloccati: bloccati,
      );
      final seguiti = altriDaProporre(
        trovati: amiciDaProporre(
          amici: [
            for (final seguito
                in ref.watch(myFollowingProvider).valueOrNull ??
                    const <Friend>[])
              (userId: seguito.userId, username: seguito.username),
          ],
          prefisso: prefisso,
          io: io,
          bloccati: bloccati,
        ).map((m) => (userId: m.userId, username: m.username)),
        amici: amici,
        io: io,
        bloccati: bloccati,
      );

      final repository = ref.watch(friendsRepositoryProvider);

      if (prefisso.length < lettereFuoriDagliAmici || repository == null) {
        return (amici: amici, seguiti: seguiti, altri: const <Menzionabile>[]);
      }

      final trovati = await repository.searchProfiles(prefisso, limit: 6);

      return (
        amici: amici,
        seguiti: seguiti,
        altri: altriDaProporre(
          trovati: [
            for (final profilo in trovati)
              (userId: profilo.id, username: profilo.username),
          ],
          amici: [...amici, ...seguiti],
          io: io,
          bloccati: bloccati,
        ),
      );
    });

/// Apre i commenti sotto una foto.
///
/// **Si aprono solo mentre la gara e' aperta.** Chi chiama lo sa gia' e non
/// mostra nemmeno il comando: qui non si ricontrolla, perche' una gara che si
/// chiude con il foglio gia' aperto non deve farlo sparire in faccia a chi sta
/// scrivendo. A rifiutare il commento fuori tempo ci pensano le regole.
Future<void> showEntryComments(
  BuildContext context, {
  required ChallengeEntry entry,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (sheetContext) => _CommentsSheet(entry: entry),
  );
}

class _CommentsSheet extends ConsumerStatefulWidget {
  const _CommentsSheet({required this.entry});

  final ChallengeEntry entry;

  @override
  ConsumerState<_CommentsSheet> createState() => _CommentsSheetState();
}

class _CommentsSheetState extends ConsumerState<_CommentsSheet> {
  final _testo = TextEditingController();
  final _fuoco = FocusNode();

  /// Chi e' stato scelto dai suggerimenti, per nome.
  ///
  /// Serve al momento dell'invio: per portare al profilo di qualcuno serve il
  /// suo identificativo, e ricavarlo dal nome vorrebbe dire una ricerca in piu'
  /// per ogni `@` scritto. Qui c'e' gia', perche' l'ha portato il suggerimento
  /// nel momento in cui e' stato toccato.
  final _nominati = <String, String>{};

  bool _mandando = false;
  String? _errore;

  @override
  void dispose() {
    _testo.dispose();
    _fuoco.dispose();
    super.dispose();
  }

  /// Dov'e' il cursore, se c'e' ed e' un punto e non una selezione.
  ///
  /// Nullo anche quando cadrebbe **fuori dal testo**. Non dovrebbe succedere e
  /// ogni tanto succede — il testo e la selezione si aggiornano in due momenti
  /// diversi — e in quell'istante un `substring` fa saltare l'app in mano a chi
  /// sta scrivendo, che e' il momento peggiore possibile.
  int? get _cursore {
    final selezione = _testo.selection;

    if (!selezione.isValid || !selezione.isCollapsed) {
      return null;
    }

    final offset = selezione.baseOffset;

    if (offset < 0 || offset > _testo.text.length) {
      return null;
    }

    return offset;
  }

  /// La parola che si sta scrivendo, se comincia per `@`.
  ///
  /// Si guarda **davanti al cursore**, non in fondo alla riga: si puo' tornare
  /// indietro a correggere un nome scritto male, e in quel caso i suggerimenti
  /// devono riguardare quello, non l'ultima parola del commento.
  String? get _tagInCorso {
    final cursore = _cursore;

    if (cursore == null) {
      return null;
    }

    final prima = _testo.text.substring(0, cursore);
    final chiocciola = prima.lastIndexOf('@');

    if (chiocciola < 0) {
      return null;
    }

    final parola = prima.substring(chiocciola + 1);

    // Uno spazio chiude il nome: da li' in poi si sta scrivendo altro.
    if (parola.contains(' ') || parola.contains('\n')) {
      return null;
    }

    return parola.toLowerCase();
  }

  void _scegli(Menzionabile profilo) {
    final posizione = _cursore;

    if (posizione == null) {
      return;
    }

    final prima = _testo.text.substring(0, posizione);
    final chiocciola = prima.lastIndexOf('@');

    if (chiocciola < 0) {
      return;
    }

    final dopo = _testo.text.substring(posizione);
    final nuovo = '${prima.substring(0, chiocciola)}@${profilo.username} $dopo';
    final cursore = chiocciola + profilo.username.length + 2;

    _nominati[profilo.username] = profilo.userId;

    setState(() {
      _testo.value = TextEditingValue(
        text: nuovo,
        selection: TextSelection.collapsed(offset: cursore),
      );
    });
  }

  Future<void> _manda() async {
    if (_mandando) {
      return;
    }

    setState(() {
      _mandando = true;
      _errore = null;
    });

    final esito = await ref
        .read(commentSenderProvider)
        .send(
          challengeId: widget.entry.challengeId,
          entryId: widget.entry.id,
          text: _testo.text,
          challengeTitle: widget.entry.challengeTitle,
          mentions: [
            for (final voce in _nominati.entries)
              EntryMention(userId: voce.value, username: voce.key),
          ],
        );

    if (!mounted) {
      return;
    }

    setState(() {
      _mandando = false;
      _errore = esito;
    });

    if (esito == null) {
      _testo.clear();
      _nominati.clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final texts = context.texts;
    final letti = ref.watch(
      entryCommentsProvider((
        challengeId: widget.entry.challengeId,
        entryId: widget.entry.id,
      )),
    );
    final commenti = letti.valueOrNull ?? const <EntryComment>[];

    // **Mentre i commenti arrivano, ne' "0" ne' "ancora nessuno".** Prima il
    // foglio si apriva dicendo che non aveva scritto nessuno, e un attimo dopo
    // si riempiva: chi apriva per leggere una risposta si sentiva dire che non
    // c'era. Finche' arrivano, la fiamma al posto dell'elenco e niente numero.
    final caricando = !letti.hasValue && !letti.hasError;

    final tag = _tagInCorso;

    return Padding(
      // La tastiera spinge il foglio invece di coprirlo: senza, si scrive alla
      // cieca sotto i tasti.
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      // **Il foglio e' alto, sempre.** Con pochi commenti era una striscia in
      // fondo allo schermo, e la riga dove si scrive stava attaccata alla
      // tastiera. Tre quarti dello spazio libero: la riga resta in fondo al
      // foglio, sopra la tastiera, e i commenti hanno posto per respirare.
      // Mentre si scrive lo spazio sopra la tastiera e' poco, e il foglio se
      // lo prende quasi tutto.
      child: FractionallySizedBox(
        heightFactor: MediaQuery.viewInsetsOf(context).bottom > 0 ? 0.95 : 0.75,
        alignment: Alignment.bottomCenter,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: palette.background,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
          ),
          child: Column(
            children: [
              const SizedBox(height: AppSpacing.sm),
              Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: palette.line,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.page,
                ),
                child: Row(
                  children: [
                    Text(
                      'COMMENTI',
                      style: texts.labelSmall?.copyWith(
                        color: palette.textFaint,
                      ),
                    ),
                    const Spacer(),
                    if (!caricando)
                      Text(
                        '${commenti.length}',
                        style: texts.labelSmall?.copyWith(
                          color: palette.textFaint,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              Expanded(
                child: caricando
                    ? const Center(child: FiammaCheGira())
                    : commenti.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.all(AppSpacing.xl),
                        child: Text(
                          // Una lettura che non e' riuscita non e' un foglio
                          // vuoto: "comincia tu" sotto commenti che ci sono
                          // farebbe scrivere al buio.
                          letti.hasError
                              ? 'Non riusciamo a leggere i commenti. Riprova '
                                    'fra poco.'
                              : 'Ancora nessuno. Comincia tu: con la '
                                    'chiocciola nomini chi vuoi, e gli arriva '
                                    'la notizia.',
                          textAlign: TextAlign.center,
                          style: texts.bodyMedium?.copyWith(
                            color: palette.textSecondary,
                          ),
                        ),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.page,
                        ),
                        itemCount: commenti.length,
                        itemBuilder: (context, index) =>
                            _CommentRow(comment: commenti[index]),
                      ),
              ),
              if (tag != null) _Suggerimenti(prefisso: tag, onPick: _scegli),
              if (_errore != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.page,
                    0,
                    AppSpacing.page,
                    AppSpacing.xs,
                  ),
                  child: Text(
                    _errore!,
                    style: texts.bodySmall?.copyWith(color: palette.accent),
                  ),
                ),
              Padding(
                padding: EdgeInsets.fromLTRB(
                  AppSpacing.page,
                  AppSpacing.xs,
                  AppSpacing.page,
                  // Lo spazio della lineetta di casa, a tastiera chiusa: senza,
                  // la riga dove si scrive ci finiva sotto.
                  AppSpacing.md + MediaQuery.paddingOf(context).bottom,
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _testo,
                        focusNode: _fuoco,
                        maxLength: EntryComment.maxLength,
                        maxLines: 3,
                        minLines: 1,
                        textInputAction: TextInputAction.done,
                        // Ogni tasto ridisegna: e' quello che fa comparire e
                        // sparire i suggerimenti mentre si scrive un nome.
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(
                          hintText: 'Scrivi un commento, @ per nominare',
                          counterText: '',
                        ),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    IconButton(
                      onPressed: _mandando ? null : _manda,
                      // **Mentre parte, la fiamma al posto della freccia.** Il
                      // tasto spento e basta non diceva niente: si ritoccava,
                      // convinti di non aver premuto.
                      icon: _mandando
                          ? const FiammaCheGira(misura: 24)
                          : Icon(Icons.send_rounded, color: palette.accent),
                      tooltip: 'Manda',
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// **La tendina dei nomi, sopra la riga dove si scrive.**
///
/// Prima era una fila di pastiglie grigie con dentro solo `@nome`, e compariva
/// dalla seconda lettera. Adesso si apre con la chiocciola: una tendina vera,
/// con la faccia di ognuno, il nome con la parte gia' scritta in grassetto, e
/// tre gruppi con il loro titolo — amici, chi segui, altre persone — perche'
/// chi nomina cerca prima la gente che conosce.
///
/// **Alta al massimo quattro righe e mezza.** La mezza riga che resta fuori
/// dice che si puo' scorrere; e i commenti sopra devono restare visibili,
/// perche' spesso si nomina qualcuno per rispondere a quello che ha scritto.
class _Suggerimenti extends ConsumerWidget {
  const _Suggerimenti({required this.prefisso, required this.onPick});

  final String prefisso;
  final void Function(Menzionabile profilo) onPick;

  static const double _riga = 52;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final texts = context.texts;
    final letti = ref.watch(_tagSuggestionsProvider(prefisso));
    final gruppi = letti.valueOrNull;

    final sezioni = <(String, List<Menzionabile>)>[
      if (gruppi != null && gruppi.amici.isNotEmpty) ('AMICI', gruppi.amici),
      if (gruppi != null && gruppi.seguiti.isNotEmpty)
        ('CHI SEGUI', gruppi.seguiti),
      if (gruppi != null && gruppi.altri.isNotEmpty)
        ('ALTRE PERSONE', gruppi.altri),
    ];

    final righe = [
      for (final (titolo, persone) in sezioni) ...[
        _TitoloGruppo(titolo, persone.length),
        for (final persona in persone)
          _RigaNome(persona: persona, prefisso: prefisso, onPick: onPick),
      ],
    ];

    final vuota = righe.isEmpty;
    final caricando = letti.isLoading && gruppi == null;

    return AnimatedSize(
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      alignment: Alignment.bottomCenter,
      child: Container(
        margin: const EdgeInsets.fromLTRB(
          AppSpacing.page,
          0,
          AppSpacing.page,
          AppSpacing.xs,
        ),
        decoration: BoxDecoration(
          color: palette.background,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: palette.line),
        ),
        clipBehavior: Clip.antiAlias,
        child: caricando
            ? const SizedBox(
                height: _riga,
                child: Center(child: FiammaCheGira(misura: 20)),
              )
            : vuota
            ? Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.md,
                  vertical: AppSpacing.sm,
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.alternate_email_rounded,
                      size: 18,
                      color: palette.textFaint,
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    Expanded(
                      child: Text(
                        prefisso.isEmpty
                            ? 'Non hai ancora amici da nominare: scrivi il '
                                  'nome di qualcuno.'
                            : prefisso.length < lettereFuoriDagliAmici
                            ? 'Nessun amico comincia così. Continua a '
                                  'scrivere per cercare fra tutti.'
                            : 'Nessuno si chiama così.',
                        style: texts.bodySmall?.copyWith(
                          color: palette.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              )
            : ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: _riga * 4.5),
                child: ListView(
                  shrinkWrap: true,
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  children: righe,
                ),
              ),
      ),
    );
  }
}

/// Il titolo di un gruppo della tendina: piccolo, grigio, con quanti sono.
class _TitoloGruppo extends StatelessWidget {
  const _TitoloGruppo(this.titolo, this.quanti);

  final String titolo;
  final int quanti;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.xs,
        AppSpacing.md,
        2,
      ),
      child: Text(
        '$titolo · $quanti',
        style: context.texts.labelSmall?.copyWith(
          color: palette.textFaint,
          letterSpacing: 1.1,
        ),
      ),
    );
  }
}

/// Una persona nella tendina: la faccia, il nome con la parte scritta in
/// grassetto, la spunta se c'e', e un tocco la mette nel commento.
class _RigaNome extends StatelessWidget {
  const _RigaNome({
    required this.persona,
    required this.prefisso,
    required this.onPick,
  });

  final Menzionabile persona;
  final String prefisso;
  final void Function(Menzionabile profilo) onPick;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final texts = context.texts;
    final nome = persona.username;
    final scritto = prefisso.length.clamp(0, nome.length);
    final base = texts.bodyMedium?.copyWith(color: palette.textPrimary);

    return InkWell(
      onTap: () => onPick(persona),
      child: SizedBox(
        height: _Suggerimenti._riga,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
          child: Row(
            children: [
              FriendAvatar(userId: persona.userId, username: nome, size: 34),
              const SizedBox(width: AppSpacing.sm),
              Flexible(
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: '@${nome.substring(0, scritto)}',
                        style: base?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      TextSpan(
                        text: nome.substring(scritto),
                        style: base?.copyWith(fontWeight: FontWeight.w500),
                      ),
                    ],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 4),
              VerifiedTick(userId: persona.userId, size: 14),
              const Spacer(),
              Icon(
                Icons.north_west_rounded,
                size: 16,
                color: palette.textFaint,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Va al profilo di qualcuno chiudendo prima il foglio dei commenti.
///
/// Il router si prende **prima** della chiusura: dopo il `pop` questo pezzo di
/// albero e' gia' smontato, e cercarci dentro il router e' il modo classico di
/// far esplodere una schermata che sembrava funzionare.
///
/// E il foglio si chiude invece di restare sotto: un profilo aperto sopra i
/// commenti lascerebbe due cose da chiudere per tornare alla foto, e la seconda
/// nessuno se l'aspetta.
void _apriProfilo(BuildContext context, String userId) {
  final router = GoRouter.of(context);

  Navigator.of(context).pop();
  router.push(AppRoutes.userProfileOf(userId));
}

class _CommentRow extends ConsumerWidget {
  const _CommentRow({required this.comment});

  final EntryComment comment;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final texts = context.texts;
    final quando = comment.createdAt;
    // **Anche un commento si segnala.** Il proprio no: si cancella.
    final altrui = comment.userId != ref.watch(currentUserIdProvider);

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              GestureDetector(
                onTap: () => _apriProfilo(context, comment.userId),
                behavior: HitTestBehavior.opaque,
                child: TickedName(
                  userId: comment.userId,
                  text: '@${comment.authorName}',
                  style: texts.titleMedium,
                  shrink: false,
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              if (quando != null)
                Text(
                  AppDateUtils.shortTimeAgo(quando),
                  style: texts.labelSmall?.copyWith(color: palette.textFaint),
                ),
              if (altrui) ...[
                const Spacer(),
                ContentMenuButton(
                  target: ReportTarget(
                    kind: ReportTargetKind.comment,
                    reportedUserId: comment.userId,
                    reportedUsername: comment.authorName,
                    challengeId: comment.challengeId,
                    entryId: comment.entryId,
                    commentId: comment.id,
                    commentText: comment.text,
                  ),
                  color: palette.textFaint,
                  size: 18,
                ),
              ],
            ],
          ),
          const SizedBox(height: AppSpacing.xxs),
          _CommentText(comment: comment),
        ],
      ),
    );
  }
}

/// Il testo di un commento, con i nomi in rosso e cliccabili.
///
/// E' un widget con uno stato perche' i pezzi cliccabili di un testo hanno
/// bisogno di un riconoscitore di tocchi a testa, e quei riconoscitori vanno
/// **buttati via a mano**: lasciati in giro restano attaccati al motore dei
/// gesti per sempre, e una schermata di commenti ne crea uno per ogni nome che
/// scorre sotto il dito.
class _CommentText extends StatefulWidget {
  const _CommentText({required this.comment});

  final EntryComment comment;

  @override
  State<_CommentText> createState() => _CommentTextState();
}

class _CommentTextState extends State<_CommentText> {
  final _riconoscitori = <TapGestureRecognizer>[];
  List<TextSpan> _pezzi = const [];

  /// **I pezzi si costruiscono qui e non dentro `build`.**
  ///
  /// Costruirli a ogni disegno vorrebbe dire buttare via i riconoscitori del
  /// giro precedente mentre uno di loro potrebbe avere un dito appoggiato
  /// sopra: la schermata si ridisegna a ogni commento che arriva, e un
  /// riconoscitore buttato via mentre e' in mezzo a un tocco fa saltare
  /// l'applicazione.
  ///
  /// Qui invece si rifanno solo quando cambia davvero qualcosa. `build` diventa
  /// una riga, e i riconoscitori vivono quanto il testo che rappresentano.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _ricostruisci();
  }

  @override
  void didUpdateWidget(_CommentText oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.comment.id != widget.comment.id ||
        oldWidget.comment.text != widget.comment.text) {
      _ricostruisci();
    }
  }

  @override
  void dispose() {
    _liberaRiconoscitori();
    super.dispose();
  }

  void _liberaRiconoscitori() {
    for (final riconoscitore in _riconoscitori) {
      riconoscitore.dispose();
    }

    _riconoscitori.clear();
  }

  void _ricostruisci() {
    final palette = context.palette;

    _liberaRiconoscitori();

    final pezzi = <TextSpan>[];
    final testo = widget.comment.text;
    final nomi = RegExp(r'@([A-Za-z0-9_.]+)');
    var da = 0;

    for (final trovato in nomi.allMatches(testo)) {
      if (trovato.start > da) {
        pezzi.add(TextSpan(text: testo.substring(da, trovato.start)));
      }

      final nome = trovato.group(1)!;
      final userId = widget.comment.userIdOf(nome);

      if (userId == null) {
        // Una chiocciola scritta a mano, senza scegliere nessuno dai
        // suggerimenti: non porta da nessuna parte, quindi resta testo. Meglio
        // di un collegamento che non apre niente.
        pezzi.add(TextSpan(text: trovato.group(0)));
      } else {
        final riconoscitore = TapGestureRecognizer()
          ..onTap = () => _apriProfilo(context, userId);

        _riconoscitori.add(riconoscitore);

        pezzi.add(
          TextSpan(
            text: trovato.group(0),
            style: TextStyle(color: palette.accent),
            recognizer: riconoscitore,
          ),
        );
      }

      da = trovato.end;
    }

    if (da < testo.length) {
      pezzi.add(TextSpan(text: testo.substring(da)));
    }

    _pezzi = pezzi;
  }

  @override
  Widget build(BuildContext context) {
    return Text.rich(
      TextSpan(children: _pezzi),
      style: context.texts.bodyMedium,
    );
  }
}
