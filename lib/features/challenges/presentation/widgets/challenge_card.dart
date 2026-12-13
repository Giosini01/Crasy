import 'package:crasy/core/constants/app_routes.dart';
import 'package:crasy/core/theme/app_palette.dart';
import 'package:crasy/core/theme/app_spacing.dart';
import 'package:crasy/core/theme/seasons/season_skin.dart';
import 'package:crasy/core/widgets/countdown_text.dart';
import 'package:crasy/core/widgets/crasy_button.dart';
import 'package:crasy/core/widgets/media_frame.dart';
import 'package:crasy/core/widgets/media_gestures.dart';
import 'package:crasy/features/challenges/domain/entities/challenge.dart';
import 'package:crasy/features/challenges/domain/entities/challenge_entry.dart';
import 'package:crasy/features/challenges/presentation/providers/challenge_providers.dart';
import 'package:crasy/features/challenges/presentation/widgets/archive_badge.dart';
import 'package:crasy/features/challenges/presentation/widgets/fire_tap.dart';
import 'package:crasy/features/friends/presentation/widgets/friend_avatar.dart';
import 'package:crasy/features/friends/presentation/widgets/verified_tick.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// Una challenge nella home.
///
/// La gerarchia e' tutto qui dentro, e l'ordine non e' casuale: **premio,
/// titolo, consegna, tempo, comando** — poi la vetrina. E' l'ordine in cui uno
/// decide se la cosa lo riguarda: quanto si vince, cosa bisogna fare, quanto
/// tempo resta, come si entra. Solo dopo aver deciso viene voglia di vedere
/// cosa hanno combinato gli altri.
///
/// Non e' una scheda: non c'e' un riquadro, non c'e' un'ombra, non c'e' un
/// fondo diverso. E' un blocco di pagina, e a separarlo dal successivo e' solo
/// dello spazio bianco.
class ChallengeCard extends ConsumerWidget {
  const ChallengeCard({
    required this.challenge,
    required this.onOpen,
    required this.onParticipate,
    super.key,
  });

  final Challenge challenge;
  final VoidCallback onOpen;
  final VoidCallback onParticipate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final texts = context.texts;
    final myEntry = ref.watch(myEntryForChallengeProvider(challenge.id));
    // Il valore, non l'attesa: finche' la foto in vetrina non e' arrivata la
    // scheda si mostra senza — come faceva prima — e la foto compare quando
    // c'e'.
    final leader = ref
        .watch(challengeTopEntryProvider(challenge.id))
        .valueOrNull;
    // Anche le mie anonime: negli elenchi arrivano con l'autore vuoto, e la
    // scheda le riconosce dal mio foglio a parte. Vedi `lanciataDaMe`.
    final isMine = lanciataDaMe(
      challenge,
      ref.watch(currentUserIdProvider),
      ref.watch(mieAnonimeIdsProvider).valueOrNull ?? const <String>{},
    );

