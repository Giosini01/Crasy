import 'package:crasy/core/constants/app_routes.dart';
import 'package:crasy/core/theme/app_palette.dart';
import 'package:crasy/core/theme/app_radius.dart';
import 'package:crasy/core/theme/app_spacing.dart';
import 'package:crasy/core/utils/app_money.dart';
import 'package:crasy/core/widgets/app_background.dart';
import 'package:crasy/core/widgets/brand_mark.dart';
import 'package:crasy/core/widgets/empty_state.dart';
import 'package:crasy/core/widgets/flame_waiting.dart';
import 'package:crasy/features/challenges/domain/leaderboard.dart';
import 'package:crasy/features/challenges/domain/leaderboard_showcase.dart';
import 'package:crasy/features/challenges/presentation/providers/challenge_providers.dart';
import 'package:crasy/features/classifiche/domain/classifiche.dart';
import 'package:crasy/features/classifiche/presentation/providers/classifiche_providers.dart';
import 'package:crasy/features/friends/presentation/providers/friends_providers.dart';
import 'package:crasy/features/friends/presentation/widgets/friend_avatar.dart';
import 'package:crasy/features/friends/presentation/widgets/verified_tick.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// Chi ha vinto.
///
/// E' la schermata che rende vero tutto il resto: se le challenge finiscono e
/// non si vede mai nessuno vincere, il premio in palio resta una promessa.
/// Per questo qui il premio si scrive al passato — **vinti**, non "in palio" —
/// e accanto c'e' il nome di una persona.
/// Quale delle tre si sta guardando. Fuori dalla schermata perche' deve
/// sopravvivere a chi esce e rientra dalla scheda.
final trendViewProvider = StateProvider<TrendView>((ref) => TrendView.winners);

/// Di quale periodo. **Si apre su SEMPRE**, che e' la classifica che questa
/// scheda ha sempre mostrato: chi la conosce la ritrova com'era, e il giorno e
/// la settimana sono a un tocco.
final periodoClassificaProvider = StateProvider<PeriodoDiClassifica>(
  (ref) => PeriodoDiClassifica.sempre,
);

/// Le classifiche delle missioni non esistono "da sempre": le gare si
/// cancellano dopo due giorni, e solo il server le fotografa per la settimana.
PeriodoDiClassifica periodoPer(TrendView view, PeriodoDiClassifica scelto) =>
    view == TrendView.missioni && scelto == PeriodoDiClassifica.sempre
    ? PeriodoDiClassifica.settimana
    : scelto;

/// Le righe di persone di una classifica, per vista e periodo.
List<LeaderRow> righeDelPeriodo(
  TrendView view,
  ClassificheDelPeriodo classifiche,
) {
  final righe = switch (view) {
    TrendView.winners => classifiche.vincitori,
    TrendView.vittorie => classifiche.vittorie,
    TrendView.launchers => classifiche.creator,
    TrendView.missioni => const <RigaDiClassifica>[],
  };

  return [
    for (final riga in righe)
      LeaderRow(
        userId: riga.userId,
        username: riga.username,
        cents: riga.cents,
        count: riga.count,
      ),
  ];
}

/// Se la classifica di vetrina si mostra. Un provider e non la costante letta
/// direttamente: le prove della classifica la spengono, e guardano solo i conti
/// veri.
final classificaVetrinaProvider = Provider<bool>((ref) => classificaVetrina);

/// Gli account veri della classifica di vetrina, per nome: identificativo.
///
/// Si cercano una volta per nome esatto. Trovati, la riga mostra la foto vera
/// e porta al profilo; non trovati, restano con la faccia disegnata.
final _accountVetrinaProvider = FutureProvider<Map<String, String>>((
  ref,
) async {
  final repository = ref.watch(friendsRepositoryProvider);

  if (!ref.watch(classificaVetrinaProvider) || repository == null) {
    return const {};
  }

  final trovati = <String, String>{};

  for (final posto in [...vincitoriVetrina, ...chiFaGiocareVetrina]) {
    // **Si cercano tutti.** Prima solo quelli segnati come veri, perche' gli
    // altri erano nomi inventati e non c'era niente da trovare. Adesso i posti
    // sono account e basta: quello che non si trova resta fuori dalla
    // classifica, e lo decide [conVetrina] con quello che esce di qui.
    try {
      final profili = await repository.searchProfiles(posto.username, limit: 3);

      for (final profilo in profili) {
        if (profilo.username.toLowerCase() == posto.username.toLowerCase()) {
          trovati[posto.username] = profilo.id;

          break;
        }
      }
    } on Object catch (_) {
      // Resta la faccia disegnata.
    }
  }

  return trovati;
});

