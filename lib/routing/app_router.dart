import 'package:crasy/core/constants/app_routes.dart';
import 'package:crasy/core/legal/legal_documents.dart';
import 'package:crasy/core/routing/swipe_back_page.dart';
import 'package:crasy/features/auth/presentation/pages/auth_page.dart';
import 'package:crasy/features/auth/presentation/pages/email_action_page.dart';
import 'package:crasy/features/auth/presentation/pages/verify_email_page.dart';
import 'package:crasy/features/auth/presentation/pages/verify_phone_page.dart';
import 'package:crasy/features/auth/presentation/providers/auth_providers.dart';
import 'package:crasy/features/challenges/presentation/pages/challenge_detail_page.dart';
import 'package:crasy/features/challenges/presentation/pages/create_challenge_page.dart';
import 'package:crasy/features/challenges/presentation/pages/missione_approvata_page.dart';
import 'package:crasy/features/challenges/presentation/pages/missione_in_revisione_page.dart';
import 'package:crasy/features/challenges/presentation/pages/participate_page.dart';
import 'package:crasy/features/challenges/presentation/pages/recently_ended_page.dart';
import 'package:crasy/features/friends/presentation/pages/find_friends_page.dart';
import 'package:crasy/features/friends/presentation/pages/following_page.dart';
import 'package:crasy/features/friends/presentation/pages/friends_page.dart';
import 'package:crasy/features/friends/presentation/pages/launch_duel_page.dart';
import 'package:crasy/features/friends/presentation/pages/who_you_know_page.dart';
import 'package:crasy/features/gioco/presentation/pages/sfide_page.dart';
import 'package:crasy/features/home/presentation/pages/home_page.dart';
import 'package:crasy/features/home/presentation/pages/splash_page.dart';
import 'package:crasy/features/inviti/domain/inviti.dart';
import 'package:crasy/features/inviti/presentation/pages/invita_amici_page.dart';
import 'package:crasy/features/legal/presentation/controllers/consent_controller.dart';
import 'package:crasy/features/legal/presentation/pages/consent_page.dart';
import 'package:crasy/features/notifications/domain/entities/app_notification.dart';
import 'package:crasy/features/notifications/presentation/pages/notifications_page.dart';
import 'package:crasy/features/onboarding/presentation/pages/onboarding_page.dart';
import 'package:crasy/features/onboarding/presentation/pages/permissions_page.dart';
import 'package:crasy/features/payments/presentation/pages/ledger_page.dart';
import 'package:crasy/features/payments/presentation/pages/payout_details_page.dart';
import 'package:crasy/features/payments/presentation/pages/tip_page.dart';
import 'package:crasy/features/payments/presentation/pages/wallet_page.dart';
import 'package:crasy/features/payments/presentation/pages/wallet_settings_page.dart';
import 'package:crasy/features/profile/domain/entities/user_profile.dart';
import 'package:crasy/features/profile/presentation/pages/public_profile_page.dart';
import 'package:crasy/features/profile/presentation/providers/user_profile_providers.dart';
import 'package:crasy/features/tutorial/presentation/pages/tutorial_page.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// Dove deve stare la sessione in questo momento.
///
/// Sono cinque porte in fila, e si passano in quest'ordine: **accesso**, poi
/// **email confermata**, poi **profilo con data di nascita**, poi **telefono**,
/// poi **i consensi**, poi l'app. Ognuna esiste per un motivo che ha a che fare
/// con i soldi in palio: senza un account non si sa chi vince, senza un indirizzo
/// vero non si sa dove mandarlo, e senza sapere quanti anni ha non si dovrebbe
/// chiedere a nessuno di uscire a fare qualcosa per vincerlo.
///
/// **I Termini si accettano una volta sola, quando ci si registra, prima di
/// creare l'account** (Apple, linea guida 1.2): li chiede il tasto "Registrati"
/// di `AuthPage`. La firma vale per l'account: chi esce e rientra, o entra da un
/// altro telefono, non li rivede. Vedi [pendingConsentProvider].
///
/// **La porta dei consensi vale per chi non ha firmato, e si riapre.** Un account
/// senza firma si ferma qui prima di entrare: un accesso fatto in passato non vale
/// come accettazione. E torna a chiudersi per tutti quando i testi legali cambiano
/// versione, perche' un'informativa nuova che nessuno ha mai visto non vale niente.
///
/// **Le regole sono le stesse per tutti gli account, senza eccezioni.** Qui
/// dentro non si guarda mai *chi* e' entrato per decidere dove mandarlo: Apple
/// boccia il codice che cambia strada per un account preciso (linea guida
/// 2.5.19). Il revisore rivede i Termini perche' il server gli toglie la firma,
/// non perche' l'app lo riconosca. Vedi `conformita_apple.md`.
final sessionLandingRouteProvider = Provider<String>((ref) {
  final authState = ref.watch(authStateProvider);
  final firmaInSospeso = ref.watch(pendingConsentProvider);

  if (authState is LoadingAuthState) {
    return AppRoutes.splash;
  }

  if (authState is! AuthenticatedAuthState) {
    return AppRoutes.auth;
  }

  if (!authState.user.emailVerified) {
    return AppRoutes.verifyEmail;
  }

  final profileState = ref.watch(currentUserProfileProvider);

  return profileState.when(
    loading: () => AppRoutes.splash,
    // Un profilo che non si riesce a leggere viene trattato come un profilo
    // che non c'e': l'onboarding e' l'unica schermata che sa ricrearlo.
    error: (_, _) => AppRoutes.onboarding,
    data: (profile) {
      if (profile == null || !profile.onboardingCompleted) {
        return AppRoutes.onboarding;
      }

      // Chi si e' registrato prima che la data di nascita esistesse ripassa
      // dall'onboarding: l'eta' non e' un campo che si possa lasciare vuoto.
      if (profile.birthDate == null) {
        return AppRoutes.onboarding;
      }

      // **Il numero di telefono, prima dei consensi.**
      //
      // Sta qui e non piu' avanti perche' e' un requisito di identita', non una
      // funzione: a decidere chi vince sono i voti, e sulle gare girano dei
      // soldi. Finche' iscriversi costa un indirizzo email — dieci secondi,
      // gratis, quanti se ne vogliono — cinque profili valgono cinque voti.
      //
      // Chi si e' registrato prima che questo muro esistesse ci ripassa una
      // volta sola.
      if (!profile.phoneVerified) {
        return AppRoutes.verifyPhone;
      }

      // Chi non ha mai accettato, e chi aveva accettato una versione che nel
      // frattempo e' stata sostituita.
      if (!profile.acceptedLegalVersion(LegalTexts.version)) {
        // La firma data per registrarsi sta arrivando al server, e fra un
        // istante il profilo lo dira': mostrare i consensi adesso vorrebbe dire
        // farli comparire e sparire a chi li ha appena accettati.
        return firmaInSospeso == null ? AppRoutes.consents : AppRoutes.splash;
      }

      // **Le quattro regole, una volta sola.** Senza, la prima schermata e' un
      // elenco di gare e nessuno ha detto cosa sono le fiamme, quante ne hai,
      // o chi decide chi vince: si scoprono sbagliando, e sbagliare qui vuol
      // dire bruciare una partecipazione che non torna fino a domani.
      if (!profile.tutorialSeen) {
        return AppRoutes.tutorial;
      }

      // **Chi conosci gia' qui, una volta sola.**
      //
      // Arriva subito dopo le regole, che e' il momento in cui uno ha appena
      // finito di iscriversi e non ha ancora niente davanti: un'app di sfide
      // fra amici, senza un amico, e' un elenco di sconosciuti. Non e' un muro
      // — si salta con un tocco — ma si passa di qui, perche' chi dovesse
      // cercarsela da solo non la troverebbe mai.
      // Dal browser si tira dritto **senza segnare niente**: la schermata non
      // avrebbe nessuna rubrica da leggere, e segnarla come vista vorrebbe
      // dire non mostrarla mai piu' nemmeno sul telefono, dove serve.
      // **I permessi, spiegati, prima di "chi conosci".** La schermata dei
      // contatti ha bisogno del permesso sui contatti: chiederlo qui, con le
      // altre due righe e il loro perche', vuol dire arrivarci con la
      // risposta gia' data. Solo al primo ingresso, come chi conosci.
      if (mostraIPermessi(profile)) {
        return AppRoutes.permissions;
      }

      if (!kIsWeb && !profile.contactsPromptSeen && _appenaIscritto(profile)) {
        return AppRoutes.whoYouKnow;
      }

      return AppRoutes.challenges;
    },
  );
});

