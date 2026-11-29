import 'package:crasy/core/constants/app_routes.dart';
import 'package:crasy/core/theme/app_colors.dart';
import 'package:crasy/core/theme/app_palette.dart';
import 'package:crasy/core/theme/app_radius.dart';
import 'package:crasy/core/theme/app_spacing.dart';
import 'package:crasy/core/widgets/app_background.dart';
import 'package:crasy/core/widgets/crasy_button.dart';
import 'package:crasy/core/widgets/empty_state.dart';
import 'package:crasy/core/widgets/flame_waiting.dart';
import 'package:crasy/core/widgets/foto_dalla_rete.dart';
import 'package:crasy/core/widgets/media_frame.dart';
import 'package:crasy/core/widgets/media_gestures.dart';
import 'package:crasy/core/widgets/photo_viewer.dart';
import 'package:crasy/features/challenges/domain/entities/challenge.dart';
import 'package:crasy/features/challenges/domain/entities/challenge_entry.dart';
import 'package:crasy/features/challenges/presentation/providers/challenge_providers.dart';
import 'package:crasy/features/challenges/presentation/widgets/fullscreen_media.dart';
import 'package:crasy/features/friends/domain/entities/friendship.dart';
import 'package:crasy/features/friends/presentation/providers/friends_providers.dart';
import 'package:crasy/features/friends/presentation/widgets/friend_avatar.dart';
import 'package:crasy/features/friends/presentation/widgets/unfollow_dialog.dart';
import 'package:crasy/features/friends/presentation/widgets/verified_tick.dart';
import 'package:crasy/features/gioco/presentation/widgets/gioco_widgets.dart';
import 'package:crasy/features/moderation/domain/report_reason.dart';
import 'package:crasy/features/moderation/presentation/providers/moderation_providers.dart';
import 'package:crasy/features/moderation/presentation/widgets/report_sheet.dart';
import 'package:crasy/features/payments/presentation/widgets/wallet_card.dart';
import 'package:crasy/features/profile/domain/entities/user_profile.dart';
import 'package:crasy/features/profile/presentation/widgets/imprese.dart';
import 'package:crasy/features/profile/presentation/widgets/profile_shelf.dart';
import 'package:crasy/features/profile/presentation/widgets/streak_badge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// Il profilo di qualcun altro.
///
/// Mostra le stesse quattro cose del proprio — scatti, vinte, vinti, amici — e
/// non una di piu'. Niente eta', niente citta' di residenza precisa, niente
/// elenco di cosa ha votato: **un profilo pubblico dice cosa uno ha fatto, non
/// chi e'**.
///
/// Ci si arriva da ogni foto e da ogni challenge, ed e' voluto: qui le persone
/// si incontrano guardando quello che combinano, non cercandosi per nome.
class PublicProfilePage extends ConsumerWidget {
  const PublicProfilePage({required this.userId, super.key});

  final String userId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profileState = ref.watch(publicProfileProvider(userId));