class WinnersPage extends ConsumerWidget {
  const WinnersPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // **L'elenco delle gare chiuse non serve piu' a questa schermata.** Era la
    // sorgente della classifica, ed era il difetto: una lettura di tutte le
    // gare finite per costruire due elenchi di venti righe, che per giunta
    // dimenticavano tutto cio' che aveva piu' di due giorni. Adesso i totali
    // stanno sui profili e si leggono venti documenti in tutto.
    final view = ref.watch(trendViewProvider);
    final periodo = periodoPer(view, ref.watch(periodoClassificaProvider));
    final diSempre = periodo == PeriodoDiClassifica.sempre;
    final cercati = ref.watch(_accountVetrinaProvider);
    final trovati = cercati.valueOrNull ?? const <String, String>{};
    // La vetrina vale solo per le classifiche di sempre: in quella di oggi un
    // nome di vetrina sarebbe una persona che oggi non ha fatto niente.
    final vetrina = ref.watch(classificaVetrinaProvider) && diSempre;
    final delPeriodo = diSempre
        ? null
        : ref.watch(classificheDelPeriodoProvider(periodo));

    // **Prima di dire "ancora niente", si aspetta di saperlo.**
    //
    // La classifica arriva da una lettura, e la vetrina da una ricerca per
    // nome: finche' non hanno risposto le righe sono zero, e la schermata
    // apriva su "Ancora niente" per poi riempirsi il podio un attimo dopo. Su
    // una schermata che esiste per dire che qualcuno vince davvero, quel
    // secondo di vuoto dice il contrario. Finche' arrivano, la fiamma.
    //
    // Si guarda solo la classifica della scheda aperta: l'altra si legge
    // quando la si apre, e aspettarla qui vorrebbe dire aspettare per niente.
    final classifica = diSempre
        ? switch (view) {
            TrendView.winners => ref.watch(topWinnersProvider),
            TrendView.vittorie => ref.watch(topByWinsProvider),
            _ => ref.watch(topStakersProvider),
          }
        : null;
    final caricando = diSempre
        ? (!classifica!.hasValue && !classifica.hasError) ||
              (vetrina && !cercati.hasValue && !cercati.hasError)
        : !delPeriodo!.hasValue && !delPeriodo.hasError;
    final guasto = diSempre
        ? classifica!.hasError && !classifica.hasValue
        : delPeriodo!.hasError && !delPeriodo.hasValue;
    final periodiche = delPeriodo?.valueOrNull ?? ClassificheDelPeriodo.vuote;
    final quando = switch (periodo) {
      PeriodoDiClassifica.oggi => 'oggi',
      PeriodoDiClassifica.settimana => 'questa settimana',
      PeriodoDiClassifica.sempre => 'adesso',
    };