/// **Il giorno in cui la schermata di chi conosci e' comparsa nell'app.**
///
/// Serve a non metterla davanti a chi c'era gia'. Quella schermata e' un pezzo
/// dell'iscrizione — "hai appena finito, ecco chi conosci" — e chi usa CRASY da
/// settimane se la vedrebbe arrivare un mattino dal nulla, come una richiesta
/// di permessi comparsa per conto suo: la risposta naturale e' no, e quel no
/// non si ripete mai piu'.
///
/// Chi c'era gia' la trova comunque, dal cassetto sul profilo, quando la cerca.
final _quandoEComparsa = DateTime.utc(2026, 9, 26);

/// Se questa persona passera' dalla schermata dei permessi.
///
/// Serve anche fuori dal router: chi **non** ci passera' — tutti gli iscritti
/// prima che esistesse — il permesso delle notifiche se lo deve vedere chiedere
/// altrove, o non glielo chiede nessuno e le notifiche non arrivano mai.
bool mostraIPermessi(UserProfile profile) =>
    !kIsWeb && !profile.permissionsSeen && _appenaIscritto(profile);

/// Chi si e' iscritto dopo che la schermata esiste.
///
/// Senza data di iscrizione si dice di no: sono i profili piu' vecchi, scritti
/// quando quel campo non c'era, e mostrare la schermata a loro e' esattamente
/// cio' che si sta evitando.
bool _appenaIscritto(UserProfile profile) {
  final quando = profile.createdAt;

  return quando != null && quando.isAfter(_quandoEComparsa);
}