    return Scaffold(
      appBar: AppBar(
        title: const Text('Profilo'),
        actions: [
          // **Segnalare e bloccare da qui, non solo da una foto.** Chi vuole
          // togliersi di torno una persona pensa alla persona, non a una sua
          // foto in particolare: se il comando sta solo sotto un contenuto,
          // deve prima trovarne uno.
          //
          // Non compare sul proprio profilo, per ovvi motivi.
          //
          // **E nemmeno su quello ufficiale.** Segnalare CRASY vuol dire
          // mandare una segnalazione su CRASY a CRASY: la riceverebbe la stessa
          // persona che dovrebbe deciderla, e l'unico esito possibile sarebbe
          // una riga in piu' nella dashboard. Peggio, il tasto **promette** una
          // cosa che non puo' succedere — quel profilo non lo si puo' togliere
          // dall'app, e' l'app — e una promessa che non si mantiene vale meno
          // di un tasto che non c'e'.
          //
          // Bloccare resta possibile da un'altra strada, se uno proprio non
          // vuole vedere le sfide del giorno: questo comando li teneva
          // insieme, e quello che si toglie qui e' la segnalazione.
          if (profileState.valueOrNull case final chi?
              when chi.id != ref.watch(currentUserIdProvider) &&
                  !chi.isOfficial)
            ContentMenuButton(
              target: ReportTarget(
                kind: ReportTargetKind.user,
                reportedUserId: chi.id,
                reportedUsername: chi.username,
              ),
            ),
        ],
      ),
      body: AppBackground(
        child: profileState.when(
          // **Mentre arriva, la fiamma.** Prima sotto la barra restava il
          // bianco, e chi arrivava da un link pensava che non ci fosse niente.
          loading: () => const Center(child: FiammaCheGira()),
          error: (_, _) => const Padding(
            padding: EdgeInsets.symmetric(horizontal: AppSpacing.page),
            child: EmptyState(
              title: 'Profilo non disponibile',
              message: 'Non riusciamo a leggerlo. Riprova tra poco.',
            ),
          ),
          data: (profile) {
            if (profile == null) {
              return const Padding(
                padding: EdgeInsets.symmetric(horizontal: AppSpacing.page),
                child: EmptyState(
                  title: 'Profilo non trovato',
                  message: 'Questa persona non c\'è più.',
                ),
              );
            }

            // **Chi hai bloccato non si guarda.** Ci si puo' arrivare comunque —
            // da un link, da una vecchia notifica — e qui deve esserci scritto
            // cosa e' successo e come si torna indietro, non le sue foto.
            if (ref.watch(blockedNowProvider).contains(profile.id)) {
              return _Bloccato(profile: profile);
            }

            return _Body(profile: profile);
          },
        ),
      ),
    );
  }
}

/// Il profilo di chi hai bloccato: il nome, e il modo di tornare indietro.
class _Bloccato extends StatelessWidget {
  const _Bloccato({required this.profile});

  final UserProfile profile;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.page),
      child: EmptyState(
        title: 'Hai bloccato @${profile.username}',
        message:
            'Non vedi i suoi contenuti e non potete interagire. Puoi sbloccarlo '
            'dal menu qui in alto.',
      ),
    );
  }
}

class _Body extends ConsumerStatefulWidget {
  const _Body({required this.profile});

  final UserProfile profile;

  @override
  ConsumerState<_Body> createState() => _BodyState();
}

class _BodyState extends ConsumerState<_Body> {
  /// La mensola aperta: le vittorie stanno nelle imprese, come nel proprio
  /// profilo.
  ProfileShelf _shelf = ProfileShelf.live;

