abstract final class AppRoutes {
  static const splash = '/';
  static const auth = '/auth';

  /// Il muro della conferma dell'email: si sta qui finche' non e' confermata.
  static const verifyEmail = '/verifica-email';

  /// Il muro del numero di telefono: **un account per persona**.
  static const verifyPhone = '/verifica-telefono';

  static const onboarding = '/onboarding';

  /// Dove porta il link dentro un nostro messaggio.
  ///
  /// **E' l'unica rotta che non chiede niente a nessuno.** Ci si arriva dal
  /// browser, con in mano un codice e nessuna sessione: fermare chi arriva qui
  /// davanti al muro della conferma vorrebbe dire lasciarcelo per sempre,
  /// perche' il codice che apre quel muro e' proprio quello che non gli
  /// abbiamo lasciato consegnare.
  static const emailAction = '/conferma';

  /// **Dove atterra un link condiviso da dentro CRASY.**
  ///
  /// `https://crasyapp.com/foto?g=<gara>&f=<foto>`: e' l'indirizzo che si manda
  /// su WhatsApp, e sul telefono lo apre l'app invece del browser — come fa
  /// TikTok. Chi l'app non ce l'ha resta sul sito, che quella foto la mostra
  /// lo stesso e offre gli store.
  ///
  /// **E' l'unico indirizzo di crasyapp.com che appartiene all'app.** La
  /// vetrina, l'informativa e il resto restano un sito: sta scritto nei due
  /// file di associazione, non qui.
  static const sharedEntry = '/foto';

  /// I consensi di chi ha un account e non li ha ancora accettati, o ha accettato
  /// una versione che nel frattempo e' cambiata: non si entra senza. Chi si
  /// registra li vede prima di creare l'account, dal tasto "Registrati".
  static const consents = '/consensi';

  /// Le quattro regole del gioco, una volta sola.
  static const tutorial = '/come-funziona';
  static const whoYouKnow = '/chi-conosci';
  static const findFriends = '/trova-amici';

  /// I permessi spiegati prima di chiederli, al primo ingresso.
  static const permissions = '/permessi';

  // --- Le tre schede ---------------------------------------------------------

  /// La home: le challenge aperte.
  static const challenges = '/challenges';

  /// Gli amici: le richieste da decidere e chi hai gia'.
  static const friends = '/amici';

  /// Chi seguo: l'altra meta' di [friends], che e' chi mi segue.
  static const following = '/seguiti';

  /// Cosa stanno combinando: le loro missioni, le loro foto in gara.
  static const friendsActivity = '/amici/attivita';

  /// I vincitori delle challenge concluse.
  static const winners = '/winners';

  static const profile = '/profile';

  // --- Le pagine che si aprono sopra le schede ------------------------------

  static const challengeDetail = '/challenge/:id';

  /// La campanella: cosa hanno fatto gli altri.
  static const notifications = '/notifiche';

  /// La lente: si cerca una challenge o una persona.
  ///
  /// E' una scheda in fondo, non una pagina che si apre: sta fra gli amici e i
  /// vincitori, che e' il posto in cui il pollice la cerca senza guardare.
  static const search = '/cerca';
  static const userProfile = '/utente/:id';
  static const participate = '/challenge/:id/partecipa';
  static const create = '/crea';

  /// **La missione approvata da una persona: si paga, e parte.**
  ///
  /// L'identificativo e' quello della proposta, perche' una gara ancora non c'e':
  /// nasce quando si preme il tasto. Ci porta l'avviso in campanella.
  static const missioneApprovata = '/missione/:id';

  static String missioneApprovataOf(String propostaId) =>
      '/missione/$propostaId';

  /// **Dove si torna da Stripe, sul sito, avendo pagato una missione in revisione.**
  static const missioneInRevisione = '/missione-in-revisione';

  /// I soldi vinti, e il modo di portarseli via.
  ///
  /// **Una schermata sua e non un riquadro nel profilo.** Il riquadro dice
  /// quanto, e va bene per guardare; prelevare e' l'unico momento in cui dei
  /// soldi veri escono da CRASY, ed e' la fine di tutto il giro. Merita di
  /// aprirsi.
  static const wallet = '/portafoglio';

  /// **Le impostazioni del portafoglio**: su quale conto arrivano i soldi, in
  /// quanto tempo, con che regole. Si apre dall'ingranaggio del portafoglio.
  static const walletSettings = '/portafoglio/impostazioni';

  /// **Le sfide: quelle di oggi, i traguardi, il livello.** Si apre dal
  /// riquadro del livello nel profilo, e dalla notifica di un livello nuovo.
  static const sfide = '/sfide';