/// Rotta senza animazione di ingresso.
///
/// Le schede sono rotte distinte, quindi go_router le tratterebbe come pagine
/// da impilare e le farebbe entrare da destra. Cambiare scheda deve sembrare
/// cambiare vista, non aprire una pagina nuova.
GoRoute _tabRoute(String path, Widget child, {LocalKey? key}) {
  return GoRoute(
    path: path,
    pageBuilder: (context, state) =>
        NoTransitionPage<void>(key: key ?? state.pageKey, child: child),
  );
}

/// La chiave dell'impalcatura con le quattro schede.
///
/// **E' la stessa per tutte e quattro**, ed e' cio' che rende possibile passare
/// da una scheda all'altra con il dito. Con una chiave per rotta — cioe' quello
/// che viene naturale — ogni cambio di scheda butta via l'impalcatura e ne
/// costruisce un'altra: non c'e' niente che resti in piedi abbastanza da poter
/// scorrere, e ogni scheda ricomincia da capo anche solo per averla sfiorata.
///
/// Con una chiave sola l'impalcatura resta la stessa e cambia solo quale scheda
/// sta mostrando, che e' esattamente cio' che succede quando si scorre.
const _homeShellKey = ValueKey<String>('impalcatura-schede');

/// Dove stava andando chi e' stato fermato all'ingresso.
///
/// **E' il pezzo che fa funzionare i link condivisi.** Qualcuno riceve il link
/// di una foto, lo apre, non ha un account: senza questo, dopo essersi
/// registrato atterrerebbe sulla home e la foto per cui e' venuto sarebbe da
/// ritrovare. Con questo, finita la registrazione si apre esattamente quella.
///
/// Sta in una variabile e non in un provider perche' il reindirizzamento di
/// go_router non e' il posto in cui si aggiorna lo stato dell'app: qui si
/// annota una cosa e la si consuma subito dopo.
String? _destinationBeforeLogin;