    return Scaffold(
      body: AppBackground(
        child: SafeArea(
          bottom: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Il logotipo al posto del titolo. Questa schermata e' la
              // vetrina della promessa — qualcuno ha vinto davvero — ed e' il
              // posto giusto perche' il marchio ci metta la faccia.
              const CrasyHeaderBar(seme: 'vincitori'),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.page,
                    AppSpacing.sm,
                    AppSpacing.page,
                    AppSpacing.xxl,
                  ),
                  children: [
                    HighlightedText(
                      switch (view) {
                        TrendView.winners =>
                          'Chi si è preso più soldi, $quando.',
                        TrendView.vittorie => 'Chi ha vinto di più, $quando.',
                        TrendView.launchers =>
                          diSempre
                              ? 'Chi ne ha messi di più in palio.'
                              : 'Chi ha fatto giocare di più, $quando.',
                        TrendView.missioni =>
                          'Le missioni di cui si parla, $quando.',
                      },
                      highlight: switch (view) {
                        TrendView.winners => 'più soldi',
                        TrendView.vittorie => 'vinto di più',
                        TrendView.launchers =>
                          diSempre ? 'in palio' : 'fatto giocare',
                        TrendView.missioni => 'di cui si parla',
                      },
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    _Switch(selected: view),
                    const SizedBox(height: AppSpacing.sm),
                    _SceltaDelPeriodo(view: view, scelto: periodo),
                    const SizedBox(height: AppSpacing.xl),
                    // **I totali di sempre, non le gare di adesso.**
                    //
                    // Prima questa classifica sommava le gare chiuse nelle
                    // ultime quarantotto ore, e percio' calava da sola: un
                    // premio di tre giorni fa usciva dalla finestra e il totale
                    // di quella persona scendeva, mentre il suo profilo
                    // continuava a dire la cifra giusta. Sulla stessa persona
                    // si leggevano 5,85 e 6,75, e dei soldi che calano da soli
                    // si leggono come un ammanco anche quando non lo sono.
                    //
                    // Con le gare non si poteva fare meglio: vengono svuotate
                    // dopo due giorni e quelle cancellate spariscono del tutto.
                    // Adesso il totale vive sul profilo di chi ha vinto, lo
                    // scrive il server quando il premio entra, e sopravvive
                    // alla fine della gara, alla sua cancellazione e al
                    // prelievo.
                    if (view == TrendView.missioni)
                      _ClassificaMissioni(
                        classifiche: periodiche,
                        caricando: caricando,
                        guasto: guasto,
                      )
                    else
                      _Classifica(
                        righe: !diSempre
                            ? righeDelPeriodo(view, periodiche)
                            : switch (view) {
                                TrendView.winners => conVetrina(
                                  ref.watch(topWinnersProvider).valueOrNull ??
                                      const <LeaderRow>[],
                                  vincitoriVetrina,
                                  trovati,
                                  accesa: vetrina,
                                ),
                                TrendView.vittorie =>
                                  ref.watch(topByWinsProvider).valueOrNull ??
                                      const <LeaderRow>[],
                                _ => conVetrina(
                                  ref.watch(topStakersProvider).valueOrNull ??
                                      const <LeaderRow>[],
                                  chiFaGiocareVetrina,
                                  trovati,
                                  accesa: vetrina,
                                ),
                              },
                        vittorie: view == TrendView.vittorie,
                        vuota: switch (view) {
                          TrendView.winners =>
                            diSempre
                                ? 'Quando qualcuno vince una gara con dei '
                                      'soldi in palio, il podio si riempie da '
                                      'solo.'
                                : 'Nessun premio consegnato $quando, per ora. '
                                      'Il podio si riempie appena si chiude una '
                                      'gara.',
                          TrendView.vittorie =>
                            'Quando qualcuno vince una gara contro almeno '
                                'un\'altra persona, lo trovi qui.',
                          _ =>
                            diSempre
                                ? 'Quando qualcuno lancia una gara mettendoci '
                                      'dei soldi, lo trovi qui.'
                                : 'Nessuna gara a pagamento lanciata $quando, '
                                      'per ora.',
                        },
                        caricando: caricando,
                        guasto: guasto,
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

/// Cosa si guarda nella scheda di chi sta andando forte.
///
/// **Due cose, e sono due domande diverse.** Chi sta vincendo, e chi sta
/// facendo giocare. Erano tre — c'era anche *cos'e' appena successo* — e quella
/// terza se n'e' andata in home, sotto le gare aperte: e' li' che la prova che
/// qualcuno vince davvero serve a qualcosa, non dentro una scheda che bisogna
/// andare a cercare. Qui restano le classifiche, ed e' l'unico posto dell'app
/// che dice **chi conta adesso**.
///
/// Dal 29 novembre 2026 sono quattro, e ognuna si guarda per oggi, per la
/// settimana o da sempre: le classifiche del periodo le calcola il server
/// (`functions/classifiche.js`), quelle di sempre stanno sui profili.
enum TrendView {
  /// Chi ha portato a casa piu' soldi.
  winners('VINCITORI'),

  /// Chi ha vinto piu' gare.
  vittorie('PIÙ VITTORIE'),

  /// Chi ne ha messi di piu' in palio: i creator.
  launchers('CHI FA GIOCARE'),

  /// Le missioni piu' partecipate e piu' popolari.
  missioni('MISSIONI');

  const TrendView(this.label);

  final String label;
}

/// I tre metalli, ognuno con la sua faccia: il fronte, il piano di sopra, il
/// fianco in ombra e il colore del numero.
///
/// **Quattro toni e non uno.** Un blocco di un colore solo e' un rettangolo
/// colorato; quello che lo rende un oggetto e' che le sue tre facce prendono la
/// luce in modo diverso — il piano di sopra guarda la lampada ed e' il piu'
/// chiaro, il fronte sta in mezzo, il fianco e' girato via ed e' il piu' scuro.
class _Metallo {
  const _Metallo({
    required this.alto,
    required this.fronteChiaro,
    required this.fronteScuro,
    required this.fianco,
    required this.numero,
  });

  final Color alto;
  final Color fronteChiaro;
  final Color fronteScuro;
  final Color fianco;
  final Color numero;

  static const oro = _Metallo(
    alto: Color(0xFFFFE9A3),
    fronteChiaro: Color(0xFFF6CE5C),
    fronteScuro: Color(0xFFD9A62A),
    fianco: Color(0xFFB98A1E),
    numero: Color(0xFF7A5A0E),
  );

  static const argento = _Metallo(
    alto: Color(0xFFF4F4F7),
    fronteChiaro: Color(0xFFDDDDE4),
    fronteScuro: Color(0xFFB9B9C4),
    fianco: Color(0xFF9E9EAA),
    numero: Color(0xFF63636E),
  );

  static const bronzo = _Metallo(
    alto: Color(0xFFF0C9A8),
    fronteChiaro: Color(0xFFDDA274),
    fronteScuro: Color(0xFFB87848),
    fianco: Color(0xFF9A6138),
    numero: Color(0xFF6B4023),
  );

  static const List<_Metallo> tutti = [oro, argento, bronzo];
}

/// **Il podio.**
///
/// Tre gradini e non un elenco numerato, per una ragione sola: un elenco si
/// legge dall'alto in basso e il primo e' soltanto la riga piu' in alto. Un
/// podio si guarda tutto insieme, e **il primo e' piu' alto degli altri** — la
/// differenza si vede prima di leggere qualunque numero.
///
/// L'ordine e' quello vero: secondo, primo, terzo. Non e' un vezzo — e' dove
/// l'occhio si aspetta di trovarli, e metterli in fila uno-due-tre farebbe
/// sembrare il primo semplicemente quello a sinistra.
///
/// **I tre blocchi si toccano, e stanno su una pedana sola.** Staccati erano
/// tre colonne vicine, e un podio fatto di pezzi separati non e' un podio: e'
/// un grafico a barre. Quello che lo tiene insieme e' la base che ci passa
/// sotto tutta intera — la stessa cosa che, su un podio vero, si sale.
class _Podio extends StatelessWidget {
  const _Podio({required this.righe, this.vittorie = false});

  final List<LeaderRow> righe;

  /// Se la cifra da mostrare sono le vittorie invece dei soldi.
  final bool vittorie;

  /// Quanto e' alto ogni gradino. Le proporzioni sono quelle di un podio vero:
  /// il primo ha quasi il doppio del terzo.
  static const Map<int, double> _altezze = {1: 104, 2: 76, 3: 56};

  @override
  Widget build(BuildContext context) {
    // Sotto i tre, un podio non e' un podio: con due gradini il terzo posto
    // vuoto si legge come un errore di caricamento. Si mostra quello che c'e'.
    final posti = <int>[if (righe.length > 1) 1, 0, if (righe.length > 2) 2];

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (final posto in posti)
              Expanded(
                child: _Gradino(
                  riga: righe[posto],
                  posto: posto + 1,
                  altezza: _altezze[posto + 1]!,
                  vittorie: vittorie,
                ),
              ),
          ],
        ),
        // **La pedana.** Corre sotto tutti e tre e sporge di poco ai lati: e'
        // quella a dire che i gradini sono un oggetto solo. Il filo chiaro
        // sopra e' il suo spigolo, il piano su cui i blocchi appoggiano.
        Container(
          height: 16,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Colors.white.withValues(alpha: 0.30),
                Colors.white.withValues(alpha: 0.10),
                Colors.black.withValues(alpha: 0.10),
              ],
              stops: const [0, 0.35, 1],
            ),
            borderRadius: BorderRadius.circular(4),
            border: Border.all(color: context.palette.line),
            // L'ombra resta, ed e' quella che salva il vetro: un oggetto
            // trasparente senza ombra non e' trasparente, e' assente.
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.18),
                blurRadius: 10,
                offset: const Offset(0, 5),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Un gradino: chi ci sta sopra, e il blocco su cui sta.
class _Gradino extends StatelessWidget {
  const _Gradino({
    required this.riga,
    required this.posto,
    required this.altezza,
    this.vittorie = false,
  });

  final LeaderRow riga;
  final int posto;
  final double altezza;
  final bool vittorie;

  /// Quanto e' spesso il piano di sopra del blocco. E' la faccia che si vede
  /// guardando da appena sopra, ed e' tutto il tre‑di.
  static const double _spessore = 9;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final texts = context.texts;
    final metallo = _Metallo.tutti[posto - 1];
    final grande = posto == 1;

    return GestureDetector(
      onTap: riga.userId.isEmpty
          ? null
          : () => context.push(AppRoutes.userProfileOf(riga.userId)),
      behavior: HitTestBehavior.opaque,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          FriendAvatar(
            userId: riga.userId,
            username: riga.username,
            size: grande ? 54 : 42,
            fotoRiserva: riga.photoUrl,
          ),
          const SizedBox(height: AppSpacing.xs),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: TickedName(
              userId: riga.userId,
              text: '@${riga.username}',
              center: true,
              tickSize: 11,
              style: texts.labelSmall?.copyWith(color: palette.textSecondary),
            ),
          ),
          // La cifra e' la cosa piu' grande sopra il blocco: e' quella che fa
          // la classifica, e deve leggersi prima del nome.
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              vittorie
                  ? (riga.count == 1 ? '1 vittoria' : '${riga.count} vittorie')
                  : AppMoney.format(riga.cents),
              style: (grande ? texts.titleMedium : texts.labelMedium)?.copyWith(
                color: palette.accent,
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          SizedBox(
            height: altezza,
            child: Stack(
              children: [
                // **Il fronte, di vetro colorato.**
                //
                // Gli stessi tre toni di prima — la luce a sinistra, il corpo,
                // il fianco girato via — ma velati: il blocco non e' piu' un
                // pieno di metallo, e' una lastra che lascia passare la
                // pagina. Quello che lo tiene in piedi come oggetto non e'
                // piu' il colore, sono gli spigoli: il piano di sopra chiaro,
                // il filo attorno, l'ombra del vicino.
                Positioned.fill(
                  top: _spessore,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.centerLeft,
                        end: Alignment.centerRight,
                        colors: [
                          metallo.fronteChiaro.withValues(alpha: 0.42),
                          metallo.fronteScuro.withValues(alpha: 0.30),
                          metallo.fianco.withValues(alpha: 0.42),
                        ],
                        stops: const [0, 0.72, 1],
                      ),
                      border: Border(
                        left: BorderSide(
                          color: metallo.alto.withValues(alpha: 0.55),
                        ),
                        right: BorderSide(
                          color: metallo.fianco.withValues(alpha: 0.55),
                        ),
                      ),
                    ),
                  ),
                ),
                // **Il piano di sopra**, piu' chiaro: e' la faccia che guarda
                // la luce, ed e' l'unica cosa che distingue un blocco da un
                // rettangolo. Senza, il podio e' piatto come un disegno.
                Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  height: _spessore,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      // Il piano resta il pezzo piu' coperto dei tre: e' lo
                      // spigolo su cui batte la luce, e su un blocco di vetro
                      // e' l'unica cosa che dice dove finisce il blocco e
                      // comincia l'aria.
                      color: metallo.alto.withValues(alpha: 0.85),
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(3),
                      ),
                    ),
                  ),
                ),
                // L'ombra che il blocco piu' alto getta su quello accanto. Sul
                // primo non c'e': niente lo sovrasta.
                if (!grande)
                  Positioned(
                    top: _spessore,
                    bottom: 0,
                    width: 10,
                    left: posto == 2 ? null : 0,
                    right: posto == 2 ? 0 : null,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: posto == 2
                              ? Alignment.centerRight
                              : Alignment.centerLeft,
                          end: posto == 2
                              ? Alignment.centerLeft
                              : Alignment.centerRight,
                          colors: [
                            Colors.black.withValues(alpha: 0.22),
                            Colors.transparent,
                          ],
                        ),
                      ),
                    ),
                  ),
                // Il numero, dentro il blocco e grande: e' il segno che si
                // legge da lontano, prima del nome e prima della cifra.
                Positioned.fill(
                  top: _spessore,
                  child: Center(
                    child: Text(
                      '$posto',
                      style: texts.displaySmall?.copyWith(
                        // Il numero si scurisce: su una lastra trasparente il
                        // tono di prima si confondeva con quello che passa
                        // sotto.
                        color: metallo.numero,
                        fontWeight: FontWeight.w800,
                        fontSize: grande ? 34 : 27,
                        height: 1,
                        shadows: [
                          Shadow(
                            color: Colors.white.withValues(alpha: 0.45),
                            offset: const Offset(0, 1.2),
                          ),
                        ],
                      ),
                    ),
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

/// Dal quarto in giu': una riga per uno, senza medaglie.
///
/// **Trasparente, e il rosso solo dove serve.** Le tessere piene erano
/// cinquanta rettangoli grigi in fila: tanta grafica per dire una cosa sola,
/// e quella cosa — chi sta sopra chi — l'ordine la diceva gia' da se'. Qui non
/// c'e' nessun riempimento, c'e' la pagina che si vede attraverso e un filo
/// sotto ogni riga. Quello che resta a fare il lavoro e' il rosso dell'app:
/// il numero di posizione e la cifra, cioe' esattamente le due cose per cui
/// uno apre una classifica.
///
/// **E la propria riga si accende.** Una classifica risponde a due domande —
/// chi sta davanti, e dove sto io — e la seconda senza un segno costringe a
/// leggere cinquanta nomi cercando il proprio. E' l'unica riga con un velo di
/// colore addosso: si trova prima di aver letto niente.
class _RigaClassifica extends ConsumerWidget {
  const _RigaClassifica({
    required this.riga,
    required this.posto,
    this.vittorie = false,
  });

  final LeaderRow riga;
  final int posto;
  final bool vittorie;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final texts = context.texts;
    final sonoIo =
        riga.userId.isNotEmpty &&
        riga.userId == ref.watch(currentUserIdProvider);

    return GestureDetector(
      onTap: riga.userId.isEmpty
          ? null
          : () => context.push(AppRoutes.userProfileOf(riga.userId)),
      behavior: HitTestBehavior.opaque,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.xs,
          vertical: AppSpacing.sm,
        ),
        decoration: BoxDecoration(
          // Il velo rosso c'e' su una riga sola in tutta la schermata, ed e'
          // quello che la fa trovare scorrendo.
          color: sonoIo ? palette.accentTint : Colors.transparent,
          borderRadius: sonoIo
              ? BorderRadius.circular(AppRadius.sm)
              : BorderRadius.zero,
          // Il filo che separa: sotto la propria riga non serve, ce l'ha gia'
          // il velo a dire dove finisce.
          border: sonoIo
              ? null
              : Border(bottom: BorderSide(color: palette.line)),
        ),
        child: Row(
          children: [
            // **Il numero e' rosso, ed e' la prima cosa della riga.** E' la
            // posizione: il motivo per cui questa schermata esiste.
            SizedBox(
              width: 30,
              child: Text(
                '$posto',
                textAlign: TextAlign.center,
                style: texts.labelMedium?.copyWith(color: palette.accent),
              ),
            ),
            const SizedBox(width: AppSpacing.xs),
            FriendAvatar(
              userId: riga.userId,
              username: riga.username,
              size: 32,
              fotoRiserva: riga.photoUrl,
            ),
            const SizedBox(width: AppSpacing.sm),
            // Il nome sopra, le gare sotto. Affiancati si contendevano lo
            // spazio con la cifra, e su un nome lungo qualcosa finiva
            // tagliato. Incolonnati ci stanno sempre tutti e due, e il conto
            // delle gare torna a essere quello che e': una precisazione, non
            // un dato alla pari.
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  TickedName(
                    userId: riga.userId,
                    text: sonoIo
                        ? '@${riga.username} · tu'
                        : '@${riga.username}',
                    tickSize: 12,
                    style: texts.labelMedium?.copyWith(
                      color: palette.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    vittorie
                        ? (riga.cents > 0
                              ? '${AppMoney.format(riga.cents)} vinti'
                              : 'senza premio')
                        : riga.count == 1
                        ? '1 gara'
                        : '${riga.count} gare',
                    style: texts.labelSmall?.copyWith(color: palette.textFaint),
                  ),
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            // La cifra e' la cosa che fa la classifica: rossa anche lei, ed e'
            // in fondo perche' e' li' che l'occhio arriva dopo il nome.
            Text(
              vittorie ? '${riga.count}' : AppMoney.format(riga.cents),
              style: texts.titleSmall?.copyWith(color: palette.accent),
            ),
          ],
        ),
      ),
    );
  }
}