  @override
  Widget build(BuildContext context) {
    final profile = widget.profile;
    final palette = context.palette;
    final texts = context.texts;
    final suoiScatti = ref.watch(entriesOfProvider(profile.id));
    final suoiAmici = ref.watch(friendsOfProvider(profile.id));
    final gareAperte = ref.watch(liveChallengesProvider);
    final suoiTrofei = ref.watch(trophiesOfProvider(profile.id));
    final sueLanciate = ref.watch(commissionsOfProvider(profile.id));
    final entries = suoiScatti.valueOrNull ?? const [];
    final friends = suoiAmici.valueOrNull ?? const [];
    final prizeCents = ref.watch(prizeCentsOfProvider(profile.id));
    final wins = entries.where((entry) => entry.isWinner).length;
    final liveChallenges = gareAperte.valueOrNull ?? const <Challenge>[];
    final shown = liveEntries(
      entries,
      liveChallenges.map((challenge) => challenge.id).toSet(),
    );
    final trophies = suoiTrofei.valueOrNull ?? const [];
    final commissions = visibleCommissions(sueLanciate.valueOrNull ?? const []);
    final mensola = _shelf;

    return ListView(
      padding: const EdgeInsets.only(bottom: AppSpacing.xxl),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.page),
          // **Come il proprio profilo: la faccia al centro, con il livello che le
          // gira attorno**, e sotto nome, distintivi e biografia centrati. Chi
          // apre un profilo deve riconoscere la stessa forma che vede sul suo.
          // Gli XP di un altro non si leggono (stanno in `gioco/{uid}`, che
          // legge solo il diretto interessato): l'anello resta il binario, con
          // il numero del livello in basso.
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              const SizedBox(height: AppSpacing.md),
              AnelloDelLivello(
                livello: profile.livello,
                xp: 0,
                diametro: _Avatar._size + 16,
                child: _Avatar(profile: profile),
              ),
              const SizedBox(height: AppSpacing.sm),
              Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Flexible(
                    child: Text(
                      '@${profile.username}',
                      style: texts.displaySmall,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (profile.isOfficial) ...[
                    const SizedBox(width: AppSpacing.xs),
                    const VerifiedBadge(size: 22),
                  ] else if (profile.verificato) ...[
                    const SizedBox(width: AppSpacing.xs),
                    const VerifiedBadge(size: 22),
                  ],
                ],
              ),
              // Si vede anche da fuori: e' il punto di tutta la cosa.
              // Con il livello del gioco, che ha chiunque.
              const SizedBox(height: AppSpacing.xs),
              // Il livello sopra, i giorni di fila sotto: come sul proprio.
              LivelloBadge(livello: profile.livello),
              if (profile.streak >= 2) ...[
                const SizedBox(height: AppSpacing.xxs),
                StreakBadge(giorni: profile.streak),
              ],
              if (profile.hasBio) ...[
                const SizedBox(height: AppSpacing.xs),
                Text(
                  profile.bio,
                  style: texts.bodyMedium,
                  textAlign: TextAlign.center,
                ),
              ],
              if (profile.city.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.xs),
                Text(
                  profile.city.toUpperCase(),
                  textAlign: TextAlign.center,
                  style: texts.labelSmall?.copyWith(color: palette.textFaint),
                ),
              ],
              const SizedBox(height: AppSpacing.lg),
              _FriendshipAction(profile: profile),
            ],
          ),
        ),
        // **Il profilo ufficiale si ferma alla presentazione.**
        //
        // Sotto ci sarebbero quanto ha vinto, quanti scatti ha mandato, quante
        // gare ha vinto, quanti amici ha: numeri che raccontano una persona che
        // gioca. Questo non gioca — lancia le sfide del giorno — e quei numeri
        // sarebbero tutti a zero. Una bacheca vuota sotto il nome di casa fa
        // sembrare l'app abbandonata proprio nel posto in cui uno va a
        // controllare se e' seria.
        if (profile.isOfficial) const _OfficialNote(),
        if (!profile.isOfficial) ...[
          const SizedBox(height: AppSpacing.lg),
          // Quanto ha vinto, in grande e per chiunque.
          //
          // **E' il numero che rende credibile tutta l'app.** Chi arriva da un
          // link e non ha mai sentito nominare CRASY non ha nessun motivo di
          // credere che qui si vincano dei soldi veri; vedere che una persona
          // vera ne ha presi e' l'unica prova che si possa mostrare. Per questo
          // sta sul profilo di tutti e non solo sul proprio.
          //
          // E' il **totale vinto**, non quello che ha ancora da parte: quanti
          // soldi uno tenga sul conto adesso non e' affare di nessuno, e
          // scenderebbe ogni volta che preleva — cioe' proprio quando la
          // promessa e' stata mantenuta meglio.
          //
          // **Mentre i trofei arrivano, la fiamma al posto della cifra**: il
          // totale si conta da quelli (vedi `prizeCentsOfProvider`), e prima
          // il riquadro partiva grigio con "€ 0,00" anche per chi aveva vinto.
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.page),
            child: PrizeTotalCard(
              prizeCents: suoiTrofei.hasValue ? prizeCents : null,
              caricando: !suoiTrofei.hasValue && !suoiTrofei.hasError,
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          // Le sue imprese, come sul proprio profilo: le foto che hanno vinto,
          // sotto il totale. Vedi `ImpreseStrip`.
          if (trophies.isNotEmpty) ...[
            ImpreseStrip(vinte: trophies, mie: false),
            const SizedBox(height: AppSpacing.lg),
          ],
          // **Un numero che non si sa ancora e' un trattino, non uno zero.**
          // SCATTI e VINTE vengono dalle sue partecipazioni, AMICI dal suo
          // elenco: finche' non arrivano, uno zero direbbe di una persona che
          // non ha mai fatto niente.
          _Stats(
            entries: suoiScatti.hasValue ? entries.length : null,
            wins: suoiScatti.hasValue ? wins : null,
            friends: suoiAmici.hasValue ? friends.length : null,
            onFriends: friends.isEmpty
                ? null
                : () => _mostraGliAmici(context, profile, friends),
          ),
          const SizedBox(height: AppSpacing.xl),
          ProfileShelfTabs(
            selected: mensola,
            onPick: (shelf) => setState(() => _shelf = shelf),
            conti: {
              ProfileShelf.live: shown.length,
              ProfileShelf.commissioned: commissions.length,
            },
          ),
          // **Ogni mensola aspetta la sua fonte**, come nel proprio profilo:
          // vedi `_mensolaInAttesa`.
          switch (mensola) {
            ProfileShelf.live =>
              _mensolaInAttesa([suoiScatti, gareAperte]) ??
                  (shown.isEmpty
                      ? const _EmptyShelf(
                          title: 'Non è in nessuna gara',
                          message:
                              'Quando partecipa a una challenge aperta lo vedi qui.',
                        )
                      : _EntryGrid(entries: shown)),
            ProfileShelf.commissioned =>
              _mensolaInAttesa([sueLanciate]) ??
                  (commissions.isEmpty
                      ? const _EmptyShelf(
                          title: 'Non ha ancora fatto fare niente',
                          message:
                              'Qui trovi le challenge che ha lanciato: quelle ancora '
                              'aperte, in cui puoi entrare adesso, e le foto che ha '
                              'fatto fare mettendo dei soldi in palio.',
                        )
                      : CommissionedShelf(challenges: commissions)),
          },
        ],
      ],
    );
  }
}