/// Una pagina che si apre sopra le schede.
///
/// **Si chiude tirandola via col dito dal bordo sinistro**, come su un
/// telefono, e su tutte le piattaforme — il gesto sta dentro `CupertinoPage`,
/// non nel tema. E' il gesto che tutti conoscono, non chiede niente a schermo,
/// e lascia l'intestazione vuota: la freccia in alto resta per chi la cerca,
/// ma non e' piu' l'unico modo di tornare indietro.
GoRoute _pushedRoute(
  String path,
  Widget Function(GoRouterState state) child, {
  List<RouteBase> routes = const [],
  bool swipeAnywhere = true,
}) {
  return GoRoute(
    path: path,
    // **Due modi di tornare indietro col dito, e si vedono tutti e due.**
    //
    // `SwipeBackPage` fa muovere la pagina sotto il dito da qualunque punto la
    // si prenda; `CupertinoPage` fa la stessa cosa ma solo dai venti punti
    // all'estrema sinistra. Il secondo resta dove c'e' qualcosa da perdere —
    // una foto appena scattata, una challenge scritta a meta' — perche' un
    // gesto largo quanto lo schermo la butterebbe via per un dito storto.
    pageBuilder: (context, state) => swipeAnywhere
        ? SwipeBackPage<void>(key: state.pageKey, child: child(state))
        : CupertinoPage<void>(key: state.pageKey, child: child(state)),
    routes: routes,
  );
}

/// Il campanello del router: suona quando cambia dove bisogna stare.
///
/// **Serve a non rifare il router.** `GoRouter` ha un modo suo per
/// riconsiderare la destinazione senza essere ricostruito — si chiama
/// `refreshListenable`, ed e' esattamente questo: un affare che sa solo dire
/// *e' cambiato qualcosa, riguarda dove siamo*.
class _CampanelloDelRouter extends ChangeNotifier {
  void suona() => notifyListeners();
}