  /// L'estratto conto: tutti i movimenti, anche quelli che il portafoglio non
  /// vede perche' passati dalla carta.
  static const ledger = '/movimenti';

  /// **Invita amici**: il codice personale, quanti ne hai portati, la
  /// promozione. Si apre dalle impostazioni del profilo.
  static const invita = '/invita';

  /// **Dove atterra un link d'invito**: `crasyapp.com/invito/?c=CODICE`. Non ha
  /// una schermata: annota il codice, che compare gia' scritto nell'iscrizione,
  /// e porta alle gare.
  static const invitoInArrivo = '/invito';

  /// La mancia: sostiene CRASY e, da dieci euro, da' il verificato.
  static const tip = '/mancia';

  /// Nome, data di nascita, codice fiscale e IBAN: quello che serve per
  /// mandare dei soldi a qualcuno.
  ///
  /// **Si arriva qui solo premendo "preleva".** Chiederli alla registrazione
  /// vorrebbe dire un modulo davanti alla porta a chi si e' iscritto per fare
  /// una foto assurda; finche' non ha vinto niente non servono a nessuno.
  static const payoutDetails = '/portafoglio/dati';

  /// Le gare appena chiuse, con la foto di chi ha vinto.
  ///
  /// **Una schermata sua, non una striscia in fondo a un'altra.** E' stata
  /// tutte e due le cose prima di finire qui: una terza scheda dentro la
  /// tendenza, dove la guardava solo chi era gia' convinto, e un pezzo in
  /// fondo alla home, dove arrivava dopo tutte le gare aperte — cioe' dopo che
  /// uno aveva gia' deciso. Quello che ha da dire e' una cosa sola e importa
  /// a chi sta decidendo: **qualcuno vince sul serio**. Merita di aprirsi
  /// quando la si chiede, e di essere tutta li' dentro.
  static const recentlyEnded = '/appena-finite';

  /// Il modulo per una missione riservata agli amici.
  ///
  /// **E' una rotta sua e non un parametro**, perche' e' una schermata diversa:
  /// il premio si sceglie fra gratis e almeno un euro, e il campo di gara non
  /// si sceglie affatto.
  static const createForFriends = '/crea/amici';

  /// Il modulo per **sfidare una persona sola**.
  ///
  /// Rotta sua, come quella del party e per la stessa ragione: e' un modulo
  /// diverso. Qui non si sceglie il premio — e' zero — ne' l'ambito, ne' la
  /// durata: si sceglie **chi**, e quello e' un campo che le altre due
  /// schermate non hanno.
  ///
  /// Con `?amico=<id>` in coda l'amico e' gia' scelto: ci si arriva cosi' dal
  /// profilo di qualcuno, dove la persona l'ha gia' indicata il dito.
  static const launchDuel = '/sfida';

  static String launchDuelWith(String friendId) => '/sfida?amico=$friendId';

  static String challengeDetailOf(String id) => '/challenge/$id';

  /// La gara con una foto aperta grande e i suoi commenti sopra: dove porta chi
  /// tocca un commento o una nomina.
  static String entryCommentsOf(String challengeId, String entryId) =>
      '/challenge/$challengeId?foto=${Uri.encodeComponent(entryId)}&commenti=1';

  static String userProfileOf(String id) => '/utente/$id';

  static String participateOf(String id) => '/challenge/$id/partecipa';

  /// Le schede in fondo, nell'ordine in cui compaiono.
  /// Le schede in fondo.
  ///
  /// Al secondo posto ci sono di nuovo gli amici, ma **non e' l'elenco che
  /// c'era prima**: e' quello che stanno facendo. La differenza e' tutta li'.
  /// Un elenco di nomi si guarda ogni tanto e non merita un posto nella barra;
  /// le gare che hanno lanciato e le foto con cui sono in gara adesso cambiano
  /// ogni giorno, e sono il motivo per riaprire l'app.
  ///
  /// L'elenco vero — le richieste da accettare, chi hai gia' — sta dietro
  /// [friends], che si apre da qui e dal numero sul profilo.
  static const tabs = <String>[
    challenges,
    friendsActivity,
    search,
    winners,
    profile,
  ];

  /// Le sole schermate raggiungibili senza una sessione completa.
  ///
  /// **Non si guarda niente senza aver fatto l'accesso.** Non e' una scelta di
  /// prodotto ma una conseguenza di cosa e' CRASY: qui girano soldi veri, si
  /// vota chi li vince, e si entra da maggiorenni. Nessuna di queste tre cose
  /// regge se chi guarda non ha un nome e un indirizzo confermato.
  ///
  /// Le foto che la gente manda sono di persone vere che si mettono in gioco:
  /// non stanno in una vetrina aperta a chiunque passi.
  static const openToEveryone = <String>{splash, auth};
}