/// Una classifica intera: il podio e la coda.
class _Classifica extends StatelessWidget {
  const _Classifica({
    required this.righe,
    required this.vuota,
    this.caricando = false,
    this.guasto = false,
    this.vittorie = false,
  });

  /// Se si contano le vittorie invece dei soldi.
  final bool vittorie;

  /// Fin dove arriva l'elenco sotto il podio.
  ///
  /// **Cinquanta, e non tutte.** Una classifica serve a rispondere a due
  /// domande — chi sta davanti, e dove sto io — e per la seconda cinquanta
  /// righe bastano: chi e' oltre il cinquantesimo non ha bisogno del numero
  /// preciso, ha bisogno di sapere che non c'e' ancora. Senza un tetto,
  /// l'elenco cresce quanto le gare chiuse e si scorre a vuoto — ed e' il modo
  /// piu' sicuro di far smettere di guardarla.
  static const int _quanti = 50;

  final List<LeaderRow> righe;

  /// Cosa dire quando non c'e' ancora nessuno.
  final String vuota;

  /// Se le righe stanno ancora arrivando: al posto del podio, la fiamma.
  final bool caricando;

  /// Se la lettura della classifica non e' riuscita.
  ///
  /// **Non e' una classifica vuota, e non si dice "ancora niente".** Quella
  /// frase promette che il podio si riempira' da solo; qui il podio c'e', e
  /// siamo noi a non riuscire a vederlo.
  final bool guasto;