/// Il router, **costruito una volta sola per tutta la vita dell'app**.
///
/// ## Il difetto che questo chiude
///
/// Prima questo provider guardava la destinazione di sessione, e il risultato
/// e' che a **ogni cambio di sessione nasceva un router nuovo**: uscire da un
/// account e entrare in un altro ne fabbricava uno di zecca, con la sua pila di
/// pagine vuota, mentre l'app stava ancora mostrando quelle del router di
/// prima. Si restava su una schermata che non apparteneva piu' a nessuno —
/// niente rispondeva, e l'unico modo di uscirne era chiudere e riaprire.
///
/// Non era un caso limite: succedeva **tutte le volte**, perche' cambiare
/// account e' precisamente la cosa che fa cambiare la destinazione.
///
/// Adesso il router e' uno e resta quello. Quando la destinazione cambia non si
/// ricostruisce niente: suona il campanello, e il router **riguarda da solo**
/// dove deve stare — che e' il lavoro per cui il `redirect` esiste. La
/// destinazione si legge li' dentro al momento del bisogno, non si cattura alla
/// nascita: catturata, resterebbe quella del primo avvio per sempre.
final goRouterProvider = Provider<GoRouter>((ref) {
  final campanello = _CampanelloDelRouter();

  ref.onDispose(campanello.dispose);

  // Non `watch`: guardare qui vorrebbe dire ricostruire il provider, cioe'
  // rifare il router — il difetto di prima. `listen` lascia il router dov'e' e
  // gli dice soltanto di riguardare.
  ref.listen(sessionLandingRouteProvider, (_, _) => campanello.suona());

  return GoRouter(
    initialLocation: AppRoutes.splash,
    refreshListenable: campanello,
    routes: [
      _tabRoute(AppRoutes.splash, const SplashPage()),
      _tabRoute(AppRoutes.auth, const AuthPage()),
      _tabRoute(AppRoutes.verifyEmail, const VerifyEmailPage()),
      // Il link dei messaggi. `mode` dice che operazione e', `oobCode` e' il
      // codice usa e getta: li scrive Firebase in coda all'indirizzo, e sono
      // tutto quello che serve.
      GoRoute(
        path: AppRoutes.emailAction,
        pageBuilder: (context, state) => NoTransitionPage<void>(
          key: state.pageKey,
          child: EmailActionPage(
            mode: state.uri.queryParameters['mode'] ?? '',
            code: state.uri.queryParameters['oobCode'] ?? '',
          ),
        ),
      ),
      // **Il link condiviso: si traduce e si sparisce.**
      //
      // Non ha una schermata sua. Arriva da fuori — WhatsApp, un messaggio —
      // porta con se' la gara e la foto, e l'unica cosa che deve fare e'
      // consegnarle alla schermata che esiste gia'. Con `redirect` non resta
      // niente nella pila: chi tocca la freccia indietro esce dall'app, invece
      // di trovarsi una pagina di passaggio che non ha mai chiesto.
      //
      // Senza i due pezzi si va sulle gare e basta: un link storpiato dal
      // programma di posta non deve portare a una schermata rotta.
      GoRoute(
        path: AppRoutes.sharedEntry,
        redirect: (context, state) {
          final gara = state.uri.queryParameters['g'] ?? '';
          final foto = state.uri.queryParameters['f'] ?? '';

          if (gara.isEmpty) {
            return AppRoutes.challenges;
          }

          final dove = AppRoutes.challengeDetailOf(gara);

          return foto.isEmpty
              ? dove
              : '$dove?foto=${Uri.encodeComponent(foto)}';
        },
      ),
      _tabRoute(AppRoutes.onboarding, const OnboardingPage()),
      _tabRoute(AppRoutes.verifyPhone, const VerifyPhonePage()),
      _tabRoute(AppRoutes.consents, const ConsentPage()),
      _tabRoute(AppRoutes.tutorial, const TutorialPage()),
      _tabRoute(AppRoutes.permissions, const PermissionsPage()),
      _tabRoute(AppRoutes.whoYouKnow, const WhoYouKnowPage()),
      for (final tab in AppRoutes.tabs)
        _tabRoute(tab, HomePage(location: tab), key: _homeShellKey),
      _pushedRoute(
        AppRoutes.challengeDetail,
        (state) =>
            ChallengeDetailPage(challengeId: state.pathParameters['id'] ?? ''),
        routes: [
          _pushedRoute(
            'partecipa',
            (state) =>
                ParticipatePage(challengeId: state.pathParameters['id'] ?? ''),
            swipeAnywhere: false,
          ),
        ],
      ),
      _pushedRoute(
        AppRoutes.launchDuel,
        (state) => LaunchDuelPage(friendId: state.uri.queryParameters['amico']),
        // **Qui dentro c'e' una fila di facce che scorre di lato.**
        //
        // Con lo scorrimento-per-tornare-indietro attivo su tutta la pagina, il
        // trascinamento orizzontale se lo prendeva la rotta: si provava a far
        // scorrere gli amici e tornava indietro la schermata. Con pochi amici
        // non si notava — ci stanno tutti a schermo — e dal quinto in poi gli
        // altri erano **irraggiungibili**.
        //
        // Spento qui, si torna indietro dal bordo sinistro come su
        // `ParticipatePage`, che ha lo stesso problema per lo stesso motivo.
        swipeAnywhere: false,
      ),
      _pushedRoute(
        AppRoutes.notifications,
        // `evidenzia` dice quale riga accendere: ci arriva chi ha toccato una
        // notifica sullo schermo bloccato, e ha in testa quella sola.
        (state) => NotificationsPage(
          evidenzia: state.uri.queryParameters['evidenzia'],
          // La sezione di partenza, per chi arriva da una push: la riga puo'
          // non essere ancora arrivata, la sezione si sa dal tipo.
          sezione: NotificationGroup.values
              .where((g) => g.name == state.uri.queryParameters['sezione'])
              .firstOrNull,
        ),
      ),
      // Gli amici non sono piu' una scheda: si aprono dal numero sul profilo,
      // e si chiudono col dito come tutte le pagine che stanno sopra.
      _pushedRoute(AppRoutes.friends, (state) => const FriendsPage()),
      _pushedRoute(AppRoutes.findFriends, (state) => const FindFriendsPage()),
      _pushedRoute(AppRoutes.following, (state) => const FollowingPage()),
      _pushedRoute(
        AppRoutes.createForFriends,
        (state) => const CreateChallengePage(forFriends: true),
      ),
      _pushedRoute(
        AppRoutes.userProfile,
        (state) => PublicProfilePage(userId: state.pathParameters['id'] ?? ''),
      ),
      _pushedRoute(
        AppRoutes.create,
        (state) => const CreateChallengePage(),
        swipeAnywhere: false,
      ),
      _pushedRoute(
        AppRoutes.missioneApprovata,
        (state) =>
            MissioneApprovataPage(propostaId: state.pathParameters['id'] ?? ''),
      ),
      _pushedRoute(
        AppRoutes.missioneInRevisione,
        (state) => const MissioneInRevisionePage(),
      ),
      _pushedRoute(
        AppRoutes.recentlyEnded,
        (state) => const RecentlyEndedPage(),
      ),
      _pushedRoute(AppRoutes.wallet, (state) => const WalletPage()),
      _pushedRoute(
        AppRoutes.walletSettings,
        (state) => const WalletSettingsPage(),
      ),
      _pushedRoute(AppRoutes.sfide, (state) => const SfidePage()),
      _pushedRoute(AppRoutes.ledger, (state) => const LedgerPage()),
      _pushedRoute(AppRoutes.tip, (state) => const TipPage()),
      _pushedRoute(AppRoutes.invita, (state) => const InvitaAmiciPage()),
      // **Il link d'invito: si annota il codice e si va alle gare.** Il codice
      // lo prende il controllo d'ingresso qui sotto, prima di qualunque muro:
      // chi arriva senza account ce l'ha gia' scritto quando si iscrive.
      GoRoute(
        path: AppRoutes.invitoInArrivo,
        redirect: (context, state) => AppRoutes.challenges,
      ),
      _pushedRoute(
        AppRoutes.payoutDetails,
        (state) => const PayoutDetailsPage(),
      ),
    ],
    redirect: (context, state) {
      final location = state.matchedLocation;

      // Si legge adesso, non alla nascita del router: e' la riga che fa
      // funzionare il cambio di account senza riavviare l'app.
      final landing = ref.read(sessionLandingRouteProvider);

      // **Il link dei messaggi passa comunque.** Chi arriva qui non ha una
      // sessione completa — di solito e' li' proprio per completarla — e
      // rimandarlo al muro della conferma vuol dire lasciarcelo per sempre: il
      // codice che apre quel muro e' nell'indirizzo da cui lo stiamo
      // portando via.
      if (location == AppRoutes.emailAction) {
        return null;
      }

      // Il codice d'invito arrivato con un link si annota subito, prima dei
      // muri: e' durante l'iscrizione che serve. Vedi `CodiceInvitoInArrivo`.
      if (location == AppRoutes.invitoInArrivo) {
        CodiceInvitoInArrivo.annota(state.uri.queryParameters['c']);
      }

      // Finche' una porta non e' passata, quella porta e' l'unico posto in cui
      // si puo' stare. Il controllo e' scritto una volta sola e vale per tutte:
      // splash, accesso, conferma dell'email e onboarding si comportano allo
      // stesso modo, e non c'e' modo di aggirarne una scrivendo un indirizzo a
      // mano.
      const gates = {
        AppRoutes.splash,
        AppRoutes.auth,
        AppRoutes.verifyEmail,
        AppRoutes.onboarding,
        AppRoutes.verifyPhone,
        AppRoutes.consents,
        AppRoutes.tutorial,
      };

      if (gates.contains(landing)) {
        // Si annota dove stava andando, con tutto quello che si porta dietro:
        // `?foto=` e' proprio la parte che conta, ed e' nella query.
        if (!gates.contains(location)) {
          _destinationBeforeLogin = state.uri.toString();
        }

        return location == landing ? null : landing;
      }

      // Da qui in giu' la sessione e' completa: le schermate d'ingresso non
      // hanno piu' niente da dire.
      if (gates.contains(location)) {
        final wanted = _destinationBeforeLogin;
        _destinationBeforeLogin = null;

        return wanted ?? AppRoutes.challenges;
      }

      return null;
    },
  );
});