/// Cos'e' questo profilo, al posto dei numeri che non ha.
///
/// **Un profilo ufficiale deve dire di cosa e' la casa**, non quante partite ha
/// giocato. Senza questa riga resterebbe un nome, una fiamma e il vuoto — e il
/// vuoto, proprio li', si legge come un'app abbandonata.
class _OfficialNote extends StatelessWidget {
  const _OfficialNote();

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.page,
        AppSpacing.lg,
        AppSpacing.page,
        0,
      ),
      child: Container(
        padding: const EdgeInsets.all(AppSpacing.md),
        decoration: BoxDecoration(
          border: Border.all(color: palette.line),
          borderRadius: BorderRadius.circular(AppRadius.lg),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              Icons.local_fire_department_rounded,
              size: 18,
              color: palette.accent,
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('ACCOUNT UFFICIALE', style: context.texts.labelSmall),
                  const SizedBox(height: AppSpacing.xxs),
                  Text(
                    'Da qui nascono le sfide del giorno. Non gareggia e non '
                    'vince: le lancia e basta.',
                    style: context.texts.bodySmall?.copyWith(
                      color: palette.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Il comando per seguire: uno solo, e dice esattamente a che punto siamo.
///
/// **Si segue da soli, si diventa amici in due.** Seguire fa vedere dove
/// gareggia; se l'altro ricambia siete amici, e da li' si puo' sfidare.
class _FriendshipAction extends ConsumerStatefulWidget {
  const _FriendshipAction({required this.profile});

  final UserProfile profile;

  @override
  ConsumerState<_FriendshipAction> createState() => _FriendshipActionState();
}

class _FriendshipActionState extends ConsumerState<_FriendshipAction> {
  /// Se un tocco sta ancora scrivendo.
  bool _occupato = false;

  /// **Un tocco alla volta.** Seguire, smettere e ricambiare sono due o tre
  /// scritture una dopo l'altra, e il tasto restava toccabile per tutto il
  /// tempo: un secondo "Segui" a meta' strada mandava la richiesta due volte,
  /// e un "Segui già" toccato nel mezzo la cancellava prima che finisse di
  /// arrivare. Finche' non hanno finito, al posto del tasto gira la fiamma.
  Future<void> _fai(Future<void> Function() azione) async {
    if (_occupato) {
      return;
    }

    setState(() => _occupato = true);

    try {
      await azione();
    } on Object {
      // Prima un rifiuto si perdeva per strada: il tasto tornava com'era e
      // nessuno diceva che non era andata.
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          const SnackBar(
            content: Text('Non ci siamo riusciti. Riprova fra poco.'),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _occupato = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final profile = widget.profile;
    final palette = context.palette;
    final rapporto = ref.watch(friendshipStatusProvider(profile.id));

    // Sul proprio profilo non c'e' niente da aspettare: il tasto non c'e'.
    if (profile.id == ref.watch(currentUserIdProvider)) {
      return const SizedBox.shrink();
    }

    // **Finche' non si sa che rapporto c'e', non si propone niente.** Prima
    // compariva subito il rosso "Segui", anche sul profilo di un amico, e un
    // attimo dopo diventava un'altra cosa: chi era svelto lo toccava, e
    // mandava una richiesta a chi seguiva gia'. Un errore vale come prima:
    // nessun rapporto.
    if (!rapporto.hasValue && !rapporto.hasError) {
      return const _TastoInAttesa();
    }

    final status = rapporto.valueOrNull ?? FriendshipStatus.none;
    final actions = ref.read(friendActionsProvider);

    switch (status) {
      case FriendshipStatus.self:
        return const SizedBox.shrink();

      case FriendshipStatus.none:
        return CrasyButton(
          label: 'Segui',
          loading: _occupato,
          onPressed: () => _fai(
            () => actions.send(profile.id, toUsername: profile.username),
          ),
        );

      // Lo segui, lui non ancora: toccando si smette di seguirlo.
      case FriendshipStatus.requestSent:
        // Se si era iniziato a seguire prima che esistesse l'elenco di chi
        // seguo, qui lo si rimette: da adesso le sue gare si vedono.
        if (!ref.watch(followedIdsProvider).contains(profile.id)) {
          WidgetsBinding.instance.addPostFrameCallback(
            (_) =>
                actions.ensureFollowing(profile.id, username: profile.username),
          );
        }

        // `SecondaryButton` non ha un'attesa sua: mentre lavora, il tasto
        // lascia il posto alla fiamma.
        if (_occupato) {
          return const _TastoInAttesa();
        }

        return SecondaryButton(
          label: 'Segui già',
          icon: Icons.check_rounded,
          onPressed: () => _fai(() => actions.cancel(profile.id)),
        );

      // Ti segue: ricambiare vi fa diventare amici.
      case FriendshipStatus.requestReceived:
        return CrasyButton(
          label: 'Segui',
          loading: _occupato,
          onPressed: () => _fai(
            () => actions.accept(
              FriendRequest(
                fromUserId: profile.id,
                fromUsername: profile.username,
              ),
            ),
          ),
        );

      case FriendshipStatus.friends:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.check_rounded, size: 16, color: palette.accent),
                const SizedBox(width: AppSpacing.xs),
                Text(
                  'Amici: vi seguite',
                  style: context.texts.labelLarge?.copyWith(
                    color: palette.accent,
                  ),
                ),
                const Spacer(),
                if (_occupato)
                  // Mentre smette di seguirlo, la fiamma al posto di "Smetti".
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: AppSpacing.sm),
                    child: FiammaCheGira(misura: 24),
                  )
                else
                  TextButton(
                    onPressed: () async {
                      if (await confermaSmettiDiSeguire(
                        context,
                        username: profile.username,
                      )) {
                        await _fai(() => actions.unfollowFriend(profile.id));
                      }
                    },
                    child: Text(
                      'Smetti',
                      style: context.texts.titleMedium?.copyWith(
                        color: palette.textFaint,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            // **Si sfida da qui, non solo dal party.** Sul profilo di qualcuno
            // uno ha gia' in testa quella persona: mandarlo nel party a
            // ritrovarla in una fila di facce vorrebbe dire fargli scegliere
            // due volte la stessa cosa. Il modulo si apre con l'amico gia'
            // scelto — vedi `AppRoutes.launchDuelWith`.
            SecondaryButton(
              label: 'Sfidalo',
              icon: Icons.sports_kabaddi_rounded,
              onPressed: () =>
                  context.push(AppRoutes.launchDuelWith(profile.id)),
            ),
          ],
        );
    }
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar({required this.profile});

  final UserProfile profile;

  static const double _size = 76;

  @override
  Widget build(BuildContext context) {
    final photoUrl = profile.photoUrl;

    // La casa ha il suo segno: vedi `FriendAvatar`, dove vale la stessa
    // ragione — una foto si puo' perdere, un marchio disegnato nell'app no.
    final tondo = ClipRRect(
      borderRadius: BorderRadius.circular(AppRadius.pill),
      child: SizedBox(
        width: _size,
        height: _size,
        child: profile.isOfficial
            ? DecoratedBox(
                decoration: BoxDecoration(
                  color: AppColors.paper,
                  border: Border.all(color: context.palette.line),
                ),
                child: Icon(
                  Icons.local_fire_department,
                  size: _size * 0.58,
                  color: context.palette.accent,
                ),
              )
            // **Mentre la foto arriva, le iniziali**, e se non arriva si
            // riprova da sola: prima il cerchio restava vuoto finche' non era
            // scaricata, e con poca rete restava vuoto e basta.
            : profile.hasPhoto
            ? FotoDallaRete(
                url: photoUrl!,
                inAttesa: (context) => _Initials(profile: profile),
                inErrore: (context, riprova) => _Initials(profile: profile),
              )
            : _Initials(profile: profile),
      ),
    );

    // **Senza foto non c'e' niente da ingrandire.** Le iniziali su fondo grigio
    // a tutto schermo sono una schermata vuota che si e' aperta da sola, e chi
    // l'ha aperta pensa di aver rotto qualcosa.
    if (!profile.hasPhoto) {
      return tondo;
    }

    return GestureDetector(
      onTap: () => showPhotoViewer(
        context,
        url: photoUrl!,
        caption: '@${profile.username}',
      ),
      behavior: HitTestBehavior.opaque,
      child: tondo,
    );
  }
}

class _Initials extends StatelessWidget {
  const _Initials({required this.profile});

  final UserProfile profile;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;

    return ColoredBox(
      color: palette.surfaceMuted,
      // Senza nome la sagoma di una persona, non un `?`: un punto
      // interrogativo grande dentro un cerchio grigio si legge come una foto
      // che non si e' caricata. Vedi `UserProfile.initials`.
      child: Center(
        child: profile.initials.isEmpty
            ? Icon(Icons.person_rounded, size: 36, color: palette.textFaint)
            : Text(
                profile.initials,
                style: context.texts.headlineSmall?.copyWith(
                  color: palette.textFaint,
                ),
              ),
      ),
    );
  }
}

/// I tre numeri di un profilo pubblico. I soldi stanno sopra, in grande, e non
/// si ripetono qui: lo stesso numero scritto due volte nella stessa schermata
/// non e' un rinforzo, e' il dubbio che siano due numeri diversi.
class _Stats extends StatelessWidget {
  const _Stats({
    required this.entries,
    required this.wins,
    required this.friends,
    this.onFriends,
  });

  /// I tre numeri sono **nulli finche' non si sanno**, e allora al loro posto
  /// va un trattino: vedi la pagina, dove si decide.
  final int? entries;
  final int? wins;
  final int? friends;

  /// Toccando AMICI si vede chi sono.
  final VoidCallback? onFriends;

  /// Un numero, o il trattino se non e' ancora arrivato.
  static String _cifra(int? numero) => numero == null ? '–' : '$numero';

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;

    return Column(
      children: [
        Divider(color: palette.line),
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.page,
            vertical: AppSpacing.md,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _Stat(label: 'SCATTI', value: _cifra(entries)),
              _Divider(color: palette.line),
              _Stat(label: 'VINTE', value: _cifra(wins)),
              _Divider(color: palette.line),
              _Stat(label: 'AMICI', value: _cifra(friends), onTap: onFriends),
            ],
          ),
        ),
        Divider(color: palette.line),
      ],
    );
  }
}