    // Chi l'ha lanciata vede la riga "l'hai lanciata tu" al posto del tasto
    // dove non puo' partecipare: dove c'e' un premio in soldi, e fra amici.
    // Vedi `Challenge.apertaAlCreatore`.
    final miaEChiusaAMe = isMine && !challenge.apertaAlCreatore;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        GestureDetector(
          onTap: onOpen,
          behavior: HitTestBehavior.opaque,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Di stagione, un segno nell'angolo libero accanto al premio:
              // una ragnatela, una zucca, dei pipistrelli — o niente.
              context.stagione.decoraMissione(
                seme: challenge.id,
                angoloLibero: !challenge.source.isArchive,
                Row(
                  children: [
                    // Il premio in rosso, ed e' la cosa piu' grande della
                    // schermata. Se non lo fosse, questa sarebbe un'app di foto
                    // qualunque.
                    // **Si rimpicciolisce invece di andare a capo.**
                    //
                    // "GRATIS" e' sei caratteri dove un premio ne ha due o tre:
                    // dove ci sta "5 EUR" non ci sta la parola, e su Android —
                    // caratteri piu' larghi, schermi piu' stretti — finiva
                    // spezzata su due righe, con "GRA" sopra e "TIS" sotto.
                    //
                    // `BoxFit.scaleDown` non tocca niente finche' la riga ci
                    // sta: le cifre restano grandi come sono sempre state, e
                    // solo la parola lunga scende quel tanto che basta. Il
                    // premio resta la cosa piu' grande della schermata, che e'
                    // il punto di tutta questa riga.
                    Expanded(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        // Di stagione il premio si veste (a Natale, un
                        // cartellino da regalo); fuori stagione e' questo.
                        child:
                            context.stagione.vestiPremio(
                              challenge.prizeLabel,
                              stile: texts.displayLarge,
                            ) ??
                            Text(
                              challenge.prizeLabel,
                              maxLines: 1,
                              softWrap: false,
                              style: texts.displayLarge?.copyWith(
                                color: palette.accent,
                              ),
                            ),
                      ),
                    ),
                    // **Qui c'era GLOBAL, in grigio, su quasi ogni gara.**
                    //
                    // Una parola che compariva sempre uguale su tutto, e che non
                    // cambiava niente a chi la leggeva: le gare sono quasi tutte
                    // globali, quindi non distingueva una scheda dall'altra —
                    // occupava un angolo e basta. Una scritta che c'e' sempre
                    // smette di essere un'informazione.
                    //
                    // Al suo posto c'e' l'unica cosa che in quell'angolo cambia
                    // davvero cosa si deve fare: **ARCHIVIO**, quando la gara
                    // chiede una cosa che uno ha gia'. Sulle istantanee non c'e'
                    // niente, ed e' voluto — marcare la norma la annacqua.
                    if (challenge.source.isArchive) ...[
                      const SizedBox(width: AppSpacing.sm),
                      Padding(
                        padding: const EdgeInsets.only(top: AppSpacing.xs),
                        child: ArchiveBadge(
                          challenge: challenge,
                          compact: true,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              Text(challenge.title.toUpperCase(), style: texts.displayMedium),
              if (challenge.brief.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.xs),
                // La consegna, non un riassunto: due righe bastano a dire cosa
                // bisogna fare, e chi ne vuole di piu' apre la challenge.
                Text(
                  challenge.brief,
                  style: texts.bodyMedium,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
              const SizedBox(height: AppSpacing.md),
              ChallengeMetaRow(challenge: challenge),
              if (challenge.hasCreator || challenge.anonimo) ...[
                const SizedBox(height: AppSpacing.xs),
                ChallengeAuthor(challenge: challenge),
              ],
            ],
          ),
        ),
        if (leader != null) ...[
          const SizedBox(height: AppSpacing.lg),
          ChallengeShowcase(
            entry: leader,
            challenge: challenge,
            onOpen: onOpen,
          ),
        ],
        // Il comando chiude il blocco, sempre. Dopo aver visto cosa sta
        // vincendo si sa cosa bisogna battere, ed e' quello il momento in cui
        // uno decide se partecipare — non prima.
        const SizedBox(height: AppSpacing.md),
        if (miaEChiusaAMe)
          OwnChallengeNote(daCrasy: challenge.paidByCrasy)
        else if (myEntry != null)
          const AlreadyJoinedNote()
        // **Al completo il bottone non c'e' piu'.** Lasciarlo e farlo rifiutare
        // dopo lo scatto vorrebbe dire far spendere l'unico scatto per sentirsi
        // dire di no.
        else if (challenge.isFull)
          Row(
            children: [
              Icon(
                Icons.lock_outline_rounded,
                size: 16,
                color: palette.textFaint,
              ),
              const SizedBox(width: AppSpacing.xs),
              Flexible(
                child: Text(
                  'Posti finiti. Questa gara è al completo.',
                  style: texts.labelMedium?.copyWith(color: palette.textFaint),
                ),
              ),
            ],
          )
        else
          // Di stagione, qualche "Partecipa" si trova una ragnatela o una zucca
          // nell'angolo — uno su tre, sempre gli stessi, perche' lo decide
          // l'identificativo della gara e non il caso: con il caso il segno
          // salterebbe da una card all'altra a ogni scorrimento dell'elenco.
          context.stagione.decoraTasto(
            CrasyButton(label: 'Partecipa', onPressed: onParticipate),
            seme: challenge.id,
          ),
      ],
    );
  }
}

/// La vetrina: la foto in testa alla challenge.
///
/// Una sola, la piu' votata, grande. E' la risposta alla domanda che uno si fa
/// leggendo la consegna — *cosa ci si e' inventato la gente?* — e insieme il
/// metro con cui misurarsi: per vincere bisogna fare meglio di questa.
///
/// Toccandola si entra nella challenge, dove ci sono tutte le altre. Il numero
/// di fiamme sta sopra la foto e non sotto: e' l'unica cosa che va letta
/// insieme all'immagine, non dopo.
class ChallengeShowcase extends StatelessWidget {
  const ChallengeShowcase({
    required this.entry,
    required this.challenge,
    required this.onOpen,
    super.key,
  });