  @override
  Widget build(BuildContext context) {
    if (caricando) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: AppSpacing.xxl),
        child: Center(child: FiammaCheGira()),
      );
    }

    if (righe.isEmpty) {
      if (guasto) {
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.xxl),
          child: Text(
            'Non riusciamo a leggere la classifica. Riprova fra poco.',
            style: context.texts.bodyMedium?.copyWith(
              color: context.palette.textSecondary,
            ),
          ),
        );
      }

      return EmptyState(title: 'Ancora niente', message: vuota);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        _Podio(righe: righe, vittorie: vittorie),
        if (righe.length > 3) ...[
          const SizedBox(height: AppSpacing.xl),
          // **Una parola sopra l'elenco.** Senza, le tessere sembrano
          // continuare il podio e il quarto posto pare un gradino mancato.
          // Con, si capisce che li' comincia un'altra cosa: la coda.
          Text(
            'DAL QUARTO IN GIÙ',
            style: context.texts.labelSmall?.copyWith(
              color: context.palette.textFaint,
              letterSpacing: 1.2,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          for (var i = 3; i < righe.length && i < _quanti; i++)
            _RigaClassifica(riga: righe[i], posto: i + 1, vittorie: vittorie),
        ],
      ],
    );
  }
}

/// La fila delle tre parole in cima.
///
/// Stessa faccia di quelle del party e del profilo: **un'app non insegna due
/// volte lo stesso gesto**. Chi ha gia' capito come si cambia scheda fra gli
/// amici qui non deve capire niente di nuovo.
class _Switch extends ConsumerWidget {
  const _Switch({required this.selected});