class _Divider extends StatelessWidget {
  const _Divider({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(width: 0.5, height: 34, color: color);
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value, this.onTap});

  final String label;
  final String value;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final texts = context.texts;

    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Column(
          children: [
            Text(
              value,
              style: texts.headlineSmall,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: AppSpacing.xxs),
            Text(
              label,
              style: texts.labelSmall?.copyWith(
                // Rosso quando si tocca: dice che sotto c'e' qualcosa.
                color: onTap == null ? palette.textFaint : palette.accent,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// **Gli amici di una persona, a chiunque li chieda.**
///
/// Il numero era gia' pubblico e l'elenco si poteva gia' leggere: mancava solo
/// il modo di vederlo. Sapere chi frequenta chi e' la meta' di un'app in cui
/// ci si conosce attraverso gli altri.
void _mostraGliAmici(
  BuildContext context,
  UserProfile profile,
  List<Friend> amici,
) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: context.palette.background,
    builder: (sheetContext) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.6,
      maxChildSize: 0.9,
      builder: (context, scroll) => ListView(
        controller: scroll,
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.page,
          0,
          AppSpacing.page,
          AppSpacing.xl,
        ),
        children: [
          Text(
            'GLI AMICI DI @${profile.username.toUpperCase()}',
            style: context.texts.labelSmall?.copyWith(
              color: context.palette.textFaint,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          for (final amico in amici)
            InkWell(
              onTap: () {
                Navigator.of(sheetContext).pop();
                context.push(AppRoutes.userProfileOf(amico.userId));
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
                child: Row(
                  children: [
                    FriendAvatar(
                      userId: amico.userId,
                      username: amico.username,
                      size: 44,
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Flexible(
                      child: Text(
                        '@${amico.username}',
                        style: context.texts.bodyLarge,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 4),
                    VerifiedTick(userId: amico.userId, size: 14),
                  ],
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

class _EntryGrid extends StatelessWidget {
  const _EntryGrid({required this.entries});

  final List<ChallengeEntry> entries;

  @override
  Widget build(BuildContext context) {
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.page),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        crossAxisSpacing: 2,
        mainAxisSpacing: 2,
        // Le foto sono quattro quinti: un quadrato ne tagliava un quinto.
        childAspectRatio: 4 / 5,
      ),
      itemCount: entries.length,
      itemBuilder: (context, index) {
        final entry = entries[index];

        return MediaTap(
          // Un tocco apre il contenuto grande, come nel proprio profilo.
          onTap: () =>
              FullscreenMedia.open(context, entries: entries, entry: entry),
          child: MediaFrame(
            url: entry.previewUrl,
            video: entry.isVideo,
            // La cornice scelta nell'editor: la foto e' intera.
            ritaglio: entry.ritaglio,
            // Ferma sul primo fotogramma: e' una griglia, non un feed.
            // Vedi `MediaFrame.autoplay`.
            autoplay: false,
            aspectRatio: 4 / 5,
            radius: AppRadius.media,
            caption: entry.challengeTitle,
          ),
        );
      },
    );
  }
}

/// Il messaggio quando una sezione non ha ancora niente dentro.
///
/// Dice **cosa ci finira'**, non "nessun risultato": una sezione vuota che
/// spiega come si riempie e' un invito, una che constata il vuoto e' una porta
/// chiusa.
class _EmptyShelf extends StatelessWidget {
  const _EmptyShelf({required this.title, required this.message});

  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.page),
      child: EmptyState(title: title, message: message),
    );
  }
}

/// **La mensola, finche' quello che contiene non e' arrivato.**
///
/// La fiamma mentre arriva; la riga che lo dice, se non arriva. Nullo quando
/// c'e' tutto: allora si mostra la mensola vera, piena o con la sua scritta
/// da mensola vuota.
///
/// **Senza, il vuoto si diceva prima di saperlo.** "Non ha ancora vinto"
/// compariva sul profilo di chi aveva vinto dieci volte, per l'attimo in cui
/// i suoi trofei non erano ancora arrivati — e chi arriva da un link non
/// aspetta l'attimo dopo per farsi un'idea. E un errore lasciava l'elenco
/// vuoto per sempre, cioe' la stessa scritta: una bugia che non finiva.
Widget? _mensolaInAttesa(List<AsyncValue<Object?>> fonti) {
  if (fonti.any((fonte) => fonte.hasError && !fonte.hasValue)) {
    return const _EmptyShelf(
      title: 'Non disponibili',
      message: 'Non riusciamo a caricarle. Riprova tra poco.',
    );
  }

  if (fonti.any((fonte) => !fonte.hasValue)) {
    return const _MensolaInArrivo();
  }

  return null;
}

/// La fiamma piccola al posto di una mensola che sta arrivando.
class _MensolaInArrivo extends StatelessWidget {
  const _MensolaInArrivo();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: AppSpacing.xxl),
      child: Center(child: FiammaCheGira(misura: 32)),
    );
  }
}

/// La fiamma piccola al posto del tasto per seguire, finche' non si sa quale
/// tasto mettere o mentre quello toccato sta ancora scrivendo.
///
/// **Alta quanto un tasto**, perche' lo sta tenendo al suo posto: quando
/// arriva, quello che c'e' sotto non salta.
class _TastoInAttesa extends StatelessWidget {
  const _TastoInAttesa();

  @override
  Widget build(BuildContext context) {
    return const SizedBox(
      height: 56,
      child: Center(child: FiammaCheGira(misura: 24)),
    );
  }
}