  final ChallengeEntry entry;

  /// La gara a cui appartiene: serve a sapere **se e' ancora in corso**, e a
  /// gara in corso qui non si dice chi sta vincendo.
  final Challenge challenge;

  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final texts = context.texts;

    return MediaTap(
      onTap: onOpen,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // **A gara aperta qui non c'e' nessuna classifica.**
          //
          // Diceva "IN TESTA" con accanto il numero delle fiamme, e con i voti
          // nascosti quella riga sarebbe la classifica scritta in un altro modo:
          // basta guardare la copertina di ogni gara per sapere chi sta
          // vincendo. Al suo posto c'e' **l'ultima arrivata** e quanti sono in
          // gara — due informazioni che invogliano a entrare senza dire a
          // nessuno come sta andando.
          //
          // Finita la gara si torna a dire tutto: chi ha vinto, con quante.
          Row(
            children: [
              if (challenge.isOver)
                Text(
                  'HA VINTO',
                  style: texts.labelSmall?.copyWith(color: palette.accent),
                )
              else
                // **Lampeggia, piano.** Scritta ferma e grigia sembrava una
                // didascalia qualunque; accesa e spenta con calma dice che e'
                // appena arrivata, e che la gara e' viva.
                _Lampeggio(
                  child: Text(
                    'ULTIMA ARRIVATA',
                    style: texts.labelSmall?.copyWith(color: palette.accent),
                  ),
                ),
              const Spacer(),
              if (challenge.isOver) ...[
                Icon(
                  Icons.local_fire_department,
                  size: 16,
                  color: palette.accent,
                ),
                const SizedBox(width: 2),
                Text(
                  '${entry.votes}',
                  style: texts.labelMedium?.copyWith(color: palette.accent),
                ),
              ] else
                Text(
                  challenge.crowdLabel,
                  style: texts.labelSmall?.copyWith(color: palette.textFaint),
                ),
            ],
          ),
          // **Quattro punti sopra e sotto, non otto.** Il conto delle fiamme
          // e il nome di chi sta vincendo appartengono a quella foto: staccati
          // di otto punti diventavano due righe che galleggiano, una troppo in
          // alto e una troppo in basso. Vicini si leggono come le due
          // didascalie della stessa immagine.
          const SizedBox(height: AppSpacing.xxs),
          // **Sulla foto vale la fiamma, come ovunque.** Il resto della scheda
          // apre la challenge; qui sopra no: un tocco apre lo stesso, ma due
          // accendono la fiamma. Prima questo pezzo non ascoltava il doppio
          // tocco affatto, e due tocchi rapidi sulla foto in testa aprivano la
          // gara due volte di fila.
          FireTap(
            entry: entry,
            onTap: onOpen,
            // **Nove decimi, e ci restiamo.**
            //
            // Si e' provato a schiacciarla a sedici decimi per far entrare due
            // gare nella stessa schermata. Non funziona: il resto della scheda
            // — premio, titolo, consegna, comando — pesa da solo mezzo
            // telefono, quindi la seconda gara non entrava lo stesso, e in
            // cambio la foto diventava una striscia. **La foto e' il
            // contenuto**, ed e' l'ultima cosa da sacrificare per far entrare
            // altra interfaccia.
            child: MediaFrame(
              // A tutta larghezza: l'originale. Vedi `EntryTile`.
              url: entry.mediaUrl,
              anteprima: entry.thumbUrl,
              video: entry.isVideo,
              // La cornice scelta nell'editor: la foto e' intera.
              ritaglio: entry.ritaglio,
              // **Quattro quinti, il formato dello scatto.** A 0,9 si perdeva
              // un decimo della foto, sopra e sotto.
              aspectRatio: 4 / 5,
              caption: entry.authorName,
            ),
          ),
          const SizedBox(height: AppSpacing.xxs),
          Row(
            children: [
              Expanded(
                child: TickedName(
                  userId: entry.userId,
                  text: '@${entry.authorName}',
                  style: texts.labelMedium,
                  tickSize: 12,
                ),
              ),
              Text(
                'VEDI TUTTE',
                style: texts.labelSmall?.copyWith(color: palette.textPrimary),
              ),
              const SizedBox(width: 2),
              Icon(
                Icons.arrow_forward_rounded,
                size: 14,
                color: palette.textPrimary,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Chi ha lanciato la challenge.
///
/// Con dei soldi in palio, **chi li mette e' un'informazione**, non un dettaglio
/// di cortesia: cambia la fiducia con cui uno decide di partecipare. Le
/// challenge di CRASY portano il nome di CRASY, quelle di una persona il suo.
///
/// C'e' solo l'iniziale e non la foto: la riga sta dentro un elenco lungo, e
/// leggere una foto profilo per ogni challenge sarebbe un costo pagato ogni
/// volta per un dettaglio che non cambia la decisione di partecipare.
///
/// Il nome si tocca e porta al profilo di chi ha lanciato la challenge — chi
/// mette in palio dei soldi e' proprio la persona su cui uno vuole poter dare
/// un'occhiata prima di uscire di casa a fare una cosa folle.
class ChallengeAuthor extends StatelessWidget {
  const ChallengeAuthor({required this.challenge, super.key});

  final Challenge challenge;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final texts = context.texts;
    final official = challenge.createdByUserId.isEmpty;

    // **In anonimo: una maschera, e nessun profilo da aprire.** Il tocco che
    // porta da chi l'ha lanciata e' proprio quello che la maschera deve
    // impedire.
    if (challenge.anonimo) {
      return Row(
        children: [
          Container(
            width: 20,
            height: 20,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: palette.accentTint,
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.theater_comedy_rounded,
              size: 12,
              color: palette.accent,
            ),
          ),
          const SizedBox(width: AppSpacing.xs),
          Flexible(
            child: Text(
              'Lanciata in anonimo',
              style: texts.labelMedium,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      );
    }

    return GestureDetector(
      onTap: official
          ? null
          : () => context.push(
              AppRoutes.userProfileOf(challenge.createdByUserId),
            ),
      behavior: HitTestBehavior.opaque,
      child: _row(context, palette, texts, official: official),
    );
  }

  Widget _row(
    BuildContext context,
    AppPalette palette,
    TextTheme texts, {
    required bool official,
  }) {
    return Row(
      children: [
        // **CRASY ha una faccia come tutti gli altri.**
        //
        // Le sfide del giorno sono sue, e una gara senza volto sembra arrivata
        // da un ufficio. Con la sua fotografia — l'icona dell'app — la sfida
        // del giorno diventa una cosa che qualcuno ti ha chiesto di fare, che
        // e' la stessa promessa delle altre gare.
        //
        // **E anche chi lancia ha la sua faccia, non un'iniziale.** Prima
        // c'era una lettera in un cerchio grigio: "Lanciata da @giosyni" con
        // sopra una G, quando la foto profilo c'era. La faccia e' la cosa che
        // fa riconoscere chi ti sta sfidando prima ancora del nome.
        if (official)
          Container(
            width: 20,
            height: 20,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: palette.accentTint,
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.local_fire_department,
              size: 12,
              color: palette.accent,
            ),
          )
        else
          FriendAvatar(
            userId: challenge.createdByUserId,
            username: challenge.createdByUsername,
            size: 20,
          ),
        const SizedBox(width: AppSpacing.xs),
        Flexible(
          child: Text(
            'Lanciata da @${challenge.createdByUsername}',
            style: texts.labelMedium,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        // **Le missioni dei verificati si riconoscono.** La spunta accanto a
        // chi l'ha lanciata: e' la cosa che fa scegliere questa gara fra
        // dieci.
        if (!challenge.byCrasy && !official) ...[
          const SizedBox(width: 4),
          VerifiedTick(userId: challenge.createdByUserId, size: 14),
        ],
        // **La V rossa accanto al nome, anche qui.**
        //
        // E' il posto in cui serve di piu': su una gara, chi l'ha lanciata e'
        // la sola cosa che dice se fidarsi. Una sfida del giorno e una lanciata
        // da uno sconosciuto arrivano nello stesso riquadro, con la stessa
        // riga sotto — e senza un segno, "lanciata da @crasy" e' una riga che
        // chiunque puo' scriversi prendendosi un nome somigliante.
        if (official || challenge.byCrasy) ...[
          const SizedBox(width: AppSpacing.xxs),
          const VerifiedBadge(size: 14),
        ],
        // **Il premio di CRASY, detto accanto al nome.**
        //
        // Le missioni del fondo escono a nome di una persona vera — e' lei la
        // faccia che si tocca per arrivare al profilo — ma i soldi li mette
        // CRASY. Chi sceglie a quale gara dedicare una delle sue cinque di
        // oggi ha diritto di saperlo prima, non di scoprirlo dopo. Fuori dal
        // `Flexible`: se manca spazio si accorcia il nome, non questa.
        if (challenge.paidByCrasy && !challenge.byCrasy && !official)
          Text(
            ' · premio di CRASY',
            style: texts.labelMedium?.copyWith(color: palette.textFaint),
            maxLines: 1,
          ),
      ],
    );
  }
}

/// Cosa prende il posto del comando sulle challenge che hai lanciato tu.
///
/// Chi mette il premio non corre per vincerlo. Detto qui invece che con un
/// bottone che poi rifiuta: il limite si spiega prima, non dopo lo scatto.
class OwnChallengeNote extends StatelessWidget {
  const OwnChallengeNote({this.daCrasy = false, super.key});

  /// Una missione del fondo, uscita a tuo nome: il premio non l'hai messo tu.
  final bool daCrasy;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;

    return Row(
      children: [
        Icon(
          Icons.workspace_premium_outlined,
          size: 16,
          color: palette.textFaint,
        ),
        const SizedBox(width: AppSpacing.xs),
        Flexible(
          child: Text(
            daCrasy
                ? 'Esce a tuo nome — il premio lo mette CRASY'
                : 'L\'hai lanciata tu — il premio lo metti tu',
            style: context.texts.labelMedium,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}

/// Cosa prende il posto del comando quando hai gia' mandato la tua foto.
///
/// Non un bottone spento: un bottone spento invita comunque a premerlo e poi
/// non fa niente. Una riga di testo dice la stessa cosa e non promette nulla.
class AlreadyJoinedNote extends StatelessWidget {
  const AlreadyJoinedNote({super.key});

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;

    return Row(
      children: [
        Icon(Icons.check_rounded, size: 16, color: palette.accent),
        const SizedBox(width: AppSpacing.xs),
        Text(
          'Hai già partecipato',
          style: context.texts.labelLarge?.copyWith(color: palette.accent),
        ),
      ],
    );
  }
}

/// La riga di servizio: quanto manca, quanti stanno giocando.
///
/// Un punto medio a separarle e nient'altro. Due icone qui — un orologio e una
/// sagoma — sarebbero due disegni per dire quello che le parole dicono gia'.
class ChallengeMetaRow extends StatelessWidget {
  const ChallengeMetaRow({required this.challenge, super.key});

  final Challenge challenge;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final style = context.texts.labelMedium;
    final ended = challenge.hasEndedAt(DateTime.now());

    // **Va a capo invece di uscire dallo schermo.**
    //
    // Erano tre voci in fila su una riga sola: con un conto a due cifre
    // ("10 liberi") e un nome lungo, l'ultima finiva oltre il bordo e non si
    // leggeva piu'. Un [Wrap] tiene lo stesso aspetto quando c'e' spazio e
    // manda l'ultima voce sotto quando non ce n'e'.
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (ended)
          Text('chiusa', style: style)
        else
          CountdownText(
            target: challenge.endsAt,
            style: style,
            urgentColor: palette.accent,
          ),
        Text('  ·  ', style: style),
        Text(
          '${challenge.participantsCount} '
          '${challenge.participantsCount == 1 ? 'partecipante' : 'partecipanti'}',
          style: style,
        ),
        // **I posti che restano, in rosso.**
        //
        // E' l'unica cosa di questa riga che cambia il comportamento di chi
        // legge: "restano tre posti" e' il motivo piu' forte che esista per
        // partecipare adesso invece che stasera. Al completo diventa
        // un'informazione altrettanto utile — smetti di pensarci.
        if (!ended && challenge.spotsLeft != null) ...[
          Text('  ·  ', style: style),
          Text(
            challenge.isFull ? 'al completo' : '${challenge.spotsLeft} liberi',
            style: style?.copyWith(color: palette.accent),
          ),
        ],
      ],
    );
  }
}

/// Accende e spegne piano quello che contiene: un respiro di poco piu' di un
/// secondo, mai del tutto spento, perche' deve attirare l'occhio senza dare
/// fastidio a chi sta leggendo il resto.
class _Lampeggio extends StatefulWidget {
  const _Lampeggio({required this.child});

  final Widget child;

  @override
  State<_Lampeggio> createState() => _LampeggioState();
}

class _LampeggioState extends State<_Lampeggio>
    with SingleTickerProviderStateMixin {
  late final AnimationController _respiro = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  )..repeat(reverse: true);

  late final Animation<double> _luce = Tween<double>(
    begin: 1,
    end: 0.25,
  ).animate(CurvedAnimation(parent: _respiro, curve: Curves.easeInOut));

  @override
  void dispose() {
    _respiro.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(opacity: _luce, child: widget.child);
  }
}