  final TrendView selected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final view in TrendView.values)
            Padding(
              padding: const EdgeInsets.only(right: AppSpacing.lg),
              child: GestureDetector(
                onTap: () => ref.read(trendViewProvider.notifier).state = view,
                behavior: HitTestBehavior.opaque,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      view.label,
                      style: context.texts.labelSmall?.copyWith(
                        color: view == selected
                            ? palette.textPrimary
                            : palette.textFaint,
                      ),
                    ),
                    const SizedBox(height: 4),
                    // Il filetto sotto la scelta: il colore da solo dice
                    // "questa e' diversa", non "questa e' quella aperta".
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      height: 1.5,
                      width: view == selected ? 20 : 0,
                      color: palette.accent,
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// **OGGI · SETTIMANA · SEMPRE**, sotto le quattro classifiche.
///
/// Piu' piccole e in pastiglia: sono una seconda scelta, che vale per
/// qualunque delle quattro. Per le missioni SEMPRE non c'e': le gare si
/// cancellano dopo due giorni, e la settimana e' il periodo piu' lungo che il
/// server fotografa.
class _SceltaDelPeriodo extends ConsumerWidget {
  const _SceltaDelPeriodo({required this.view, required this.scelto});

  final TrendView view;
  final PeriodoDiClassifica scelto;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final periodi = [
      for (final periodo in PeriodoDiClassifica.values)
        if (view != TrendView.missioni || periodo != PeriodoDiClassifica.sempre)
          periodo,
    ];

    return Wrap(
      spacing: AppSpacing.xs,
      children: [
        for (final periodo in periodi)
          GestureDetector(
            onTap: () =>
                ref.read(periodoClassificaProvider.notifier).state = periodo,
            behavior: HitTestBehavior.opaque,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.sm,
                vertical: 6,
              ),
              decoration: BoxDecoration(
                color: periodo == scelto
                    ? palette.textPrimary
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: periodo == scelto ? palette.textPrimary : palette.line,
                ),
              ),
              child: Text(
                periodo.label,
                style: context.texts.labelSmall?.copyWith(
                  fontSize: 10,
                  letterSpacing: 1.1,
                  color: periodo == scelto
                      ? palette.background
                      : palette.textSecondary,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// **Le missioni del periodo**: le piu' partecipate e le piu' popolari, una
/// sotto l'altra. Un tocco apre la gara, se c'e' ancora.
class _ClassificaMissioni extends StatelessWidget {
  const _ClassificaMissioni({
    required this.classifiche,
    required this.caricando,
    required this.guasto,
  });

  final ClassificheDelPeriodo classifiche;
  final bool caricando;
  final bool guasto;

  @override
  Widget build(BuildContext context) {
    if (caricando) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: AppSpacing.xxl),
        child: Center(child: FiammaCheGira()),
      );
    }

    if (classifiche.partecipate.isEmpty && classifiche.popolari.isEmpty) {
      return guasto
          ? Text(
              'Non riusciamo a leggere la classifica. Riprova fra poco.',
              style: context.texts.bodyMedium?.copyWith(
                color: context.palette.textSecondary,
              ),
            )
          : const EmptyState(
              title: 'Ancora niente',
              message:
                  'Appena qualcuno partecipa a una gara pubblica, le '
                  'missioni del periodo compaiono qui.',
            );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (classifiche.partecipate.isNotEmpty) ...[
          _TitoloMissioni('PIÙ PARTECIPATE'),
          for (final (i, missione) in classifiche.partecipate.take(5).indexed)
            _RigaMissione(missione: missione, posto: i + 1, fiamme: false),
          const SizedBox(height: AppSpacing.xl),
        ],
        if (classifiche.popolari.isNotEmpty) ...[
          _TitoloMissioni('PIÙ POPOLARI'),
          for (final (i, missione) in classifiche.popolari.take(5).indexed)
            _RigaMissione(missione: missione, posto: i + 1, fiamme: true),
        ],
      ],
    );
  }
}

class _TitoloMissioni extends StatelessWidget {
  const _TitoloMissioni(this.testo);

  final String testo;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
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

class _RigaMissione extends StatelessWidget {
  const _RigaMissione({
    required this.missione,
    required this.posto,
    required this.fiamme,
  });

  final MissioneInClassifica missione;
  final int posto;

  /// Se la cifra a destra sono le fiamme invece dei partecipanti.
  final bool fiamme;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final texts = context.texts;
    final sotto = [
      if (missione.autore.isNotEmpty) 'di @${missione.autore}',
      if (missione.vincitore.isNotEmpty) 'vinta da @${missione.vincitore}',
      if (missione.premio > 0) AppMoney.format(missione.premio) else 'gratis',
    ].join(' · ');

    return GestureDetector(
      onTap: missione.challengeId.isEmpty
          ? null
          : () =>
                context.push(AppRoutes.challengeDetailOf(missione.challengeId)),
      behavior: HitTestBehavior.opaque,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.xs,
          vertical: AppSpacing.sm,
        ),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: palette.line)),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 30,
              child: Text(
                '$posto',
                textAlign: TextAlign.center,
                style: texts.labelMedium?.copyWith(color: palette.accent),
              ),
            ),
            const SizedBox(width: AppSpacing.xs),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    missione.titolo,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: texts.labelMedium?.copyWith(
                      color: palette.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    sotto,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: texts.labelSmall?.copyWith(color: palette.textFaint),
                  ),
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  fiamme
                      ? Icons.local_fire_department_rounded
                      : Icons.people_alt_rounded,
                  size: 16,
                  color: palette.accent,
                ),
                const SizedBox(width: 4),
                Text(
                  '${fiamme ? missione.fiamme : missione.partecipanti}',
                  style: texts.titleSmall?.copyWith(color: palette.accent),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
