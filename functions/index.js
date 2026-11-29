'use strict';

const { onSchedule } = require('firebase-functions/v2/scheduler');
const { onCall, HttpsError } = require('firebase-functions/v2/https');
const {
  onDocumentCreated,
  onDocumentUpdated,
  onDocumentDeleted,
  onDocumentWritten,
} = require('firebase-functions/v2/firestore');
const { setGlobalOptions } = require('firebase-functions/v2');
const logger = require('firebase-functions/logger');
const admin = require('firebase-admin');
const vision = require('@google-cloud/vision');
const { avvisaChiLHaMandata, motivoDaiControlli } = require('./avvisi');
const { autoreDi } = require('./autori');
const { liberaLeFiamme } = require('./fiamme');
const { magazzinoDi, tuttiIMagazzini, miniaturaDi } = require('./magazzino');
const videoIntelligence = require('@google-cloud/video-intelligence');

admin.initializeApp();

const db = admin.firestore();

// **L'email di conferma la scriviamo e la mandiamo noi.** Vedi `posta.js`:
// l'indirizzo a cui portano i link di Firebase non si puo' cambiare su questo
// progetto, e girandoci intorno si e' arrivati a una soluzione migliore di
// quella che si voleva.
exports.mandaLaConferma = require('./posta').mandaLaConferma;
exports.mandaIlRecupero = require('./posta').mandaIlRecupero;

const posta = require('./posta');

/**
 * Il suono di CRASY: tre note che salgono, mezzo secondo.
 *
 * **Sono due nomi per la stessa cosa.** Su iPhone il file sta dentro il
 * pacchetto dell'app e si chiama con l'estensione; su Android e' una risorsa e
 * si chiama senza. Sbagliarne uno non da' nessun errore: suona quello di
 * sistema, e non lo si scopre finche' qualcuno non se ne accorge.
 *
 * Il file lo fabbrica `tool/suono_della_notifica.py`. Cambiando le tre note
 * li' dentro cambia il suono qui, senza toccare una riga di questo file.
 */
const SUONO_APPLE = 'crasy.wav';
const SUONO_ANDROID = 'crasy';

/**
 * **Il canale di Android in cui arriva ogni notifica.** Da Android 8 il suono
 * lo decide il canale, non il messaggio: lo crea l'app all'avvio, con dentro
 * `crasy.wav` — vedi `MainActivity.kt` — e il nome deve restare questo.
 */
const CANALE_ANDROID = 'crasy';

/** Il rosso di CRASY, che su Android colora l'icona della notifica. */
const ROSSO = '#FA0000';

/**
 * Il canale su cui ascoltano tutti i telefoni.
 *
 * **Serve a non pagare un annuncio a testa.** Mandare "c'e' una missione
 * nuova" a diecimila persone leggendo diecimila indirizzi vuol dire diecimila
 * letture e diecimila messaggi, ogni volta che qualcuno crea una gara. Su un
 * canale si manda **un messaggio solo**: chi e' iscritto lo riceve, e a tenere
 * l'elenco ci pensa Google.
 *
 * Vale solo per le cose che riguardano tutti — una missione nuova, la sfida
 * del giorno. Una fiamma sulla tua foto riguarda te, e quella continua a
 * viaggiare sul tuo indirizzo.
 */
const CANALE_DI_TUTTI = 'tutti';

/**
 * Manda un annuncio a tutti quanti.
 *
 * Non scrive niente nella campanella di nessuno, ed e' voluto: una riga per
 * persona sarebbe una scrittura per persona — il conto piu' salato che questa
 * app possa farsi — per dire una cosa che sta gia' in prima pagina. Qui
 * l'annuncio serve solo a far accendere lo schermo di chi non ha l'app aperta.
 */
/**
 * Oltre questo numero di telefoni, l'annuncio passa dal canale.
 *
 * **Sotto, si va a bussare a uno per uno.** Il canale costa un messaggio solo a
 * qualunque numero di persone, ma raggiunge **solo chi si e' iscritto** — e
 * iscriversi lo fa l'app, quindi solo chi ha una versione abbastanza nuova.
 * Bussare a uno per uno costa una lettura per telefono, che con dieci telefoni
 * e' niente e con diecimila e' il conto piu' salato dell'app.
 *
 * Finche' siamo in pochi vince il secondo modo, per una ragione che non ha a
 * che fare con i soldi: **funziona su tutte le versioni**, anche su quelle
 * gia' installate. Quando saremo in tanti, saranno tutti su versioni che si
 * iscrivono da sole, e si passera' al canale senza toccare niente.
 */
const TELEFONI_OLTRE_I_QUALI_CONVIENE_IL_CANALE = 2000;

async function annuncia(corpo, dati) {
  const messaggio = {
    notification: { title: 'CRASY', body: corpo },
    data: dati,
    apns: { payload: { aps: { sound: SUONO_APPLE, badge: 1 } } },
    android: {
      priority: 'high',
      notification: { sound: SUONO_ANDROID, color: ROSSO, channelId: CANALE_ANDROID },
    },
  };

  // Uno in piu' del limite: se arrivano tutti, vuol dire che ce n'e' almeno
  // uno oltre, e tanto basta per decidere senza contarli davvero.
  const telefoni = await db
    .collectionGroup('devices')
    .limit(TELEFONI_OLTRE_I_QUALI_CONVIENE_IL_CANALE + 1)
    .get();

  if (telefoni.size > TELEFONI_OLTRE_I_QUALI_CONVIENE_IL_CANALE) {
    await admin.messaging().send({ ...messaggio, topic: CANALE_DI_TUTTI });
    logger.info('annuncio dal canale', { corpo });

    return;
  }

  if (telefoni.empty) {
    logger.warn('annuncio senza nessuno a cui mandarlo', { corpo });

    return;
  }

  // **Lo stesso telefono, una volta sola.**
  //
  // Un indirizzo puo' comparire sotto due persone diverse: chi cambia account
  // senza uscire pulito lascia il proprio telefono scritto anche nella casella
  // di prima, e da quel momento e' registrato due volte. Per le notifiche
  // personali non e' un problema — sono di uno e vanno a uno — ma un annuncio
  // va a tutti, e senza questa riga quel telefono suona due volte per la stessa
  // cosa. E' il difetto che si vede subito e fa pensare che l'impianto sia
  // rotto, mentre sta solo facendo diligentemente quello che gli si era detto.
  //
  // Vince il primo che si incontra: l'altro e' una copia, e cancellare copie
  // che potrebbero essere ancora vive non e' compito di chi manda un annuncio.
  const perIndirizzo = new Map();

  for (const doc of telefoni.docs) {
    if (!perIndirizzo.has(doc.id)) {
      perIndirizzo.set(doc.id, doc);
    }
  }

  const unici = [...perIndirizzo.values()];
  const indirizzi = unici.map((doc) => doc.id);
  let inviate = 0;
  let fallite = 0;

  // A cinquecento per volta: e' il tetto di una spedizione sola.
  for (let inizio = 0; inizio < indirizzi.length; inizio += 500) {
    const pezzo = indirizzi.slice(inizio, inizio + 500);
    const esito = await admin
      .messaging()
      .sendEachForMulticast({ ...messaggio, tokens: pezzo });

    inviate += esito.successCount;
    fallite += esito.failureCount;

    // Gli indirizzi morti si tolgono qui come si tolgono nelle notifiche
    // personali: lasciandoli, ogni annuncio futuro prova a raggiungerli e
    // fallisce, e dopo qualche mese l'elenco e' fatto piu' di morti che di vivi.
    await Promise.all(
      esito.responses.map((risposta, i) => {
        const codice = risposta.error?.code || '';

        if (
          codice === 'messaging/registration-token-not-registered' ||
          codice === 'messaging/invalid-registration-token' ||
          codice === 'messaging/invalid-argument'
        ) {
          return unici[inizio + i].ref.delete();
        }

        return null;
      })
    );
  }

  logger.info('annuncio mandato', {
    corpo,
    inviate,
    fallite,
    // Quanti erano scritti due volte: se questo numero cresce, c'e' gente che
    // cambia account senza uscire pulito.
    doppioni: telefoni.size - unici.length,
  });
}

// I soldi stanno in un file a parte, e le sue funzioni si esportano da qui:
// tutto quello che tocca denaro si legge in un posto solo.
//
// **Restano spente finche' non si accendono di proposito.** Le funzioni dei
// pagamenti dichiarano due segreti di Stripe, e dichiararli obbliga il
// caricamento a interrogare Secret Manager: finche' quel servizio non e'
// attivo e le chiavi non ci sono, il tentativo fallisce — e con lui fallisce
// il caricamento di **tutte** le altre funzioni, comprese quelle che con i
// soldi non c'entrano niente. Una parte non finita che impedisce di pubblicare
// il resto e' una parte che va tenuta fuori.
//
// Si accendono cosi', il giorno in cui i pagamenti partono davvero:
//
//     firebase functions:secrets:set STRIPE_SECRET_KEY
//     firebase deploy --only functions --set-env-vars CRASY_PAYMENTS=on
//
// **E `payments` va dichiarato qui fuori, non dentro l'`if`.**
//
// Stava dentro, ed era un guasto vero che nessuno vedeva: `const` dentro un
// blocco vive solo in quel blocco, ma il modulo lo usa in altri tre punti —
// il rimborso di una gara senza partecipanti, il rimborso di una senza foto
// ammesse, e il pagamento del vincitore. A pagamenti spenti quel nome
// semplicemente **non esiste**, e la funzione che chiude le gare moriva con
// `payments is not defined` **nell'istante esatto in cui trovava una gara da
// chiudere**.
//
// Non si vedeva perche' il caso normale e' non trovarne nessuna: la funzione
// gira ogni pochi minuti, quasi sempre esce subito, e nei log restano
// centinaia di esecuzioni a buon fine e una riga rossa ogni tanto. Il risultato
// e' che **il server non ha mai chiuso una gara**: a chiuderle e' sempre stato
// il telefono del primo che apriva la schermata dei vincitori, cioe' la strada
// di riserva — quella che il giorno dei pagamenti veri si spegne da sola.
//
// Nullo quando i pagamenti sono spenti, e va bene cosi': non c'e' nessun soldo
// da restituire ne' da pagare, e i tre punti che lo usano ne tengono conto.

// Stessa regione del database: una funzione che scrive su Firestore va dove sta
// il database, altrimenti ogni scrittura fa un giro per mezzo mondo.
// **Il tetto alle istanze e' un tetto alla spesa, non alla velocita'.**
//
// Dieci copie in parallelo bastano largamente per il traffico di oggi. Serve
// contro il caso in cui qualcosa vada in circolo — una funzione che scrive un
// documento che risveglia la funzione stessa — dove senza tetto la fattura
// cresce finche' non se ne accorge qualcuno. Con il tetto, il peggio che
// succede e' che le notifiche arrivino qualche secondo dopo.
//
// Anche il tempo massimo e la memoria sono voci di spesa: si paga a
// millisecondi per gigabyte. Nessuna di queste funzioni ha niente da fare per
// mezzo minuto, e mezzo giga e' il doppio di quanto serva a mandare una
// notifica.
setGlobalOptions({
  region: 'europe-west8',
  maxInstances: 10,
  timeoutSeconds: 60,
  memory: '256MiB',
});

//
// **Adesso si carica sempre, e l'interruttore non c'e' piu'.**
//
// C'era, ed era una variabile d'ambiente: finche' le chiavi di Stripe non
// esistevano, caricare questo modulo avrebbe fatto fallire la pubblicazione di
// tutto il resto. Le chiavi adesso ci sono, e quell'interruttore si e'
// rivelato peggio del problema che risolveva — **pubblicava senza dire niente
// e lasciava fuori tutte e quattro le funzioni dei soldi**. Il motivo e' che
// Firebase esegue questo file una prima volta solo per scoprire quali funzioni
// esistono, e in quel passaggio il `.env` non c'e' ancora: la condizione era
// falsa, il file usciva pulito, e a schermo appariva un deploy riuscito.
//
// Un interruttore che spegne le cose in silenzio e' peggio di nessun
// interruttore. Quello vero, quello che conta, e' dalla parte dell'app:
// `--dart-define=CRASY_PAYMENTS`. Finche' quello e' spento nessun telefono
// chiama queste funzioni, ed esistere senza essere chiamate non costa niente.
const payments = require('./payments');

exports.startChallengePayment = payments.startChallengePayment;
exports.createChallengePaymentIntent = payments.createChallengePaymentIntent;
exports.stripeWebhook = payments.stripeWebhook;
exports.createPayoutOnboarding = payments.createPayoutOnboarding;
exports.withdrawWallet = payments.withdrawWallet;
exports.requestPayout = payments.requestPayout;
exports.payChallengeFromWallet = payments.payChallengeFromWallet;
// I premi vanno sul conto Stripe di chi vince: lo stato del conto, e il giro
// quotidiano che sposta la custodia rimasta indietro.
exports.statoConto = payments.statoConto;
exports.spostaLeCustodie = payments.spostaLeCustodie;
exports.linkContoStripe = payments.linkContoStripe;

// **Le missioni che partono da sole, finche' il fondo prepagato dura.**
// Vedi `salvadanaio.js`: una spinta per far partire il motore all'inizio, con
// un fondo, una data di fine e un interruttore.
exports.lanciaLeMissioni = require('./salvadanaio').lanciaLeMissioni;

// **Il gioco: traguardi, XP e livelli.** Vedi `gioco.js`:
// ogni trigger guarda un fatto vero (foto approvata, fiamma, amicizia,
// commento, vittoria) e lo conta una volta sola.
const gioco = require('./gioco');

exports.giocoFoto = gioco.giocoFoto;
exports.giocoFiamme = gioco.giocoFiamme;
exports.giocoAmici = gioco.giocoAmici;
exports.giocoCommenti = gioco.giocoCommenti;
exports.giocoVittorie = gioco.giocoVittorie;
exports.apriLeSfide = gioco.apriLeSfide;
exports.giocoSulProfilo = gioco.giocoSulProfilo;

// **Il trend del momento e le classifiche del giorno e della settimana.** Vedi
// `classifiche.js`: due funzioni a orario che scrivono in `classifiche/`, dove
// nessun telefono puo' scrivere.
const classifiche = require('./classifiche');

exports.calcolaLaTendenza = classifiche.calcolaLaTendenza;
exports.calcolaLeClassifiche = classifiche.calcolaLeClassifiche;

// **Il programma inviti: codici, inviti validi e la promozione.** Vedi
// `inviti.js`. La promozione nasce spenta e si accende dal pannello.
const inviti = require('./inviti');

exports.ilMioInvito = inviti.ilMioInvito;
exports.usaCodiceInvito = inviti.usaCodiceInvito;
exports.decidiGliInviti = inviti.decidiGliInviti;
exports.contaLaMissione = inviti.contaLaMissione;
exports.ricontrollaGliInviti = inviti.ricontrollaGliInviti;
exports.adminListMance = payments.adminListMance;
exports.adminListPayouts = payments.adminListPayouts;
exports.adminMarkPayoutPaid = payments.adminMarkPayoutPaid;
exports.cancelChallenge = payments.cancelChallenge;
exports.startTipPayment = payments.startTipPayment;
exports.createTipPaymentIntent = payments.createTipPaymentIntent;

// **Sta sotto `setGlobalOptions` per lo stesso motivo dell'amministrazione.**
// Messo in cima al file, le quattro funzioni dei soldi nascevano prima che la
// regione fosse scelta e finivano in `us-central1` — dove l'app non le cerca
// nemmeno, perche' chiama `europe-west8`. Pubblicate, esistenti, e
// irraggiungibili.

// **Le funzioni dell'amministratore, e si esportano qui sotto per un motivo.**
//
// `setGlobalOptions` vale per le funzioni **definite dopo** di lei: una
// chiamata a `require` messa in cima al file definirebbe quelle funzioni prima
// che la regione sia stata scelta, e finirebbero in `us-central1` — lontane dal
// database, e soprattutto **a un indirizzo diverso da quello che la dashboard
// chiama**. Un errore che si vede solo in produzione, come un rifiuto di rete
// senza spiegazione.
//
// Cosa proteggono e come sta scritto in `functions/admin.js`. In breve: il
// custom claim `admin` dentro il gettone firmato da Firebase, controllato
// **qui sul server** e non nella pagina, che di suo non legge niente.
const amministrazione = require('./admin');

exports.adminWhoAmI = amministrazione.adminWhoAmI;

// Il fondo delle missioni automatiche, per la pagina di amministrazione.
exports.adminFondo = amministrazione.adminFondo;
exports.adminFermaIlFondo = amministrazione.adminFermaIlFondo;
exports.adminLanciaDalFondo = amministrazione.adminLanciaDalFondo;
exports.adminSaltaLaProssima = amministrazione.adminSaltaLaProssima;
exports.adminRicaricaIlFondo = amministrazione.adminRicaricaIlFondo;
exports.adminImpostaIlFondo = amministrazione.adminImpostaIlFondo;
exports.adminAutoriDelFondo = amministrazione.adminAutoriDelFondo;
exports.adminUnisciIlFondo = amministrazione.adminUnisciIlFondo;
// Le regole del gioco (sfide, traguardi, livelli), dal pannello.
exports.adminRegoleDelGioco = amministrazione.adminRegoleDelGioco;
exports.adminListReports = amministrazione.adminListReports;
exports.adminResolveReport = amministrazione.adminResolveReport;
exports.adminOnline = amministrazione.adminOnline;
exports.adminCercaUtenti = amministrazione.adminCercaUtenti;
exports.adminImpostaVerificato = amministrazione.adminImpostaVerificato;
// Le foto scartate dal controllo automatico, e il tasto per rimetterle.
exports.adminFotoScartate = amministrazione.adminFotoScartate;
exports.adminRimettiFoto = amministrazione.adminRimettiFoto;
exports.adminRespingiRevisione = amministrazione.adminRespingiRevisione;

// **Le sospensioni**: la riattivazione a mano dal pannello, e quella
// automatica alla scadenza. Vedi `sospensioni.js`.
exports.adminRiattiva = require('./sospensioni').adminRiattiva;
exports.riattivaISospesi = require('./sospensioni').riattivaISospesi;

// **L'account della revisione di Apple torna con i Termini da firmare**, ogni
// mezz'ora, se la firma ha piu' di un'ora. Vedi `revisore.js`.
exports.rimettiITerminiAlRevisore = require('./revisore').rimettiITerminiAlRevisore;

// **Segnalazioni, blocchi, le 24 ore e il filtro sui testi.** Vedi
// `moderazione.js`. Sotto `setGlobalOptions`, per la stessa ragione delle altre.
const moderazione = require('./moderazione');

moderazione.collega({ mandaAUnaPersona, reasonsFromSafeSearch });

exports.segnalazioneArrivata = moderazione.segnalazioneArrivata;
exports.sollecitaLeSegnalazioni = moderazione.sollecitaLeSegnalazioni;
exports.bloccoArrivato = moderazione.bloccoArrivato;
exports.bloccoTolto = moderazione.bloccoTolto;
exports.filtraIlCommento = moderazione.filtraIlCommento;
exports.controllaIlProfilo = moderazione.controllaIlProfilo;

// **Chi si vede togliere una foto puo' chiedere che la riguardi una persona.**
// Vedi `revisioni.js`.
exports.chiediRevisione = require('./revisioni').chiediRevisione;
// Quanto resta davvero a CRASY di ogni incasso.
exports.adminGuadagni = amministrazione.adminGuadagni;

// **Le missioni nascono sul server, dopo il controllo.** Vedi `missioni.js`.
const missioni = require('./missioni');

exports.proponiMissione = missioni.proponiMissione;
exports.leggiLaMiaProposta = missioni.leggiLaMiaProposta;
exports.lanciaMissioneApprovata = missioni.lanciaMissioneApprovata;
exports.pulisciLeProposte = missioni.pulisciLeProposte;
exports.scadonoLeRevisioni = missioni.scadonoLeRevisioni;
exports.modificaMissione = missioni.modificaMissione;

// **Il pannello: tutto quello che la pagina di amministrazione vede e fa.**
exports.adminPannello = require('./pannello').adminPannello;


/**
 * Manda una notifica ai telefoni di una persona sola.
 *
 * **Stava dentro la funzione delle notifiche, e adesso serve a due.** Le
 * richieste di amicizia hanno bisogno esattamente di questo lavoro — trovare i
 * telefoni, mandare, buttare gli indirizzi morti — e copiarlo avrebbe voluto
 * dire due versioni della stessa cosa che si separano al primo cambiamento: si
 * corregge il suono in una e resta vecchio nell'altra.
 */
/**
 * **A quale interruttore risponde ogni tipo di notifica.**
 *
 * Gli interruttori sono otto, non venti: uno per ogni specie di notizia che
 * qualcuno potrebbe non voler sentire. Raggrupparli non e' pigrizia — una
 * schermata con un interruttore per ogni `kind` sarebbe un pannello di
 * controllo, e un pannello di controllo non lo configura nessuno: si scorre,
 * si chiude, e si finisce per spegnere tutto dalle impostazioni del telefono,
 * che e' l'unica cosa da cui non si torna piu' indietro.
 *
 * Questa tabella e' la copia di `NotificationTopic` nell'app. Sono due perche'
 * una sta sul telefono e l'altra sul server e non c'e' modo di averne una
 * sola; se si aggiunge un `kind` va aggiunto in tutti e due, e un `kind` che
 * manca qui vuol dire una notifica che **non si puo' spegnere**.
 *
 * `removed` non c'e' di proposito: non e' una notizia che si sceglie di
 * ricevere. Dice che una propria foto e' stata tolta da una gara con dei soldi
 * in palio, e lasciare che si possa zittire vorrebbe dire lasciare che
 * qualcuno resti dentro una gara in cui non e' piu' in corsa senza saperlo.
 */
const ARGOMENTO = {
  win: 'vittorie',
  // Il livello nuovo sta con le vittorie: chi le ha spente non vuole sentirsi
  // dire nemmeno questo.
  livello: 'vittorie',
  ended: 'vittorie',
  soloJudge: 'vittorie',
  pickWinner: 'vittorie',
  duel: 'sfide',
  duelAccepted: 'sfide',
  duelDeclined: 'sfide',
  duelCompleted: 'sfide',
  duelApproved: 'sfide',
  duelRejected: 'sfide',
  duelNoVerdict: 'sfide',
  partyMission: 'sfide',
  rival: 'rivali',
  participation: 'partecipazioni',
  fire: 'fiamme',
  comment: 'commenti',
  mention: 'commenti',
  friendRequest: 'amicizie',
  comeback: 'promemoria',
};

/**
 * Se questa persona ha chiesto di non ricevere notizie di questa specie.
 *
 * **Si guarda qui e non sul telefono**, e non e' un dettaglio: una scelta
 * applicata dall'app sarebbe una notifica che arriva, squilla, e viene nascosta
 * dopo. Il telefono squilla comunque, e la scelta non e' stata rispettata.
 *
 * Nel dubbio si manda. Se la lettura della preferenza non va a buon fine —
 * rete, permessi, qualunque cosa — l'errore meno grave e' una notifica di
 * troppo, non una vittoria che nessuno viene a sapere.
 */
async function vuoleSentire(userId, kind) {
  const argomento = ARGOMENTO[kind];

  if (!argomento) {
    return true;
  }

  try {
    const scelte = await db
      .collection('users')
      .doc(userId)
      .collection('private')
      .doc('notifiche')
      .get();

    return scelte.get(argomento) !== false;
  } catch (error) {
    logger.warn('preferenze non lette, si manda comunque', { userId, error });

    return true;
  }
}

async function mandaAUnaPersona(userId, corpo, dati) {
  // **Il filtro sta qui, davanti a tutto.** E' il punto da cui passa ogni
  // notifica di CRASY: metterlo dentro ogni singola funzione che ne scrive una
  // vorrebbe dire che la prossima funzione, quella che ancora non esiste, si
  // dimentichera' di chiederlo.
  if (!(await vuoleSentire(userId, dati.kind))) {
    logger.info('notifica non mandata: spenta dalle impostazioni', {
      userId,
      kind: dati.kind,
    });

    return;
  }

  // Gli indirizzi dei telefoni di questa persona. Senza nessun dispositivo
  // registrato non c'e' niente da fare: la notizia resta nel database e si
  // vedra' riaprendo l'app.
  const dispositivi = await db
    .collection('users')
    .doc(userId)
    .collection('devices')
    .get();

  const indirizzi = dispositivi.docs.map((doc) => doc.id);

  // **Uscire in silenzio qui era un buco nella diagnosi.**
  //
  // Senza questa riga, nei registri "non e' partita" e "e' partita e non aveva
  // nessuno a cui mandare" si assomigliano: in tutti e due i casi non c'e'
  // scritto niente. Sono pero' due problemi opposti — uno sta nell'app che non
  // scrive la notizia, l'altro nel telefono che non si e' registrato — e
  // cercarli alla cieca costa un pomeriggio.
  if (indirizzi.length === 0) {
    logger.warn('nessun dispositivo registrato', { userId, ...dati });

    return;
  }

  const esito = await admin.messaging().sendEachForMulticast({
    tokens: indirizzi,
    notification: { title: 'CRASY', body: corpo },
    // Serve all'app per sapere dove portare chi tocca la notifica.
    data: dati,
    apns: { payload: { aps: { sound: SUONO_APPLE, badge: 1 } } },
    android: {
      priority: 'high',
      notification: { sound: SUONO_ANDROID, color: ROSSO, channelId: CANALE_ANDROID },
    },
  });

  // **Gli indirizzi morti si cancellano subito.**
  //
  // Un telefono formattato, un'app disinstallata, un permesso revocato: da quel
  // momento l'indirizzo non risponde piu'. Lasciandolo li', ogni notifica
  // futura di quella persona prova a raggiungerlo e fallisce — e dopo qualche
  // mese l'elenco e' fatto piu' di morti che di vivi.
  const morti = [];

  esito.responses.forEach((risposta, i) => {
    const codice = risposta.error?.code || '';

    if (
      codice === 'messaging/registration-token-not-registered' ||
      codice === 'messaging/invalid-registration-token' ||
      codice === 'messaging/invalid-argument'
    ) {
      morti.push(indirizzi[i]);
    }
  });

  await Promise.all(
    morti.map((token) =>
      db
        .collection('users')
        .doc(userId)
        .collection('devices')
        .doc(token)
        .delete()
        .catch(() => {})
    )
  );

  logger.info('notifica mandata', {
    userId,
    ...dati,
    inviate: esito.successCount,
    fallite: esito.failureCount,
    ripulite: morti.length,
  });
}


/**
 * Guarda ogni foto appena arrivata, e decide se puo' stare in gara.
 *
 * **Questo controllo deve girare sul server e non sull'app**, e non e' una
 * questione di prestazioni: un controllo che gira sul telefono di chi carica e'
 * un controllo che chi carica puo' togliere. Qui la foto passa da SafeSearch di
 * Google Vision prima che qualcun altro possa vederla.
 *
 * La soglia e' severa sulla nudita': da `LIKELY` in su la foto non entra.
 *
 * **E guarda solo la nudita', non l'allusione.** Fino al 18 ottobre bastava
 * che SafeSearch trovasse una foto "allusiva" con certezza (`racy` a
 * `VERY_LIKELY`) per toglierla, con scritto "contenuto sessuale esplicito".
 * Ma per SafeSearch e' allusivo un costume, una palestra, una spiaggia, un
 * letto: delle nove foto tolte in automatico fino a quel giorno, sette avevano
 * la nudita' improbabile o soltanto possibile — due arrivavano da una gara che
 * si chiamava FITNESS TIME — e solo due l'avevano probabile davvero. Chi si
 * vedeva togliere la foto di un allenamento leggeva che era porno.
 *
 * Una foto rifiutata resta nel database con il suo stato, e non sparisce: serve
 * a poterla rivedere se qualcuno contesta, e a capire se il controllo sta
 * sbagliando troppo spesso.
 */
// SafeSearch distingue il nudo dal contenuto semplicemente allusivo: un
// costume, lo sport o la spiaggia possono essere `racy`, ma non sono vietati —
// e per questo `racy` qui non toglie piu' niente. Vedi sopra.
const BLOCKED_ADULT_LIKELIHOODS = new Set(['LIKELY', 'VERY_LIKELY']);
const BLOCKED_VIOLENCE_LIKELIHOODS = new Set(['LIKELY', 'VERY_LIKELY']);

function reasonsFromSafeSearch(safeSearch) {
  const reasons = [];
  if (BLOCKED_ADULT_LIKELIHOODS.has(safeSearch?.adult)) reasons.push('nudita/sesso');
  if (BLOCKED_VIOLENCE_LIKELIHOODS.has(safeSearch?.violence)) reasons.push('violenza');
  return reasons;
}

async function moderateVideo(uri) {
  const client = new videoIntelligence.v1.VideoIntelligenceServiceClient();
  const [operation] = await client.annotateVideo({
    inputUri: uri,
    features: ['EXPLICIT_CONTENT_DETECTION'],
  });
  const [result] = await operation.promise();
  const frames = result.annotationResults?.[0]?.explicitAnnotation?.frames || [];

  // **Un fotogramma dubbio non basta a togliere un video.** Se ne guarda
  // circa uno al secondo, e su venti secondi uno "probabile" capita anche a
  // un video innocuo — un movimento, una luce. Si toglie quando e' quasi certo
  // in un fotogramma, o probabile in almeno due.
  const certi = frames.filter((frame) => frame.pornographyLikelihood === 'VERY_LIKELY');
  const probabili = frames.filter((frame) => frame.pornographyLikelihood === 'LIKELY');

  return certi.length >= 1 || probabili.length >= 2;
}

/**
 * A quante gare si partecipa in un giorno: lo stesso numero di
 * `Challenge.livesPerDay` nell'app.
 */
const PARTECIPAZIONI_AL_GIORNO = 5;

/** Il motivo scritto su una partecipazione oltre il limite. Vedi `avvisi.js`. */
const MOTIVO_LIMITE = 'limite di partecipazioni del giorno';

/** Il motivo scritto quando l'indirizzo non e' quello del file controllato. */
const MOTIVO_FILE_DIVERSO = 'file diverso da quello dichiarato';

/**
 * Se quello che si vede e' davvero il file che si controlla: l'indirizzo della foto
 * deve portare a `storagePath`, e quello della miniatura alla sua miniatura.
 *
 * Gli indirizzi li da' Firebase (`.../v0/b/{magazzino}/o/{percorso}?...`), e l'app
 * sale le due con lo stesso nome: vedi `caricaFile` nell'app e `miniaturaDi`.
 */
function indirizziCoerenti(partecipazione) {
  const percorso = String(partecipazione.get('storagePath') || '');
  const foto = moderazione.fileDellIndirizzo(partecipazione.get('mediaUrl'));

  if (!foto || foto.percorso !== percorso) {
    return false;
  }

  const indirizzoMiniatura = String(partecipazione.get('thumbUrl') || '');

  if (!indirizzoMiniatura) {
    return true;
  }

  const miniatura = moderazione.fileDellIndirizzo(indirizzoMiniatura);

  return Boolean(miniatura) && miniatura.percorso === miniaturaDi(percorso);
}

/** La mezzanotte italiana del giorno in cui cade [data]. */
function inizioDelGiornoInItalia(data) {
  const giorno = new Intl.DateTimeFormat('en-CA', {
    timeZone: 'Europe/Rome',
  }).format(data);
  const ora = new Intl.DateTimeFormat('en-GB', {
    timeZone: 'Europe/Rome',
    hour: '2-digit',
    hourCycle: 'h23',
  });

  // D'inverno l'Italia e' un'ora avanti, d'estate due: vale quella delle due
  // che in Italia cade davvero a mezzanotte.
  for (const scarto of ['+01:00', '+02:00']) {
    const mezzanotte = new Date(`${giorno}T00:00:00${scarto}`);

    if (ora.format(mezzanotte) === '00') {
      return mezzanotte;
    }
  }

  return new Date(`${giorno}T00:00:00+01:00`);
}

/**
 * **Le cinque gare al giorno, contate anche qui.**
 *
 * Il conto lo faceva solo l'app: bastava una versione vecchia, o un invio
 * scritto a mano, per mandarne quante se ne voleva. Qui si contano le
 * partecipazioni della stessa persona dalla mezzanotte italiana fino a questa,
 * con le stesse eccezioni dell'app: **la sfida del giorno e le sfide mirate
 * non contano**, sono roba in piu'.
 *
 * Si contano solo quelle **arrivate prima**: se due partono insieme, passa la
 * quinta e resta fuori la sesta, qualunque delle due venga guardata per prima.
 */
async function oltreIlLimiteDelGiorno(snapshot) {
  const userId = String(snapshot.get('userId') || '');
  const quando = snapshot.get('createdAt');

  if (!userId || !quando || snapshot.get('isDuel')) {
    return false;
  }

  const garaDi = async (partecipazione) =>
    partecipazione.ref.parent.parent ?
      await partecipazione.ref.parent.parent.get() :
      null;

  if ((await garaDi(snapshot))?.get('isDaily')) {
    return false;
  }

  const prima = await db
    .collectionGroup('entries')
    .where('userId', '==', userId)
    .where(
      'createdAt',
      '>=',
      admin.firestore.Timestamp.fromDate(inizioDelGiornoInItalia(quando.toDate()))
    )
    .where('createdAt', '<', quando)
    .orderBy('createdAt', 'desc')
    .get();

  let contate = 0;

  for (const altra of prima.docs) {
    if (altra.id === snapshot.id || altra.get('isDuel')) {
      continue;
    }

    if ((await garaDi(altra))?.get('isDaily')) {
      continue;
    }

    contate += 1;
  }

  return contate >= PARTECIPAZIONI_AL_GIORNO;
}

/**
 * Controlla il file di una partecipazione e scrive l'esito.
 *
 * **Sta in una funzione sua perche' la chiamano in due**: il controllo che
 * parte appena la foto arriva, e il recupero che ripassa su quelle rimaste
 * indietro. Due copie della stessa regola sono due regole che al primo
 * cambiamento si dicono cose diverse — e qui "cose diverse" vuol dire una foto
 * vietata davanti a tutti.
 *
 * Torna `false` quando il controllo non e' riuscito: la partecipazione resta in
 * attesa, e chi ha chiamato decide se riprovare.
 */
async function controllaPartecipazione(snapshot, challengeId) {
  const storagePath = snapshot.get('storagePath');

  if (!storagePath) {
    logger.warn(`Partecipazione ${snapshot.id} senza file: rifiutata.`);
    await snapshot.ref.update({ moderation: 'rejected' });

    return true;
  }

  // Nel magazzino dove sta davvero: vedi `magazzinoDi`.
  const bucket = magazzinoDi(snapshot).name;
  const mediaKind = snapshot.get('mediaKind') || 'photo';
  const miniatura = moderazione.fileDellIndirizzo(snapshot.get('thumbUrl'));
  let reasons;

  try {
    const uri = `gs://${bucket}/${storagePath}`;

    if (!indirizziCoerenti(snapshot)) {
      // **Il controllo guarda il file, ma lo schermo mostra l'indirizzo.** Sono due
      // campi scritti dal telefono: con un telefono modificato bastava dichiarare un
      // file innocuo e un indirizzo qualunque, e la foto vera non la guardava nessuno.
      reasons = [MOTIVO_FILE_DIVERSO];
    } else if (await oltreIlLimiteDelGiorno(snapshot)) {
      // La sesta del giorno non si guarda nemmeno: e' fuori per il conto,
      // non per quello che mostra.
      reasons = [MOTIVO_LIMITE];
    } else if (mediaKind === 'video') {
      reasons = (await moderateVideo(uri)) ? ['nudita/sesso esplicito'] : [];
    } else {
      const client = new vision.ImageAnnotatorClient();
      const [result] = await client.safeSearchDetection(uri);
      reasons = reasonsFromSafeSearch(result.safeSearchAnnotation);

      // **E la miniatura e' un'altra foto.** E' quella che si vede negli elenchi, e
      // l'app la sale per conto suo: si guarda anche lei.
      if (reasons.length === 0 && miniatura) {
        const [copia] = await client.safeSearchDetection(
          `gs://${miniatura.magazzino}/${miniatura.percorso}`
        );
        reasons = reasonsFromSafeSearch(copia.safeSearchAnnotation);
      }
    }
  } catch (error) {
    // Se il controllo non riesce, la foto **resta in attesa**. Non si approva
    // per comodita': un guasto nostro non puo' diventare il motivo per cui una
    // foto vietata finisce davanti a tutti.
    //
    // Ma restare in attesa vuol dire **invisibile a tutti tranne a chi l'ha
    // mandata**, e senza nessuno che ripassi era per sempre: e' successo
    // davvero, con l'API dei video spenta sul progetto — ogni video mandato
    // restava li', e chi l'aveva mandato lo vedeva benissimo mentre per gli
    // altri non esisteva. Di qui il recupero qui sotto.
    logger.error(`Controllo fallito su ${snapshot.id}`, error);

    return false;
  }

  const rejected = reasons.length > 0;

  await snapshot.ref.update({
    moderation: rejected ? 'rejected' : 'approved',
    moderationReasons: reasons,
    moderatedAt: admin.firestore.FieldValue.serverTimestamp(),
  });

  // La foto va bene, ma il testo che ci sta sopra lo scrive chi la manda.
  if (!rejected) {
    await moderazione.controllaLaDidascalia(snapshot);
  }

  // Una foto rifiutata non deve contare fra i partecipanti: quel numero dice
  // quante persone sono in gara, e chi e' stato escluso in gara non c'e'.
  if (rejected) {
    await snapshot.ref.parent.parent.update({
      participantsCount: admin.firestore.FieldValue.increment(-1),
    });

    // Le fiamme che aveva preso tornano a chi gliele aveva date.
    await liberaLeFiamme(challengeId, snapshot.id);

    logger.warn(
      `Partecipazione ${snapshot.id} rifiutata: ${reasons.join(', ')}`
    );

    // **Anche qui l'autore lo deve sapere.** Il silenzio e' lo stesso di quello
    // delle segnalazioni, ed e' anzi peggiore: qui la foto non e' nemmeno mai
    // comparsa, quindi chi l'ha mandata crede di essere in gara e aspetta un
    // risultato che non puo' arrivare.
    await avvisaChiLHaMandata(
      String(snapshot.get('userId') || ''),
      challengeId,
      String(snapshot.get('challengeTitle') || ''),
      // Il perche', e che l'ha deciso il controllo automatico: chi la riceve
      // deve poter chiedere che la guardi una persona. Vedi `avvisi.js`.
      { motivo: motivoDaiControlli(reasons), automatico: true }
    );
  }

  return true;
}

exports.moderateEntryPhoto = onDocumentCreated(
  'challenges/{challengeId}/entries/{entryId}',
  async (event) => {
    const snapshot = event.data;

    if (!snapshot) {
      return;
    }

    await controllaPartecipazione(snapshot, event.params.challengeId);
  }
);

/**
 * Quanto aspettare prima di considerare una partecipazione "rimasta indietro".
 *
 * Il controllo normale dura pochi secondi. Dieci minuti sono abbastanza da non
 * ripassare mai su una che sta semplicemente lavorando, e pochi da non lasciare
 * mezza giornata invisibile una foto che invece va bene.
 */
const MINUTI_PRIMA_DI_RIPROVARE = 10;

/**
 * **Ripassa sulle partecipazioni rimaste in attesa.**
 *
 * Una foto in attesa la vede **solo chi l'ha mandata**: e' la scelta giusta —
 * un guasto nostro non puo' far comparire davanti a tutti una foto che nessuno
 * ha guardato — ma senza nessuno che ripassi diventa una condanna silenziosa.
 * Chi l'ha mandata la vede benissimo al suo posto, e per tutti gli altri non
 * esiste: non c'e' nessun segno, da nessuna parte, che qualcosa sia andato
 * storto.
 *
 * **E' successo davvero.** L'API che guarda i video non era mai stata accesa
 * sul progetto, quindi ogni video falliva il controllo e restava li' per
 * sempre. Nei log c'era una riga rossa; nell'app, niente.
 *
 * Mezz'ora e non cinque minuti: e' una rete di sicurezza, non la strada
 * principale — quella e' il controllo che parte con la foto e dura pochi
 * secondi. Una lettura ogni mezz'ora e' il prezzo di non perdere piu' nessuno
 * per strada.
 */
exports.retryStuckModeration = onSchedule(
  { schedule: 'every 30 minutes', timeoutSeconds: 540, memory: '512MiB' },
  async () => {
    const limite = admin.firestore.Timestamp.fromDate(
      new Date(Date.now() - MINUTI_PRIMA_DI_RIPROVARE * 60000)
    );

    const rimaste = await db
      .collectionGroup('entries')
      .where('moderation', '==', 'pending')
      .where('createdAt', '<', limite)
      .limit(20)
      .get();

    if (rimaste.empty) {
      return;
    }

    let riuscite = 0;

    for (const partecipazione of rimaste.docs) {
      // L'identificativo della gara non sta dentro il documento: e' il nome del
      // nonno, perche' le partecipazioni vivono sotto la gara.
      const challengeId = partecipazione.ref.parent.parent?.id || '';

      if (await controllaPartecipazione(partecipazione, challengeId)) {
        riuscite += 1;
      }
    }

    logger.info(
      `Riprovate ${rimaste.size} partecipazioni in attesa: ${riuscite} decise.`
    );
  }
);

/**
 * Assegna il premio alle challenge scadute.
 *
 * E' l'unica cosa che il client non puo' fare e che nessuno puo' fare a mano:
 * chiudere una gara con dei soldi in palio. La regola e' quella scritta nelle
 * challenge — **vince la foto con piu' voti allo scadere del tempo** — e viene
 * applicata qui, una volta sola, da chi ha l'ultima parola sui dati.
 *
 * Gira ogni cinque minuti e non a fine giornata: una challenge che si e' chiusa
 * un'ora fa e non ha ancora un vincitore e' una challenge che sembra rotta.
 */
/**
 * Quanto tempo si prende la chiusura prima di lasciar perdere e riprovare fra
 * cinque minuti.
 *
 * **Sotto il tetto della funzione, non uguale.** La funzione muore a 540
 * secondi, e morire a meta' di una gara vuol dire lasciarla mezza chiusa: il
 * vincitore proclamato e le foto dei perdenti li' a occupare spazio, o peggio.
 * Fermandosi a 480 si finisce sempre **la gara che si sta facendo** e si esce
 * puliti; quelle rimaste le prende la corsa dopo, che arriva fra cinque minuti.
 */
const QUANTO_TEMPO_HO = 480 * 1000;

/**
 * **Chiude subito una gara scaduta, per chi la sta guardando.**
 *
 * La spazzatrice passa ogni cinque minuti, e per un conto che deve girare da
 * solo va benissimo. Per chi sta con il telefono in mano no: la sirena suona,
 * la gara e' finita, e per qualche minuto non succede niente — nessun
 * vincitore, nessun tamburo, nessun avviso. Quei minuti sono esattamente il
 * momento in cui uno guarda, ed e' l'unico momento in cui l'app puo' dire "hai
 * vinto dei soldi": sprecarlo in un'attesa che sembra un guasto e' il peggior
 * uso possibile.
 *
 * Allora la chiusura si puo' **chiedere**. Chi apre una gara gia' scaduta e
 * ancora senza verdetto la fa chiudere adesso, e legge il risultato nello
 * stesso istante.
 *
 * ## Perche' non basta far passare la spazzatrice piu' spesso
 *
 * Perche' costa. Una corsa a vuoto e' comunque una lettura, e a ogni minuto
 * fanno quarantamila letture al mese per stare a guardare un elenco quasi
 * sempre vuoto — lo stesso conto che ci ha gia' morso una volta. Questa strada
 * costa solo **quando c'e' davvero qualcuno che guarda**, che e' l'unico
 * momento in cui la fretta serve.
 *
 * ## Cosa non puo' fare chi chiama
 *
 * Niente che non stia per succedere da solo. La gara deve essere **scaduta** e
 * **senza vincitore**: tutto il resto — chi vince, quanto prende, chi viene
 * avvisato — lo decide lo stesso codice della spazzatrice, con gli stessi dati.
 * Non si passa nessun verdetto, non si anticipa nessuna sirena. Al massimo si
 * chiede a CRASY di fare adesso il lavoro che avrebbe fatto fra poco.
 */
// Chiudere una gara vuol dire pagare il vincitore o rimborsare: servono le
// chiavi di Stripe. Senza, Stripe non risponde e i soldi restano fermi.
exports.closeChallengeNow = onCall({ secrets: [payments.STRIPE_SECRET_KEY, payments.STRIPE_PAYOUT_KEY] }, async (request) => {
  if (!request.auth) {
    throw new HttpsError('unauthenticated', 'Serve aver fatto l\'accesso.');
  }

  const challengeId = String(request.data?.challengeId || '');

  if (!challengeId) {
    throw new HttpsError('invalid-argument', 'Manca la gara.');
  }

  const riferimento = db.collection('challenges').doc(challengeId);
  const challenge = await riferimento.get();

  if (!challenge.exists) {
    throw new HttpsError('not-found', 'Questa gara non c\'e\'.');
  }

  // **Gia' chiusa: non si rifa'.** Non e' un errore — e' la corsa normale fra
  // due telefoni che aprono la stessa gara nello stesso momento, o fra un
  // telefono e la spazzatrice. Chi arriva secondo trova il lavoro fatto, e
  // deve sapere che va bene cosi'.
  const vincitore = challenge.get('winnerEntryId');

  if (vincitore !== null && vincitore !== undefined) {
    return { chiusa: false, motivo: 'gia-chiusa' };
  }

  const fine = challenge.get('endsAt');

  if (!fine || fine.toMillis() > Date.now()) {
    throw new HttpsError('failed-precondition', 'Questa gara non e\' finita.');
  }

  await closeChallenge(challenge);

  return { chiusa: true };
});

exports.closeExpiredChallenges = onSchedule(
  {
    schedule: 'every 5 minutes',
    // **Nove minuti, non uno.**
    //
    // Il valore di prima era quello globale: sessanta secondi. Bastavano con
    // dieci utenti e due gare al giorno; con cinquanta gare scadute nella
    // stessa corsa — ognuna con le sue partecipazioni da leggere, il vincitore
    // da proclamare, il premio da accreditare e le foto dei perdenti da
    // cancellare — la funzione veniva uccisa a meta'. Le gare dopo la prima o
    // la seconda restavano senza vincitore, e alla corsa successiva ricominciava
    // dalle stesse e moriva allo stesso punto.
    //
    // Il risultato era una cosa che non si vedeva da nessuna parte: **i
    // vincitori smettevano di essere proclamati**, in silenzio, proprio quando
    // l'app cominciava ad andare bene.
    timeoutSeconds: 540,
    memory: '512MiB',
    // **Le chiavi di Stripe, che qui mancavano.** Questa funzione paga i
    // vincitori e rimborsa le gare deserte: senza chiave Stripe rifiutava ogni
    // rimborso, e il premio di una gara senza partecipanti restava fermo.
    secrets: [payments.STRIPE_SECRET_KEY, payments.STRIPE_PAYOUT_KEY],
  },
  async () => {
  // **Si chiude appena la gara finisce.**
  //
  // A decidere chi vince sono le fiamme, e le fiamme si fermano alla sirena:
  // non c'e' niente da aspettare. C'e' stato un periodo in cui si aspettavano
  // ventiquattro ore perche' chi aveva messo i soldi potesse scegliere, ed era
  // un giorno intero di silenzio fra la fine e il verdetto.
  const deadline = admin.firestore.Timestamp.now();

  // Le candidate sono le challenge finite a cui non e' stato assegnato nessun
  // vincitore. `winnerEntryId` nullo e' il segno che la proclamazione non e'
  // stata fatta.
  const expired = await db
    .collection('challenges')
    .where('endsAt', '<=', deadline)
    .where('winnerEntryId', '==', null)
    .limit(50)
    .get();

  if (expired.empty) {
    return;
  }

  const cominciato = Date.now();
  let chiuse = 0;

  for (const challenge of expired.docs) {
    // **Si guarda l'orologio prima di cominciarne un'altra**, non durante.
    // Una gara si chiude tutta o non si comincia: e' l'unico modo di poter
    // essere uccisi senza lasciare niente a meta'.
    if (Date.now() - cominciato > QUANTO_TEMPO_HO) {
      logger.info(
        `Tempo finito: chiuse ${chiuse} di ${expired.size}, le altre alla ` +
          'prossima corsa.'
      );

      return;
    }

    await closeChallenge(challenge);
    chiuse += 1;
  }

  logger.info(`Chiuse ${chiuse} challenge.`);
  }
);

/**
 * Svuota le gare vecchie: documenti, partecipazioni, file.
 *
 * **Una gara chiusa smette di servire a qualcuno molto prima di smettere di
 * occupare spazio.** Chi voleva sapere chi ha vinto lo ha saputo il giorno
 * stesso; da li' in poi restano soltanto documenti da leggere in ogni query e
 * megabyte da pagare ogni mese. Dopo due giorni si buttano.
 *
 * Le due ore devono essere le stesse dei due giorni scritti nell'app —
 * `Challenge.winnersWindow` — e per un motivo preciso: se qui fosse piu' corto,
 * la schermata dei vincitori mostrerebbe gare i cui file sono gia' spariti,
 * cioe' rettangoli grigi al posto delle foto di chi ha vinto.
 *
 * **Non si tocca una gara con i soldi ancora fermi in cassa.** `held` vuol dire
 * che qualcuno ha pagato e nessuno ha ancora incassato: cancellarla vorrebbe
 * dire perdere le tracce di soldi veri. Restano li' finche' la chiusura non le
 * ha sistemate, e a quel punto il giro dopo se le prende.
 */
const PURGE_AFTER_HOURS = 48;

// **Non e' mai partita fino al 18 ottobre**, e nessuno se n'era accorto: la
// ricerca qui sotto chiedeva un indice che non esisteva, e ogni ora finiva in
// un errore nei registri. Nessuna gara veniva mai ripulita, e il magazzino
// teneva tutte le foto di tutte le gare — trecento megabyte dopo due mesi.
// L'indice adesso sta in `firestore.indexes.json`.
exports.purgeOldChallenges = onSchedule(
  { schedule: 'every 60 minutes', timeoutSeconds: 540, memory: '512MiB' },
  async () => {
  const cutoff = admin.firestore.Timestamp.fromMillis(
    Date.now() - PURGE_AFTER_HOURS * 60 * 60 * 1000,
  );
  const cominciato = Date.now();

  // Un certo numero per volta, e ci si ferma prima che il tempo finisca: una
  // gara si ripulisce tutta o non si comincia. Il giro dopo riparte da dove
  // questo si e' fermato.
  const old = await db
    .collection('challenges')
    .where('purgedAt', '==', null)
    .where('endsAt', '<=', cutoff)
    .limit(100)
    .get();

  if (old.empty) {
    return;
  }

  let challenges = 0;
  let files = 0;

  for (const challenge of old.docs) {
    if (Date.now() - cominciato > 7 * 60 * 1000) {
      logger.info('Tempo finito: le altre gare al prossimo giro.');

      break;
    }

    if (challenge.get('prizeStatus') === 'held') {
      logger.warn(
        `Challenge ${challenge.id} scaduta con i soldi ancora in cassa: non la cancello.`,
      );
      continue;
    }

    const entries = await challenge.ref.collection('entries').limit(500).get();

    // **La foto che ha vinto non si tocca.**
    //
    // E' il trofeo: sta nella bacheca di chi ha vinto e in quella di chi ha
    // commissionato la gara, e cancellarla vorrebbe dire togliere a una persona
    // l'unica prova di aver preso dei soldi qui dentro. Si tiene **una foto per
    // gara** invece di quaranta, che e' il novantasette per cento di magazzino
    // risparmiato lo stesso.
    const winnerEntryId = challenge.get('winnerEntryId') || '';

    // **L'ultima occasione per salvare il trofeo.**
    //
    // Da qui in poi le partecipazioni non esistono piu', e con loro l'unico
    // posto da cui si possa ancora leggere **quale** foto ha vinto. Le gare
    // chiuse da una versione precedente di `closeChallenge` non se la sono
    // portata dietro — scriveva solo chi aveva vinto, non con cosa — e
    // finivano nella bacheca come cornici dorate vuote.
    //
    // Si ricopia adesso, se manca. Non e' un ripiego da togliere: e' la rete
    // sotto, e costa una scrittura sulle sole gare a cui quel campo manca.
    if (winnerEntryId && !challenge.get('winnerMediaUrl')) {
      const vincitrice = entries.docs.find((doc) => doc.id === winnerEntryId);

      if (vincitrice && vincitrice.get('mediaUrl')) {
        await challenge.ref.update({
          winnerUsername: vincitrice.get('authorName') || '',
          winnerMediaUrl: vincitrice.get('mediaUrl') || '',
          winnerMediaKind: vincitrice.get('mediaKind') || 'photo',
          winnerVotes: vincitrice.get('votes') || 0,
        });

        logger.info(`Challenge ${challenge.id}: trofeo recuperato prima della pulizia.`);
      }
    }

    for (const entry of entries.docs) {
      const path = entry.get('storagePath');

      if (path && entry.id !== winnerEntryId) {
        try {
          await magazzinoDi(entry).file(path).delete({ ignoreNotFound: true });
          files++;
        } catch (error) {
          logger.warn(`Non ho potuto cancellare ${path}.`, error);
        }
      }

      await entry.ref.delete();
    }

    // **E poi la cartella intera, tranne la foto che ha vinto.** Le
    // partecipazioni dicono dove sta la loro foto, ma non la miniatura, ne' i
    // file dei tentativi andati male: restavano li' per sempre. Si guarda la
    // cartella della gara in tutti e due i magazzini e si tiene soltanto il
    // trofeo — la foto vincitrice e la sua miniatura.
    files += await svuotaLaCartella(challenge);

    // **La gara non si cancella piu': e' diventata il trofeo.**
    //
    // Il documento e' piccolo — poche righe di testo — e dentro ci sono il
    // titolo, il premio, chi ha vinto e l'indirizzo della foto. A pesare erano
    // le foto, e quelle se ne sono andate. Si segna il giro dello spazzino,
    // cosi' la prossima volta non ripassa da qui: senza questa riga il filtro
    // ripescherebbe sempre le stesse venti gare gia' svuotate, e quelle nuove
    // non arriverebbero mai in cima alla fila.
    await challenge.ref.update({
      purgedAt: admin.firestore.FieldValue.serverTimestamp(),
    });
    challenges++;
  }

  logger.info(`Svuotate ${challenges} challenge vecchie e ${files} file.`);
});

/**
 * Cancella tutto quello che sta nella cartella di una gara, in ogni
 * magazzino, **tranne la foto che ha vinto** e la sua miniatura. Torna quanti
 * file ha cancellato. Non lancia: un file rimasto e' meno grave di una
 * pulizia che si ferma a meta'.
 */
async function svuotaLaCartella(challenge) {
  const daTenere = new Set();
  const trofeo = String(challenge.get('winnerMediaUrl') || '').match(
    /\/v0\/b\/[^/]+\/o\/([^?]+)/
  );

  if (trofeo) {
    const percorso = decodeURIComponent(trofeo[1]);

    daTenere.add(percorso);
    daTenere.add(miniaturaDi(percorso));
  }

  let cancellati = 0;

  for (const magazzino of tuttiIMagazzini()) {
    try {
      const [file] = await magazzino.getFiles({
        prefix: `entries/${challenge.id}/`,
      });

      for (const voce of file) {
        if (daTenere.has(voce.name)) {
          continue;
        }

        await voce.delete({ ignoreNotFound: true });
        cancellati++;
      }
    } catch (error) {
      logger.warn(`Cartella di ${challenge.id} non svuotata in ${magazzino.name}.`, error);
    }
  }

  return cancellati;
}

/**
 * Quanto tempo ha chi ha lanciato una sfida mirata per dire se vale.
 *
 * **Si conta dalla foto, non dalla scadenza della sfida.** Chi la fa all'ultimo
 * minuto non deve poter mettere l'altro davanti a un giudizio da dare in dieci
 * secondi: le ventiquattro ore della sfida sono di chi la deve fare, queste
 * sono di chi la deve guardare.
 */
const ORE_PER_GIUDICARE = 24 * 60 * 60 * 1000;

/** Quanto aspetta una missione con un solo partecipante il giudizio del creatore. */
const ORE_PER_IL_SOLO = 48 * 60 * 60 * 1000;

/** Dice a chi ha lanciato la missione che tocca a lui decidere. */
async function avvisaIlCreatoreDelSolo(challenge, entry) {
  const creatore = await autoreDi(challenge);

  if (!creatore) {
    return;
  }

  try {
    await db
      .collection('users')
      .doc(creatore)
      .collection('notifications')
      .doc('solo_' + challenge.id)
      .set({
        kind: 'soloJudge',
        actorId: entry.get('userId') || '',
        actorUsername: entry.get('authorName') || '',
        challengeId: challenge.id,
        challengeTitle: challenge.get('title') || '',
        createdAt: admin.firestore.FieldValue.serverTimestamp(),
      });
  } catch (error) {
    logger.error('avviso al creatore del solo non partito', { challenge: challenge.id, error });
  }
}

/** Dice a chi ha lanciato una missione fra amici che tocca a lui scegliere. */
async function avvisaIlCreatoreDellaScelta(challenge) {
  const creatore = await autoreDi(challenge);

  if (!creatore) {
    return;
  }

  try {
    await db
      .collection('users')
      .doc(creatore)
      .collection('notifications')
      .doc('scegli_' + challenge.id)
      .set({
        kind: 'pickWinner',
        actorId: '',
        actorUsername: '',
        challengeId: challenge.id,
        challengeTitle: challenge.get('title') || '',
        createdAt: admin.firestore.FieldValue.serverTimestamp(),
      });
  } catch (error) {
    logger.error('avviso di scelta non partito', { challenge: challenge.id, error });
  }
}

/**
 * **Il creatore decide chi ha vinto.**
 *
 * Solo lui, solo mentre la missione aspetta il suo giudizio, una volta. Con un
 * partecipante solo dice si' o no (`vale`); in una missione fra amici con piu'
 * foto sceglie quale (`entryId`), oppure dice che non ha vinto nessuno.
 */
exports.giudicaIlSolo = onCall({ secrets: [payments.STRIPE_SECRET_KEY, payments.STRIPE_PAYOUT_KEY] }, async (request) => {
  if (!request.auth) {
    throw new HttpsError('unauthenticated', "Serve aver fatto l'accesso.");
  }

  const challengeId = String(request.data?.challengeId || '');
  const vale = request.data?.vale === true;
  const scelta = String(request.data?.entryId || '');
  const challenge = await db.collection('challenges').doc(challengeId).get();

  if (!challengeId || !challenge.exists) {
    throw new HttpsError('not-found', "Questa missione non c'e'.");
  }

  if ((await autoreDi(challenge)) !== request.auth.uid) {
    throw new HttpsError('permission-denied', 'Decide solo chi ha lanciato la missione.');
  }

  const chiusa = challenge.get('winnerEntryId');

  if (!challenge.get('attesaGiudizio') || (chiusa !== null && chiusa !== undefined)) {
    return { giudicata: false, motivo: 'non-in-attesa' };
  }

  // La foto scelta deve essere in gara davvero, e ammessa: si stanno
  // assegnando dei soldi.
  if (vale && scelta) {
    const foto = await challenge.ref.collection('entries').doc(scelta).get();

    if (!foto.exists || foto.get('moderation') === 'rejected') {
      throw new HttpsError('failed-precondition', 'Questa foto non e\' in gara.');
    }
  }

  await closeChallenge(challenge, {
    giudizio: vale ? 'vale' : 'nonvale',
    scelta: vale ? scelta : '',
  });

  return { giudicata: true };
});

/**
 * Chiude una sfida mirata, che **non si chiude come le altre gare**.
 *
 * Su ogni altra gara vince chi ha piu' fiamme. Qui c'e' un partecipante solo, e
 * quella regola vorrebbe dire che vince chiunque abbia mandato qualcosa: un
 * video nero su una sfida che diceva "balla in mezzo alla piazza" verrebbe
 * proclamato vincitore dal sistema, in silenzio, senza che nessuno l'abbia
 * guardato. E' esattamente la cosa che questo pezzo esiste per impedire.
 *
 * A dire se vale e' chi l'ha lanciata, dall'app, e quando lo fa la sfida si
 * chiude **nello stesso istante** — qui non ci arriva nemmeno. Qui ci arrivano
 * solo le sfide finite in un altro modo:
 *
 * - non l'ha fatta (rifiutata, o tempo finito): si chiude senza vincitore;
 * - l'ha fatta e nessuno l'ha giudicata entro un giorno: si chiude senza
 *   vincitore, ma **scritto in un altro modo** — `expired` invece di
 *   `rejected`, perche' il silenzio di chi doveva guardare non e' una
 *   bocciatura di chi ha fatto il lavoro, e chi legge deve poter distinguere
 *   le due cose.
 *
 * Torna `false` quando non c'e' ancora niente da fare: la sfida resta aperta e
 * la prossima corsa ripassera' di qui.
 */
async function chiudiLaSfidaMirata(challenge) {
  const stato = challenge.get('duelStatus') || 'pending';
  const verdetto = challenge.get('duelVerdict') || '';

  // Gia' giudicata: l'app ha scritto tutto, vincitore compreso. Se siamo qui
  // vuol dire che il verdetto c'e' ma la chiusura non e' arrivata — si chiude,
  // senza toccare il verdetto di nessuno.
  if (verdetto) {
    // Il vincitore, se c'e', l'ha gia' scritto chi ha giudicato: qui non si
    // cancella. Si chiude e basta — e si sistemano i soldi, se nessuno l'ha
    // ancora fatto (sfide giudicate dall'app prima che il giudizio passasse
    // di qui).
    if (challenge.get('winnerEntryId') === null || challenge.get('winnerEntryId') === undefined) {
      await challenge.ref.update({ winnerEntryId: '' });
    }
    await sistemaISoldiDellaSfida(challenge.id);

    return true;
  }

  if (stato === 'completed') {
    const risposta = challenge.get('respondedAt');
    const quando = risposta ? risposta.toMillis() : 0;

    if (quando && Date.now() - quando < ORE_PER_GIUDICARE) {
      // La foto e' arrivata da poco: chi ha lanciato la sfida ha ancora tempo
      // per guardarla. Non si tocca niente.
      return false;
    }

    // **Con dei soldi in palio, il silenzio non puo' costare a chi ha fatto
    // il lavoro.** Se chi ha lanciato la sfida non la guarda entro un giorno,
    // il premio va a chi l'ha fatta: altrimenti bastava sparire per riavere
    // indietro i soldi. Senza premio resta com'era: chiusa senza vincitore.
    if (challenge.get('prizeStatus') === 'held') {
      await scriviIlVincitoreDelDuello(challenge, 'expired');
      await sistemaISoldiDellaSfida(challenge.id);

      // **E lo si dice a tutti e due.** Prima il premio arrivava in silenzio:
      // chi aveva fatto la sfida non sapeva di aver vinto finche' non andava a
      // guardare, e chi l'aveva lanciata non sapeva che la sfida era chiusa.
      const fatta = await challenge.ref
        .collection('entries')
        .doc(String(challenge.get('targetUserId')))
        .get();

      await avvisaCheEFinita(challenge, fatta.exists ? [fatta] : []);
      logger.info(`Sfida ${challenge.id}: nessun giudizio, premio a chi l'ha fatta.`);

      return true;
    }

    await challenge.ref.update({
      duelVerdict: 'expired',
      winnerEntryId: '',
    });

    await avvisaSfidaSenzaGiudizio(challenge);
    logger.info(`Sfida ${challenge.id} chiusa senza giudizio.`);

    return true;
  }

  // Rifiutata, o mai fatta: non c'e' nessuna foto e non c'e' niente da
  // giudicare. Si segna chiusa per non ricontrollarla ogni cinque minuti. I
  // soldi tornano a chi li aveva messi, tutti: non e' colpa sua se l'amico
  // ha detto di no o non ha fatto in tempo.
  await challenge.ref.update({ winnerEntryId: '' });
  await sistemaISoldiDellaSfida(challenge.id);
  logger.info(`Sfida ${challenge.id} chiusa senza partecipazione (${stato}).`);

  return true;
}

/**
 * Scrive chi ha vinto una sfida mirata: l'unico che poteva, cioe' l'amico
 * sfidato, con la sua foto. Le stesse righe di ogni altra gara chiusa, piu'
 * il verdetto.
 */
async function scriviIlVincitoreDelDuello(challenge, verdetto) {
  const bersaglio = challenge.get('targetUserId');
  const entry = await challenge.ref.collection('entries').doc(bersaglio).get();

  if (!entry.exists) {
    await challenge.ref.update({ duelVerdict: verdetto, winnerEntryId: '' });

    return false;
  }

  const batch = db.batch();
  batch.update(challenge.ref, {
    duelVerdict: verdetto,
    endsAt: admin.firestore.Timestamp.now(),
    winnerEntryId: entry.id,
    winnerUserId: entry.get('userId') || bersaglio,
    winnerUsername: entry.get('authorName') || '',
    winnerMediaUrl: entry.get('mediaUrl') || '',
    winnerMediaKind: entry.get('mediaKind') || 'photo',
    winnerVotes: entry.get('votes') || 0,
  });
  batch.update(entry.ref, { isWinner: true });
  await batch.commit();

  return true;
}

/**
 * **I soldi di una sfida mirata chiusa.** C'e' un vincitore: gli va il
 * premio. Non c'e': tornano a chi li aveva messi, tranne le commissioni di
 * Stripe. Se a bocciare la foto e' stato proprio lui torna solo il premio:
 * bocciare per riavere i soldi gratis sarebbe troppo comodo.
 *
 * Ripetibile senza danni: `payWinner` e `refundChallenge` non fanno niente
 * se il premio non e' piu' `held`.
 */
async function sistemaISoldiDellaSfida(challengeId) {
  if (!payments) {
    return;
  }

  const snapshot = await db.collection('challenges').doc(challengeId).get();

  if (!snapshot.exists || snapshot.get('prizeStatus') !== 'held') {
    return;
  }

  try {
    if (snapshot.get('winnerUserId')) {
      await payments.payWinner(challengeId);
    } else {
      await payments.refundChallenge(challengeId, {
        soloIlPremio: snapshot.get('duelVerdict') === 'rejected',
      });
    }
  } catch (error) {
    logger.error(`Sfida ${challengeId}: soldi non sistemati.`, error);
  }
}

/**
 * **Chi ha lanciato una sfida mirata dice se la foto vale.**
 *
 * Lo faceva l'app, scrivendo da sola vincitore e verdetto. Andava bene
 * finche' le sfide erano gratis: con dei soldi in palio le regole del
 * database — giustamente — non lasciano a un telefono segnare un vincitore,
 * e il giudizio falliva. E anche quando passava, nessuno pagava ne'
 * rimborsava: i soldi restavano fermi per sempre.
 *
 * Adesso il giudizio lo scrive il server, e nello stesso momento paga chi ha
 * vinto o rimborsa chi ha lanciato.
 */
exports.giudicaSfidaMirata = onCall({ secrets: [payments.STRIPE_SECRET_KEY, payments.STRIPE_PAYOUT_KEY] }, async (request) => {
  if (!request.auth) {
    throw new HttpsError('unauthenticated', "Serve aver fatto l'accesso.");
  }

  const challengeId = String(request.data?.challengeId || '');
  const vale = request.data?.vale === true;

  if (!challengeId) {
    throw new HttpsError('invalid-argument', 'Manca la sfida.');
  }

  const challenge = await db.collection('challenges').doc(challengeId).get();

  if (!challenge.exists) {
    throw new HttpsError('not-found', "Questa sfida non c'e'.");
  }

  if ((await autoreDi(challenge)) !== request.auth.uid) {
    throw new HttpsError('permission-denied', 'Giudica solo chi ha lanciato la sfida.');
  }

  if (!challenge.get('targetUserId')) {
    throw new HttpsError('failed-precondition', "Non e' una sfida a un amico.");
  }

  if (challenge.get('duelVerdict')) {
    return { giudicata: false, motivo: 'gia-giudicata' };
  }

  if (vale) {
    const scritto = await scriviIlVincitoreDelDuello(challenge, 'approved');

    if (!scritto) {
      throw new HttpsError('failed-precondition', "Non c'e' ancora niente da giudicare.");
    }
  } else {
    await challenge.ref.update({
      duelVerdict: 'rejected',
      endsAt: admin.firestore.Timestamp.now(),
      winnerEntryId: '',
      winnerUserId: '',
      winnerUsername: '',
      winnerMediaUrl: '',
      winnerVotes: 0,
    });
  }

  await sistemaISoldiDellaSfida(challengeId);

  // **Il verdetto lo annuncia il server.** Lo scriveva il telefono di chi
  // giudicava, e le regole lo obbligano a firmare con il proprio
  // identificativo: su una sfida lanciata in anonimo, quell'avviso diceva a chi
  // sapeva leggere il database proprio il nome che la sfida nascondeva.
  await avvisaDellaSfida(challenge, vale ? 'duelApproved' : 'duelRejected');

  return { giudicata: true };
});

/**
 * **Un avviso di una sfida mirata, scritto dal server a chi e' stato sfidato.**
 *
 * Da qui partono quelli che vengono da chi l'ha lanciata — la sfida stessa e il
 * verdetto — e partono **senza firma se la sfida e' anonima**: niente nome,
 * niente identificativo. Il documento ha lo stesso nome che gli dava l'app,
 * cosi' un'app vecchia che lo scrive ancora non lo raddoppia: chi arriva per
 * secondo trova il posto preso e si ferma.
 *
 * `dalServer` dice alla funzione delle push che questo avviso non va
 * ricontrollato: non l'ha scritto un telefono. Un telefono non lo puo'
 * scrivere — le regole non lo lasciano fra i campi possibili.
 */
async function avvisaDellaSfida(challenge, tipo) {
  const dati = challenge.data() || {};
  const bersaglio = String(dati.targetUserId || '');
  const autore = await autoreDi(challenge);

  if (!bersaglio || !autore || bersaglio === autore) {
    return;
  }

  const anonimo = dati.anonimo === true;

  try {
    await db
      .collection('users')
      .doc(bersaglio)
      .collection('notifications')
      .doc(`sfida_${tipo}_${challenge.id}`)
      .create({
        kind: tipo,
        actorId: anonimo ? '' : autore,
        actorUsername: anonimo ? '' : String(dati.createdByUsername || ''),
        ...(anonimo ? { anonimo: true } : {}),
        challengeId: challenge.id,
        challengeTitle: String(dati.title || ''),
        ...(tipo === 'duel' && dati.duelMessage
          ? { message: String(dati.duelMessage) }
          : {}),
        dalServer: true,
        createdAt: admin.firestore.FieldValue.serverTimestamp(),
      });
  } catch (error) {
    // 6 = c'e' gia': l'ha scritto un'app di prima, o questa funzione e' gia'
    // passata di qui.
    if (error.code !== 6) {
      logger.error('avviso della sfida non scritto', { tipo, challengeId: challenge.id, error });
    }
  }
}

/**
 * **Un avviso per chi ha lanciato in anonimo, scritto dal server.**
 *
 * Gli avvisi a chi lancia — "ha partecipato", "ha accettato la tua sfida" —
 * li scrive il telefono dell'altra persona, che pero' di una gara anonima non
 * conosce l'autore: e' proprio quello che non deve sapere. Allora li scrive il
 * server, che lo legge dal foglio a parte (`autori.js`), con lo stesso nome di
 * documento che avrebbe usato il telefono: se arrivano tutti e due, resta uno.
 *
 * `dalServer` dice alla funzione delle push di non fare i controlli pensati
 * per le notifiche scritte dai telefoni.
 */
async function scriviAChiSiENascosto(autore, id, campi) {
  try {
    await db
      .collection('users')
      .doc(String(autore))
      .collection('notifications')
      .doc(id)
      .create({
        ...campi,
        dalServer: true,
        createdAt: admin.firestore.FieldValue.serverTimestamp(),
      });
  } catch (error) {
    // Esiste gia': e' la stessa notizia arrivata due volte, e una basta.
    if (error && error.code === 6) {
      return;
    }

    logger.warn("avviso a chi si e' nascosto non scritto", {
      id,
      error: String((error && error.message) || error).slice(0, 200),
    });
  }
}

/**
 * **Le risposte a una sfida anonima arrivano lo stesso a chi l'ha lanciata.**
 *
 * Accettata, rifiutata, portata a termine: lo scrive chi l'ha ricevuta, e il
 * suo telefono non sa a chi dirlo. Il server lo sa.
 */
async function inoltraLaRispostaAllAnonimo(event) {
  try {
    const prima = event.data?.before?.data();
    const dopo = event.data?.after?.data();

    if (!prima || !dopo || dopo.anonimo !== true || !dopo.targetUserId) {
      return;
    }

    if (prima.duelStatus === dopo.duelStatus) {
      return;
    }

    const tipo = {
      accepted: 'duelAccepted',
      declined: 'duelDeclined',
      completed: 'duelCompleted',
    }[dopo.duelStatus];

    if (!tipo) {
      return;
    }

    const autore = await autoreDi(event.params.challengeId, dopo);

    if (!autore || autore === dopo.targetUserId) {
      return;
    }

    await scriviAChiSiENascosto(
      autore,
      `sfida_${tipo}_${event.params.challengeId}`,
      {
        kind: tipo,
        actorId: String(dopo.targetUserId),
        actorUsername: String(dopo.targetUsername || ''),
        challengeId: event.params.challengeId,
        challengeTitle: String(dopo.title || ''),
      }
    );
  } catch (error) {
    logger.warn('risposta alla sfida anonima non inoltrata', {
      challengeId: event.params.challengeId,
      error: String((error && error.message) || error).slice(0, 200),
    });
  }
}

/**
 * **La sfida arriva all'amico quando c'e' davvero.**
 *
 * La annunciava il telefono di chi la lanciava, appena creata — anche quando
 * aveva un premio e il pagamento non era ancora passato. Se poi non pagava,
 * l'amico si trovava una sfida a cui non poteva partecipare: accettava,
 * scattava, e l'invio veniva rifiutato.
 *
 * Adesso parte da qui, nel momento in cui la sfida diventa vera: alla nascita
 * se e' gratis, al pagamento se ha un premio — vedi `appenaApparsa`. E non
 * parte affatto se l'amico ha bloccato chi la lancia: un blocco non si scavalca
 * con una sfida, men che meno con una anonima.
 */
exports.annunciaLaSfida = onDocumentWritten(
  'challenges/{challengeId}',
  async (event) => {
    await inoltraLaRispostaAllAnonimo(event);

    const dati = appenaApparsa(event);

    if (!dati || !dati.targetUserId || dati.duelStatus !== 'pending') {
      return;
    }

    // Chi la lancia, anche se si e' nascosto: il blocco vale lo stesso.
    const autore = await autoreDi(event.params.challengeId, dati);
    const bloccato = await db
      .collection('users')
      .doc(String(dati.targetUserId))
      .collection('blocked')
      .doc(String(autore || '-'))
      .get();

    if (bloccato.exists) {
      logger.info('sfida a chi ha bloccato chi la lancia: niente avviso', {
        challengeId: event.params.challengeId,
      });

      return;
    }

    await avvisaDellaSfida(event.data.after, 'duel');
  }
);

/**
 * Dice a chi ha fatto la sfida che nessuno l'ha guardata.
 *
 * **Il silenzio va spiegato, o sembra un torto.** Uno ha fatto quello che gli
 * era stato chiesto, la sfida si chiude senza vincitore, e senza questa riga
 * l'unica spiegazione che si puo' dare e' che l'app se lo sia mangiato.
 */
async function avvisaSfidaSenzaGiudizio(challenge) {
  const destinatario = challenge.get('targetUserId');

  if (!destinatario) {
    return;
  }

  try {
    await db
      .collection('users')
      .doc(destinatario)
      .collection('notifications')
      .doc('nogiudizio_' + challenge.id)
      .set({
        kind: 'duelNoVerdict',
        // In anonimo chi ha lanciato resta nascosto anche qui.
        ...(challenge.get('anonimo') === true
          ? { actorId: '', actorUsername: '', anonimo: true }
          : {
              actorId: challenge.get('createdByUserId') || '',
              actorUsername: challenge.get('createdByUsername') || '',
            }),
        challengeId: challenge.id,
        challengeTitle: challenge.get('title') || '',
        createdAt: admin.firestore.FieldValue.serverTimestamp(),
      });
  } catch (error) {
    logger.error('avviso di sfida senza giudizio non partito', {
      challenge: challenge.id,
      error,
    });
  }
}

/**
 * Chiude una singola challenge e proclama chi ha vinto.
 */
async function closeChallenge(challenge, { giudizio, scelta } = {}) {
  // **Una sfida mirata prende un'altra strada, e non torna qui.**
  //
  // Tutto quello che viene dopo — la classifica delle fiamme, il vincitore, il
  // premio — su una gara con un partecipante solo non decide niente e fa un
  // danno: proclamerebbe vincitore chiunque abbia mandato qualcosa, video nero
  // compreso. Chi decide e' chi ha lanciato la sfida, dall'app.
  if (challenge.get('targetUserId')) {
    await chiudiLaSfidaMirata(challenge);

    return;
  }

  // Le partecipazioni si leggono tutte e si ordinano qui, invece di farsele
  // ordinare da Firestore. Una query con `orderBy('votes')` **salta i documenti
  // senza quel campo**, e una foto scritta da una versione vecchia dell'app non
  // deve poter essere esclusa dalla gara per un dettaglio del suo formato: qui
  // si sta assegnando del denaro.
  const entries = await challenge.ref.collection('entries').limit(500).get();

  if (entries.empty) {
    // Nessuno ha partecipato. Si marca lo stesso, con la stringa vuota, per non
    // riprovare a chiuderla ogni cinque minuti da qui all'eternita'.
    await challenge.ref.update({ winnerEntryId: '' });

    // E il premio torna a chi l'aveva messo. Non c'e' nessuno a cui darlo, e
    // tenerlo sarebbe rubare. A pagamenti spenti non c'e' niente da
    // restituire: nessuno ha mai pagato niente.
    if (payments) {
      await payments.refundChallenge(challenge.id);
    }
    logger.info(`Challenge ${challenge.id} chiusa senza partecipanti.`);

    return;
  }

  // Piu' fiamme per prima; a parita', chi ha mandato prima. Serve una regola
  // qualunque per il pareggio, ma serve che sia sempre la stessa: con dei soldi
  // in mezzo, un pareggio risolto a caso e' una lite.
  // Fuori dalla gara chi non ha passato il controllo: una foto rifiutata non
  // puo' vincere dei soldi. Le partecipazioni ancora in attesa restano dentro —
  // il controllo e' nostro e non e' colpa loro se e' lento — ma se il vincitore
  // fosse una di quelle andrebbe guardata da una persona prima di pagare.
  //
  // **E fuori chi l'ha lanciata, se c'e' un premio in soldi.** Chi mette i
  // soldi e poi corre per vincerli sta pagando per avere la possibilita' di
  // vincere: le regole del database ormai non lo fanno entrare, e qui si
  // chiude il caso delle foto entrate prima che la regola cambiasse. Vedi
  // `Challenge.apertaAlCreatore` nell'app.
  const creatore = await autoreDi(challenge);
  const aSoldi = (challenge.get('prizeCents') || 0) > 0;
  const eligible = entries.docs.filter(
    (doc) =>
      doc.get('moderation') !== 'rejected' &&
      !(aSoldi && creatore && doc.get('userId') === creatore)
  );

  if (eligible.length === 0) {
    await challenge.ref.update({ winnerEntryId: '' });

    if (payments) {
      await payments.refundChallenge(challenge.id);
    }

    logger.info(`Challenge ${challenge.id} chiusa: nessuna foto ammessa.`);

    return;
  }

  // **In gara c'e' solo chi l'ha lanciata: non ha vinto nessuno.**
  //
  // Nelle gare pubbliche chi lancia ci partecipa, e va bene: a decidere sono
  // le fiamme degli altri. Con **una foto sola** quelle fiamme non contano
  // piu' niente — la regola qui sotto chiede a chi ha lanciato se quell'unica
  // foto vale — e quella domanda fatta a chi ha mandato la foto e' un bonifico
  // con dei passaggi in piu'.
  //
  // Quindi la gara si chiude come se non ci fosse stato nessuno, perche' di
  // fatto non c'e' stato nessuno: il premio torna a chi l'aveva messo. Le spese
  // del lancio restano, come in tutti gli altri casi in cui una gara si chiude
  // senza vincitore.
  if (
    eligible.length === 1 &&
    creatore &&
    eligible[0].get('userId') === creatore
  ) {
    await challenge.ref.update({ winnerEntryId: '', attesaGiudizio: false });

    if (payments) {
      await payments.refundChallenge(challenge.id);
    }

    logger.info(
      `Challenge ${challenge.id} chiusa: in gara solo chi l'ha lanciata.`
    );

    return;
  }

  // **Un partecipante solo: decide chi ha lanciato la missione.**
  //
  // Con una foto sola in gara la regola delle fiamme proclama vincitore
  // chiunque abbia mandato qualcosa, anche zero fiamme, anche una foto che
  // con la missione non c'entra niente. Qui la gara si ferma e chiede a chi
  // l'ha lanciata: ha vinto o no? Ha quarantotto ore. Se non risponde, vince
  // il partecipante: sparire non deve bastare per riavere i soldi.
  //
  // **E fra amici decide sempre chi l'ha lanciata**, con qualunque numero di
  // foto, gratis o a pagamento. Fra persone che si conoscono le fiamme sono
  // tifo, non un giudizio: vince chi l'ha fatta meglio secondo chi l'ha
  // chiesta. Ha le stesse quarantotto ore; se non sceglie, decidono le fiamme.
  const fraAmici = challenge.get('scope') === 'friends';

  if ((eligible.length === 1 || fraAmici) && giudizio === undefined) {
    const entro = challenge.get('giudizioEntro');

    if (!entro) {
      await challenge.ref.update({
        attesaGiudizio: true,
        giudizioEntro: admin.firestore.Timestamp.fromMillis(Date.now() + ORE_PER_IL_SOLO),
      });

      if (eligible.length === 1) {
        await avvisaIlCreatoreDelSolo(challenge, eligible[0]);
      } else {
        await avvisaIlCreatoreDellaScelta(challenge);
      }

      logger.info(`Challenge ${challenge.id}: decide il creatore.`);

      return;
    }

    if (entro.toMillis() > Date.now()) {
      return;
    }

    logger.info(`Challenge ${challenge.id}: nessun giudizio in tempo, vince il partecipante.`);
  }

  if (giudizio === 'nonvale') {
    await challenge.ref.update({
      winnerEntryId: '',
      attesaGiudizio: false,
      giudizioSolo: 'nonvale',
    });

    // Torna il premio; le spese restano, come quando si boccia una sfida a
    // un amico: dire "non vale" per riavere tutto gratis sarebbe troppo comodo.
    if (payments) {
      try {
        await payments.refundChallenge(challenge.id, { soloIlPremio: true });
      } catch (error) {
        logger.error(`Challenge ${challenge.id}: rimborso non partito.`, error);
      }
    }

    await avvisaCheEFinita(challenge, entries.docs);
    logger.info(`Challenge ${challenge.id}: il creatore dice che non ha vinto nessuno.`);

    return;
  }

  // **Le fiamme si contano dai voti**, non dal contatore che le insegue: vedi
  // `fiammeVereDi`. Se non si riesce, decide il contatore come prima.
  const fiammeVere = await fiammeVereDi(challenge.id);
  const fiammeDi = (doc) =>
    fiammeVere ? fiammeVere.get(doc.id) || 0 : doc.get('votes') || 0;

  const ranked = eligible.slice().sort((a, b) => {
    const byVotes = fiammeDi(b) - fiammeDi(a);

    if (byVotes !== 0) {
      return byVotes;
    }

    const at = a.get('createdAt');
    const bt = b.get('createdAt');

    return (at ? at.toMillis() : 0) - (bt ? bt.toMillis() : 0);
  });

  // Se il creatore ha scelto una foto, vince quella; le altre perdono.
  const scelto = scelta ? ranked.find((doc) => doc.id === scelta) : undefined;
  const winner = scelto || ranked[0];
  const losers = ranked.filter((doc) => doc.id !== winner.id);

  // Le due scritture vanno insieme: una challenge che indica un vincitore che
  // non si sa di essere stato proclamato, o viceversa, e' il tipo di stato che
  // poi nessuno sa piu' come rimettere a posto.
  // `winnerUserId` accanto a `winnerEntryId` sembra un doppione e non lo e':
  // e' il campo su cui il pagamento cerca chi deve incassare. Ricavarlo ogni
  // volta dalla partecipazione vorrebbe dire, per pagare qualcuno, leggere un
  // documento dentro una sottocollezione partendo dal nulla.
  //
  // **E insieme si ricopia qui dentro la foto che ha vinto.**
  //
  // Questa parte mancava, ed e' il motivo per cui le figurine erano vuote.
  // Quarantotto ore dopo la fine, `purgeOldChallenges` cancella tutte le
  // partecipazioni: il trofeo vive nel documento della gara, e se
  // `winnerMediaUrl` non ci arriva mai, quel documento resta un premio senza
  // immagine — nella bacheca compare una cornice dorata con dentro il vuoto, e
  // `hasTrophy` nell'app resta falso per sempre.
  //
  // Lo faceva gia' il telefono, in `proclaimWinner`, e per questo il difetto
  // si vedeva **solo** sulle gare chiuse dal server: dove interveniva l'app le
  // figurine erano intere, dove interveniva questa funzione no. Le due strade
  // adesso scrivono le stesse sei righe.
  //
  // Il file della foto del vincitore lo spazzino non lo tocca — vedi
  // `purgeOldChallenges` — quindi questo indirizzo continua a funzionare
  // quando la partecipazione non c'e' piu'.
  // **I numeri sulle foto diventano quelli giusti**, dove il contatore era
  // rimasto indietro: la classifica che si vede dopo la sirena deve dire la
  // stessa cosa del vincitore pagato.
  const correzioni = fiammeVere
    ? entries.docs
        .filter((doc) => (doc.get('votes') || 0) !== fiammeDi(doc))
        .slice(0, 400)
    : [];

  // **Proclama uno solo.** La gara la chiudono sia il telefono di chi la
  // guarda alla sirena sia la spazzatrice, e capita che arrivino insieme: due
  // giri con conti diversi di un secondo scrivevano due vincitori diversi, uno
  // sopra l'altro. Adesso chi arriva secondo trova la gara gia' chiusa e si
  // ferma, prima di avvisare o pagare chiunque.
  const proclamata = await db.runTransaction(async (transazione) => {
    const adesso = await transazione.get(challenge.ref);
    const gia = adesso.get('winnerEntryId');

    if (gia !== null && gia !== undefined) {
      return false;
    }

    transazione.update(challenge.ref, {
      ...(challenge.get('attesaGiudizio')
        ? { attesaGiudizio: false, giudizioSolo: giudizio === 'vale' ? 'vale' : 'scaduto' }
        : {}),
      ...(fiammeVere ? { fiammeRicontate: true } : {}),
      winnerEntryId: winner.id,
      winnerUserId: winner.get('userId') || null,
      winnerUsername: winner.get('authorName') || '',
      winnerMediaUrl: winner.get('mediaUrl') || '',
      winnerMediaKind: winner.get('mediaKind') || 'photo',
      winnerVotes: fiammeDi(winner),
    });
    transazione.update(winner.ref, { isWinner: true });

    for (const doc of correzioni) {
      transazione.update(doc.ref, { votes: fiammeDi(doc) });
    }

    return true;
  });

  if (!proclamata) {
    logger.info(`Challenge ${challenge.id}: gia' chiusa da un altro giro.`);

    return;
  }

  logger.info(
    `Challenge ${challenge.id}: vince ${winner.id} con ` +
      `${fiammeDi(winner)} voti` +
      (correzioni.length ? `, ${correzioni.length} contatori corretti.` : '.')
  );

  await avvisaCheEFinita(challenge, entries.docs);

  // Il premio finisce nel portafoglio del vincitore. Non parte nessun
  // bonifico: i soldi sono suoi da adesso e li preleva quando vuole.
  if (!payments) {
    return;
  }

  try {
    await payments.payWinner(challenge.id);
  } catch (error) {
    logger.error(`Challenge ${challenge.id}: premio non accreditato.`, error);
  }

  await dropLosingMedia(challenge, losers);
}

/**
 * Dice a chi era in gara che la missione e' finita. **Senza dire chi ha vinto.**
 *
 * **Prima non lo diceva nessuno.** Le due righe *hai vinto* e *la missione e'
 * finita* non erano scritte da nessuna parte: l'app se le ricavava da sola
 * aprendo la campanella. Funzionava — ma solo per chi apriva la campanella.
 * Fuori dall'app non partiva niente, quindi **vincere non faceva squillare il
 * telefono**: una fiamma si', cinquanta euro no. Il momento piu' importante del
 * prodotto era l'unico silenzioso.
 *
 * **E qui non c'e' scritto chi ha vinto, di proposito.** Il finale si scopre
 * aprendo la missione, con il rullo di tamburi. Metterlo sulla schermata
 * bloccata vorrebbe dire raccontarlo a tutti prima che qualcuno arrivi, e
 * trasformare l'unico momento di attesa dell'app in una notifica gia' letta.
 *
 * **Va anche a chi ha messo i soldi**, che non e' fra i partecipanti: e' la
 * persona che ha pagato il premio, ed era l'unica a non ricevere mai una parola
 * su come fosse andata a finire la cosa che aveva lanciato.
 *
 * Il nome del documento e' sempre lo stesso — `finita_` piu' la gara — e non
 * per ordine: e' cio' che rende innocuo un secondo passaggio. Riscrivendolo non
 * nasce niente di nuovo, e il mestiere di mandare il push sta su **la nascita**
 * di un documento.
 */
async function avvisaCheEFinita(challenge, partecipazioni) {
  const titolo = challenge.get('title') || '';
  const chi = new Set();

  for (const entry of partecipazioni) {
    const userId = entry.get('userId');

    if (userId) {
      chi.add(String(userId));
    }
  }

  const padrone = await autoreDi(challenge);

  if (padrone) {
    chi.add(String(padrone));
  }

  if (chi.size === 0) {
    return;
  }

  // **A blocchi di quattrocento, e non tutte in una volta.**
  //
  // Firestore accetta **cinquecento scritture per lotto**, e la lettura delle
  // partecipazioni qui sopra ne prende fino a cinquecento: con una gara molto
  // partecipata si superava il tetto e **il lotto falliva intero**. Non a
  // meta': tutto. Zero avvisi, proprio sulla gara con piu' gente dentro — e
  // l'errore finiva in un log che non guarda nessuno.
  //
  // Quattrocento invece di cinquecento e' il margine per dormirci: se un giorno
  // qui dentro si aggiunge una seconda scrittura per persona, il conto non
  // sfonda lo stesso.
  const tutti = [...chi];
  const perLotto = 400;

  try {
    for (let i = 0; i < tutti.length; i += perLotto) {
      const scrittura = db.batch();

      for (const userId of tutti.slice(i, i + perLotto)) {
        scrittura.set(
          db
            .collection('users')
            .doc(userId)
            .collection('notifications')
            .doc('finita_' + challenge.id),
          {
            kind: 'ended',
            // Nessun attore: non l'ha fatto una persona, e' scaduto il tempo.
            actorId: '',
            actorUsername: '',
            challengeId: challenge.id,
            challengeTitle: titolo,
            createdAt: admin.firestore.FieldValue.serverTimestamp(),
          }
        );
      }

      await scrittura.commit();
    }

    logger.info(`Challenge ${challenge.id}: avvisate ${chi.size} persone.`);
  } catch (error) {
    // **Non si rovescia la chiusura per un avviso.** Il vincitore e' gia'
    // proclamato e i soldi sono gia' suoi: fallire qui e rifare tutto da capo
    // sarebbe scambiare una notifica mancata con una gara da riaprire.
    logger.error(`Challenge ${challenge.id}: avvisi non partiti.`, error);
  }
}

/**
 * Cancella i file delle partecipazioni che non hanno vinto.
 *
 * Una foto pesa qualche decimo di megabyte dopo essere stata rimpicciolita, un
 * video decine di volte tanto. Moltiplicato per venti partecipanti a gara e per
 * qualche gara al giorno, lo spazio diventa il costo piu' alto dell'app —
 * piu' dei premi — per tenere dei file che, passata la gara, non guarda piu'
 * nessuno.
 *
 * **Il documento resta.** Sparisce l'immagine, non la partecipazione: chi ha
 * partecipato, quante fiamme ha preso, chi ha vinto restano scritti per sempre.
 * Nel profilo, al posto della foto, compare il riquadro con il nome — la stessa
 * cosa che succede alle foto piu' vecchie di sei mesi, che il bucket cancella
 * da solo.
 *
 * **Questo lo puo' fare solo il server.** Dare a un telefono il permesso di
 * cancellare i file di altre persone e' una porta che non si richiude piu': qui
 * gira con l'SDK di amministrazione, che le regole non le attraversa, e agisce
 * su una gara che e' gia' finita e gia' proclamata.
 */
async function dropLosingMedia(challenge, losers) {
  if (losers.length === 0) {
    return;
  }

  /** Cancella la foto di una partecipazione, e le toglie l'indirizzo. */
  async function butta(entry) {
    const path = entry.get('storagePath');

    if (!path) {
      return false;
    }

    try {
      await magazzinoDi(entry).file(path).delete({ ignoreNotFound: true });

      // Il documento resta, ma senza indirizzo: cosi' chi lo legge sa che la
      // foto non c'e' piu' invece di provare a scaricarla e trovare un errore.
      await entry.ref.update({
        mediaUrl: '',
        mediaRemovedAt: admin.firestore.FieldValue.serverTimestamp(),
      });

      return true;
    } catch (error) {
      logger.warn(`Non ho potuto cancellare ${path}.`, error);

      return false;
    }
  }

  // **Venti alla volta, non una dietro l'altra.**
  //
  // Cancellare un file e' quasi tutto attesa di rete. Una per volta, cinquecento
  // foto sono un minuto e mezzo di funzione spesa a **non fare niente**, e il
  // tempo finiva prima delle foto: la chiusura veniva uccisa a meta' e le gare
  // successive restavano senza vincitore.
  //
  // Venti insieme lo riportano a qualche secondo. Non di piu': cinquecento
  // richieste sparate tutte insieme se le prende male il servizio dall'altra
  // parte, e comincia a rifiutarle — si guadagnerebbe in attesa quello che si
  // perde in errori.
  const insieme = 20;
  let removed = 0;

  for (let i = 0; i < losers.length; i += insieme) {
    const esiti = await Promise.all(losers.slice(i, i + insieme).map(butta));

    removed += esiti.filter(Boolean).length;
  }

  logger.info(`Challenge ${challenge.id}: liberati ${removed} file.`);
}

/**
 * Butta gli account rimasti senza conferma dell'email.
 *
 * **Serve a liberare l'indirizzo, non a fare pulizia.** Chi si registra e non
 * riceve il messaggio — spam, indirizzo scritto storto, un fornitore di posta
 * che blocca quella di Firebase — resta con un account che esiste e non entra,
 * e con un indirizzo che da quel momento risulta gia' usato: non puo' rifare la
 * registrazione, non puo' recuperare niente, non puo' fare nient'altro. E' un
 * vicolo cieco che abbiamo costruito noi, e chi ci finisce dentro se ne va.
 *
 * L'app fa gia' la stessa cosa quando quella persona e' ferma sulla schermata
 * della conferma. Questo copre il caso in cui non ci torna piu': l'account
 * resterebbe li' per sempre a tenere occupato un indirizzo.
 *
 * Un'ora, ed e' la stessa scritta nell'app (`_window` in `verify_email_page`):
 * se le due misure divergessero, l'app direbbe che il tempo e' scaduto mentre
 * il server la pensa diversamente, o il contrario.
 *
 * **Non tocca chi ha confermato**, e non tocca chi si e' appena registrato: le
 * due condizioni sono in `and`, e nessuna delle due e' facoltativa.
 */
const UNVERIFIED_WINDOW_HOURS = 1;

/**
 * Quante ore si aspetta chi non ha confermato **il numero di telefono**.
 *
 * **Ventiquattro, e non una come per l'email.** Non e' incoerenza: i due muri
 * costano cose diverse a chi ci resta davanti.
 *
 * L'email si conferma con un tocco su un messaggio che e' gia' arrivato, dallo
 * stesso telefono che si ha in mano. Chi non lo fa entro un'ora non lo fara'
 * mai, e nel frattempo tiene bloccato il proprio indirizzo — che e' il vero
 * danno: non puo' nemmeno rifare la registrazione.
 *
 * Il numero invece vuole un SMS, cioe' qualcosa che dipende da un operatore, da
 * una scheda, dal campo. **Uno che si iscrive alle undici di sera con il
 * telefono di lavoro in mano e finisce la mattina dopo esiste davvero**, e con
 * un'ora sola gli avremmo cancellato l'account mentre dormiva — insieme al nome
 * utente che aveva appena scelto.
 *
 * Ventiquattro ore sono abbastanza perche' nessuno perda niente per un
 * contrattempo, e abbastanza poche perche' un nome utente non resti prenotato
 * per mesi da un account che non puo' fare niente.
 */
const PHONE_WINDOW_HOURS = 24;

/**
 * Butta il profilo e tutto quello che gli sta sotto.
 *
 * **Cancellare l'account non cancella il profilo**, e sono due cose separate:
 * uno sta in Firebase Authentication, l'altro nel database. Chi si ferma al
 * muro del telefono ha gia' fatto l'onboarding, quindi un profilo ce l'ha — e
 * dentro c'e' il nome utente. Buttando solo l'account, quel nome resterebbe
 * prenotato per sempre da qualcuno che non esiste piu'.
 *
 * Le sottoraccolte non se ne vanno con il padre: cancellare `users/pippo`
 * lascia in vita `users/pippo/devices`, che resta li' invisibile e continua a
 * ricevere notifiche. Si chiedono a Firestore invece di elencarle a mano, cosi'
 * il giorno che ne nasce una nuova questa funzione la butta senza che nessuno
 * si ricordi di aggiungerla qui.
 */
async function buttaIlProfilo(userId) {
  const profilo = db.collection('users').doc(userId);

  for (const sotto of await profilo.listCollections()) {
    const righe = await sotto.limit(500).get();

    await Promise.all(righe.docs.map((riga) => riga.ref.delete()));
  }

  await profilo.delete();
}

exports.purgeUnverifiedAccounts = onSchedule('every 60 minutes', async () => {
  const adesso = Date.now();
  const scadenzaEmail = adesso - UNVERIFIED_WINDOW_HOURS * 60 * 60 * 1000;
  const scadenzaTelefono = adesso - PHONE_WINDOW_HOURS * 60 * 60 * 1000;
  const senzaEmail = [];
  const senzaTelefono = [];
  let pagina;

  do {
    const elenco = await admin.auth().listUsers(1000, pagina);

    for (const persona of elenco.users) {
      const nato = Date.parse(persona.metadata.creationTime);

      // **L'account con cui Apple guarda dentro l'app non si butta mai.** Non ha
      // un numero di telefono, e di proposito: vedi `tool/account_revisione.js`.
      // Senza questa riga spariva dopo ventiquattro ore, profilo compreso, ed e'
      // successo davvero: il 29 ottobre 2026 Apple ha bocciato l'app scrivendo
      // che con quelle credenziali non si entrava.
      if (persona.customClaims?.revisione === true) {
        continue;
      }

      if (!persona.emailVerified) {
        if (nato < scadenzaEmail) {
          senzaEmail.push(persona.uid);
        }

        continue;
      }

      // **Il numero si legge dall'account, non dal profilo.**
      //
      // Quando si conferma il codice, il numero viene *agganciato* all'account
      // che gia' esiste: da quel momento sta li', accanto all'email. Leggerlo
      // da qui costa zero, mentre andarlo a cercare nel profilo di ognuno
      // vorrebbe dire una lettura del database per ogni iscritto, ogni ora, per
      // sempre — e sarebbe il conto piu' salato dell'app per una funzione che
      // il novanta per cento delle volte non trova niente da fare.
      if (!persona.phoneNumber && nato < scadenzaTelefono) {
        senzaTelefono.push(persona.uid);
      }
    }

    pagina = elenco.pageToken;
  } while (pagina);

  // Chi si e' fermato al telefono ha gia' un profilo con dentro il nome utente:
  // va buttato anche quello, o il nome resta prenotato da nessuno. **E chi si e'
  // fermato all'email un profilo non ce l'ha, ma ha gia' accettato i Termini**: la
  // riga del registro nasce prima dell'account confermato, e senza questo resterebbe
  // sotto un account che non esiste piu'.
  const daButtare = senzaEmail.concat(senzaTelefono);

  for (const userId of daButtare) {
    await buttaIlProfilo(userId);
  }

  if (daButtare.length === 0) {
    return;
  }

  // A blocchi di mille, che e' il massimo che l'API accetta per volta.
  for (let i = 0; i < daButtare.length; i += 1000) {
    await admin.auth().deleteUsers(daButtare.slice(i, i + 1000));
  }

  logger.info('account mai completati, buttati', {
    senzaEmail: senzaEmail.length,
    senzaTelefono: senzaTelefono.length,
  });
});

/**
 * Manda la notifica push quando ne nasce una nella casella di qualcuno.
 *
 * **Perche' serve il server.** L'app scrive gia' la notifica nel database, e chi
 * ha CRASY aperta la vede comparire da sola. Ma il novanta per cento delle
 * volte l'app e' chiusa: senza qualcuno che parli con Apple e con Google, quella
 * notifica la si scopre riaprendo l'app — cioe' quando non serve piu' a niente.
 * Le notifiche non servono a informare chi c'e' gia': servono a far tornare chi
 * se n'e' andato.
 *
 * Il messaggio si costruisce qui e non nell'app perche' e' l'unico posto che
 * sa a chi sta parlando e in che lingua, e perche' quello che arriva sullo
 * schermo bloccato deve essere corto: una riga, un nome, e cosa e' successo.
 */
/** Quanto aspetta una fiamma prima di suonare: vedi `sendPushOnNotification`. */
const ATTESA_FIAMMA_MS = 8 * 1000;

/**
 * I tipi di avviso che scrive un telefono, e non il server: gli stessi che le
 * regole lasciano creare (vedi `notifications` in `firestore.rules`).
 */
const SCRITTI_DAI_TELEFONI = new Set([
  'participation', 'fire', 'mention', 'comment',
  'duel', 'duelAccepted', 'duelDeclined', 'duelCompleted',
  'duelApproved', 'duelRejected',
]);

exports.sendPushOnNotification = onDocumentCreated(
  'users/{userId}/notifications/{notificationId}',
  async (event) => {
    const dati = event.data?.data();

    if (!dati) {
      logger.warn('notifica senza contenuto', { path: event.data?.ref.path });

      return;
    }

    logger.info('notifica ricevuta', {
      kind: dati.kind,
      userId: event.params.userId,
    });

    const userId = event.params.userId;

    // **Una fiamma suona solo se resta, e suona una volta sola.**
    //
    // Il like si mette con un doppio tocco sulla foto, ed e' facile darlo
    // senza volerlo: si toglie subito dopo, e la notifica in campanella
    // sparisce con lui. La push no — era gia' partita. Chi la riceveva leggeva
    // "una fiamma nuova" per un like che non c'era piu', e chi l'aveva tolto
    // giurava di non averlo mai messo. Peggio: togliere e rimettere lo stesso
    // like faceva suonare il telefono ogni volta, e tre push per una fiamma
    // sola sembravano tre like con il contatore fermo a uno.
    //
    // Quindi si aspetta qualche secondo e si guarda se la notifica c'e'
    // ancora; e per ogni coppia persona-foto si manda **una** push sola, per
    // sempre, qualunque cosa succeda dopo.
    if (dati.kind === 'fire') {
      await new Promise((fatto) => setTimeout(fatto, ATTESA_FIAMMA_MS));

      const ancora = await event.data.ref.get();

      if (!ancora.exists) {
        logger.info('fiamma tolta prima della push', { userId });

        return;
      }

      try {
        await db
          .collection('users')
          .doc(userId)
          .collection('pushFiamme')
          .doc(event.params.notificationId)
          .create({ at: admin.firestore.FieldValue.serverTimestamp() });
      } catch {
        // Gia' esiste: per questa fiamma la push e' gia' partita una volta.
        logger.info('fiamma gia annunciata', { userId });

        return;
      }
    }

    // **Quello che ha scritto un telefono si ricontrolla alla fonte.**
    //
    // Questi avvisi li scrive l'app di chi fa la cosa, e chi scrive sul
    // database da se' poteva metterci dentro quello che voleva: un titolo
    // inventato, una "frase della sfida" con un indirizzo, verso chiunque e
    // per tutte le volte che voleva. Sullo schermo bloccato arrivava come un
    // avviso di CRASY. Il nome lo controllano gia' le regole; titolo e frase
    // si prendono dalla gara vera, e una sfida deve essere davvero fra quei
    // due. **E chi ti ha bloccato non ti fa squillare il telefono.**
    let gara = dati.challengeTitle || '';
    let rigaDellaSfida = String(dati.message || '').trim();

    if (SCRITTI_DAI_TELEFONI.has(dati.kind) && dati.dalServer !== true) {
      const actorId = String(dati.actorId || '');

      if (actorId) {
        const bloccato = await db
          .collection('users')
          .doc(userId)
          .collection('blocked')
          .doc(actorId)
          .get();

        if (bloccato.exists) {
          logger.info('avviso da una persona bloccata: niente push', { userId });

          return;
        }
      }

      const challengeId = String(dati.challengeId || '');
      const sfida = challengeId
        ? await db.collection('challenges').doc(challengeId).get()
        : null;

      gara = sfida && sfida.exists ? sfida.get('title') || '' : '';

      if (String(dati.kind).startsWith('duel')) {
        const coppia = sfida && sfida.exists
          ? [await autoreDi(sfida), sfida.get('targetUserId')]
          : [];

        if (!coppia.includes(actorId) || !coppia.includes(userId)) {
          logger.warn('avviso di una sfida che non e\' fra questi due: niente push', {
            userId,
          });

          return;
        }

        rigaDellaSfida = String(sfida.get('duelMessage') || '').trim();
      }
    }

    const chi = dati.actorUsername || 'qualcuno';
    // **Chi si e' nascosto resta nascosto anche sullo schermo bloccato.**
    const tag = dati.anonimo === true ? 'Un anonimo' : `@${chi}`;

    // Una riga per tipo. Corte apposta: sullo schermo bloccato di un telefono
    // ne entrano due, e la seconda la legge quasi nessuno.
    // **Il titolo e' sempre CRASY, il resto e' una riga sola e generica.**
    //
    // Due ragioni. La prima: sullo schermo bloccato quello che si legge per
    // primo e' il titolo, ed e' li' che deve stare **il nome**, non il tipo di
    // avviso. Chi guarda il telefono da lontano deve capire da chi arriva prima
    // ancora di leggere cosa dice.
    //
    // La seconda: senza il nome di chi ha fatto la cosa, la notifica **non
    // rivela niente a chi ha il telefono in mano** — e uno schermo bloccato lo
    // leggono anche gli altri. Chi vuole sapere chi e' stato apre l'app, dove
    // la campanella lo dice per esteso.
    const testi = {
      win: gara ? `Hai vinto ${gara}` : 'Hai vinto',
      fire: 'Una fiamma nuova sulla tua foto',
      participation: gara
        ? `Qualcuno è sceso in gara: ${gara}`
        : 'Qualcuno è sceso in gara nella tua missione',
      // **Non e' la stessa cosa di `participation`, e la differenza e' chi
      // legge.** Quella la riceve chi ha lanciato la missione, ed e' una buona
      // notizia: la sua gara si sta riempiendo. Questa la riceve chi **e'
      // dentro la gara**, e la notizia e' l'opposto — da adesso il premio se
      // lo gioca con una persona in piu'.
      rival: gara
        ? `Qualcuno prova a batterti: ${gara}`
        : 'Qualcuno prova a batterti',
      // **Non dice chi ha vinto, e non e' una dimenticanza.** Chi tocca
      // questa notifica atterra sulla missione, dove la vittoria si scopre con
      // il rullo di tamburi. Scriverla qui vorrebbe dire raccontare il finale
      // sulla schermata bloccata e far arrivare tutti a cose fatte.
      ended: gara ? `È finita: ${gara}` : 'La missione è finita',
      // **Non dice perche', e non dice chi.** Le segnalazioni sono anonime
      // per costruzione, e su una schermata bloccata che leggono anche gli
      // altri questa e' comunque una notizia spiacevole: la riga resta secca,
      // e il resto sta in campanella.
      removed: 'La tua foto è stata tolta dalla gara',
      contentRemoved: 'Un tuo contenuto è stato tolto: violava le regole di CRASY',
      // La risposta buona a una revisione, o una foto rimessa dal team.
      restored: gara
        ? `La tua foto è tornata in gara: ${gara}`
        : 'La tua foto è tornata in gara',
      comment: 'Nuovo commento sotto la tua foto',
      mention: 'Ti hanno nominato in un commento',
      friendRequest: 'Qualcuno ha iniziato a seguirti',
      comeback: 'Ci sono missioni aperte. Entra e prova a vincere',
      // **Le sfide mirate dicono il nome, le altre no.**
      //
      // E' l'eccezione alla regola di sopra, e ha una ragione: una sfida
      // chiede una risposta a **te**, e "qualcuno ti ha sfidato" lascia chi
      // legge senza la sola cosa che gli serve per decidere se aprire l'app
      // adesso o stasera. Le altre notizie raccontano un fatto gia' successo,
      // dove il nome puo' aspettare la campanella.
      duel: `${tag} ti ha sfidato`,
      duelAccepted: `${tag} ha accettato la tua sfida`,
      duelDeclined: `${tag} ha rifiutato la tua sfida`,
      duelCompleted: `${tag} ha portato a termine la tua sfida`,
      // **Il verdetto, che su una sfida mirata e' il finale.** Non c'e' nessun
      // conteggio di fiamme che chiuda una gara a due: la chiude una persona
      // che dice se vale, e questa e' la notizia che lo dice all'altra.
      duelApproved: `${tag} dice che ce l'hai fatta: sfida vinta`,
      duelRejected: `${tag} non ha giudicato valida la tua sfida`,
      duelNoVerdict: 'Nessuno ha giudicato la tua sfida in tempo',
      soloJudge: `Solo ${tag} ha partecipato alla tua missione: decidi se ha vinto`,
      pickWinner: gara
        ? `È finita: scegli chi ha vinto ${gara}`
        : 'La tua missione è finita: scegli chi ha vinto',
      // **La risposta sulla missione che si era proposta.** Sono loro stessi la
      // notizia, e il motivo di un no sta in campanella, non su uno schermo bloccato
      // che leggono anche gli altri.
      missionApproved: dati.premioCents > 0 && !dati.challengeId
        ? 'La tua missione è approvata: paga il premio e parte'
        : 'La tua missione è approvata: è in gara',
      missionRejected: dati.rimborsoCents > 0
        ? `La tua missione non è stata accettata: ti tornano €${(dati.rimborsoCents / 100)
            .toFixed(2)
            .replace('.', ',')}. Apri per sapere perché`
        : 'La tua missione non può uscire. Apri per sapere perché',
      missionExpired: dati.rimborsoCents > 0
        ? `La tua missione non è stata caricata: ti tornano €${(dati.rimborsoCents / 100)
            .toFixed(2)
            .replace('.', ',')}`
        : 'La tua missione non è stata caricata',
      partyMission: gara
        ? `${tag} ha lanciato una missione: ${gara}`
        : `${tag} ha lanciato una missione per il party`,
    };

    let corpo = testi[dati.kind] || 'Qualcosa di nuovo ti aspetta';

    // **La riga che ha scritto chi sfida, se c'e'.**
    //
    // Una provocazione letta il giorno dopo non e' piu' una provocazione: se
    // resta dentro l'app, chi la riceve la trova solo entrando. Qui va dove
    // viene letta davvero. Si taglia a cento caratteri perche' oltre quelli
    // nessuna schermata bloccata la mostra intera, e mezza frase troncata a
    // caso legge peggio di una frase finita con i puntini.
    const riga = rigaDellaSfida;

    if (riga && dati.kind === 'duel') {
      corpo += `: "${riga.length > 100 ? `${riga.slice(0, 99)}…` : riga}"`;
    }

    await mandaAUnaPersona(userId, corpo, {
      kind: String(dati.kind || ''),
      challengeId: String(dati.challengeId || ''),
      // La foto di un commento o di una nomina: toccando la notifica l'app la
      // apre grande, con i commenti sopra, invece di lasciarla cercare.
      entryId: String(dati.entryId || ''),
      // **Quale riga, non solo quale specie.** Senza questo, toccare la
      // notifica apre la campanella e poi tocca a chi guarda ritrovare da solo
      // la cosa per cui era venuto, in mezzo a tutte le altre. Con il nome del
      // documento l'app la trova e la accende.
      notificationId: String(event.params.notificationId || ''),
    });
  }
);

/**
 * Avvisa chi ha ricevuto una richiesta di amicizia.
 *
 * **Perche' ci vuole una funzione a parte.** Le richieste di amicizia non sono
 * scritte come notifiche: la campanella le **ricava** dall'elenco delle
 * richieste, che e' l'unica verita' su chi ha suonato al campanello. E' una
 * scelta giusta — una notifica scritta sarebbe una copia che va fuori sincrono
 * appena qualcuno ritira la richiesta, e in campanella resterebbe l'avviso di
 * una cosa che non c'e' piu'.
 *
 * Il prezzo di quella scelta e' che la funzione che manda le notifiche non si
 * accorge di niente: aspetta che nasca un documento fra le notifiche, e qui non
 * ne nasce nessuno. Percio' si guarda direttamente il posto dove la richiesta
 * arriva.
 *
 * **E' l'unica cosa dell'app che aspetta una risposta.** Tutto il resto e' roba
 * che e' successa e che si guarda quando si vuole; una richiesta lasciata la'
 * tiene qualcun altro ad aspettare, e quel qualcuno non ha modo di sapere se
 * l'hai vista.
 */
exports.sendPushOnFriendRequest = onDocumentCreated(
  'users/{userId}/friendRequests/{fromId}',
  async (event) => {
    // Chi torna fra i follower dopo un'amicizia finita non ha appena
    // iniziato a seguire: seguiva gia'. Nessun avviso.
    if (event.data?.get('tornato') === true) {
      return;
    }

    // **Una push sola per persona, per sempre.** Seguire, smettere e seguire
    // di nuovo faceva squillare il telefono ogni volta: lo stesso segno che
    // tiene a bada le fiamme tolte e rimesse.
    try {
      await db
        .collection('users')
        .doc(event.params.userId)
        .collection('pushSeguiti')
        .doc(String(event.params.fromId || ''))
        .create({ at: admin.firestore.FieldValue.serverTimestamp() });
    } catch {
      logger.info('follower gia annunciato', { userId: event.params.userId });

      return;
    }

    // Chi l'ha mandata non si dice: uno schermo bloccato lo leggono anche gli
    // altri, ed e' la stessa regola che vale per le fiamme e i commenti. Il
    // nome sta in campanella, che e' anche il posto dove si accetta.
    // **Seguire ha preso il posto della richiesta**: la riga nel database e'
    // la stessa, cambia quello che vuol dire. Chi la riceve puo' ricambiare, e
    // da li' siete amici.
    await mandaAUnaPersona(event.params.userId, 'Qualcuno ha iniziato a seguirti', {
      kind: 'friendRequest',
      challengeId: '',
      // Le richieste non sono documenti della campanella: la riga si ricava
      // dall'elenco delle richieste, e il suo nome e' chi l'ha mandata.
      notificationId: 'amicizia_' + String(event.params.fromId || ''),
    });
  }
);

/**
 * **I contatori di follower e seguiti, sul profilo.**
 *
 * Contarli nell'app vorrebbe dire leggere tutti i follower per scrivere un
 * numero: con mille follower, mille letture a ogni apertura del profilo. Qui
 * si tiene un numero solo, che sale e scende quando qualcuno inizia o smette.
 *
 * - **follower** = chi mi segue senza che io ricambi (`friendRequests`) piu'
 *   gli amici (`friends`). Ricambiare toglie una riga dalla prima e ne mette
 *   una nella seconda: il numero non cambia, ed e' giusto.
 * - **seguiti** = le righe di `following`.
 *
 * Si usa `update` e non `set`: se il profilo non c'e' piu' — account
 * cancellato — il contatore non deve farlo rinascere vuoto.
 */
async function sposta(userId, campo, quanto) {
  try {
    await db
      .collection('users')
      .doc(userId)
      .update({ [campo]: admin.firestore.FieldValue.increment(quanto) });
  } catch (error) {
    if (error.code !== 5) {
      logger.error('contatore non aggiornato', { userId, campo, error });
    }
  }
}

function nataOMorta(event) {
  const prima = Boolean(event.data?.before?.exists);
  const dopo = Boolean(event.data?.after?.exists);

  return prima === dopo ? 0 : dopo ? 1 : -1;
}

exports.contaFollowerNuovi = onDocumentWritten(
  'users/{userId}/friendRequests/{fromId}',
  async (event) => {
    const quanto = nataOMorta(event);

    if (quanto !== 0) {
      await sposta(event.params.userId, 'followersCount', quanto);
    }
  }
);

exports.contaFollowerAmici = onDocumentWritten(
  'users/{userId}/friends/{friendId}',
  async (event) => {
    const quanto = nataOMorta(event);

    if (quanto === 0) {
      return;
    }

    const { userId, friendId } = event.params;

    await sposta(userId, 'followersCount', quanto);

    if (quanto > 0) {
      return;
    }

    // **Un'amicizia finita non vuol dire che nessuno segue piu' nessuno.** Chi
    // smette di seguire un amico toglie la propria riga in `following`; chi
    // non l'ha tolta segue ancora, e torna fra i follower dell'altro — da
    // ricambiare, se cambia idea. Senza, sparirebbe dall'elenco pur seguendo.
    try {
      const segueAncora = await db
        .collection('users')
        .doc(friendId)
        .collection('following')
        .doc(userId)
        .get();

      if (!segueAncora.exists) {
        return;
      }

      const richiesta = db
        .collection('users')
        .doc(userId)
        .collection('friendRequests')
        .doc(friendId);

      // `create` e non `set`: se la riga c'e' gia' non la si tocca, e non
      // riparte una seconda notifica.
      const chiSegue = await db.collection('users').doc(friendId).get();

      await richiesta.create({
        fromUsername: String(chiSegue.get('username') || ''),
        // La data dell'amicizia, non adesso: e' un follower di prima, e non
        // deve riaccendere il pallino dei follower nuovi.
        createdAt:
          event.data?.before?.get('since') ||
          admin.firestore.FieldValue.serverTimestamp(),
        tornato: true,
      });
    } catch (error) {
      if (error.code !== 6) {
        logger.error('follower non rimesso', { userId, friendId, error });
      }
    }
  }
);

exports.contaSeguiti = onDocumentWritten(
  'users/{userId}/following/{otherId}',
  async (event) => {
    const quanto = nataOMorta(event);

    if (quanto !== 0) {
      await sposta(event.params.userId, 'followingCount', quanto);
    }
  }
);

/**
 * Dopo quante ore di assenza si prova a richiamare qualcuno.
 *
 * **Dieci, ed erano tre giorni.** Il cambio non e' una taratura: e' un cambio
 * di ruolo. Finche' ogni missione nuova faceva squillare i telefoni, questo era
 * un "ci manchi" da spendere con parsimonia; adesso che gli annunci per
 * missione non ci sono piu', **e' l'unica cosa che riporta indietro chi non ha
 * ancora l'abitudine di aprire l'app** — e a tre giorni di distanza quella
 * abitudine non si forma, perche' nel frattempo non e' successo niente.
 *
 * Dieci ore e non ventiquattro perche' il richiamo parte alle sei di sera: con
 * ventiquattro chiedeva di aver saltato un giorno intero, e chi aveva aperto
 * l'app ieri a tarda sera restava fuori dal giro di oggi. Con dieci basta non
 * aver aperto **da stamattina**, che e' la differenza fra un richiamo che
 * arriva mentre la giornata si puo' ancora recuperare e uno che arriva quando
 * e' andata.
 *
 * Su CRASY una giornata e' un'unita' vera: le partecipazioni sono cinque al
 * giorno, la sfida cambia a mezzanotte, le gare scadono. Chi salta un giorno
 * non ha saltato un momento qualunque — ha saltato tutto quello che c'era.
 *
 * Quante volte arriva non lo decide questo numero ma quello qui sotto: dieci
 * ore allarga **chi** viene richiamato, non ogni quanto.
 */
const ORE_DI_ASSENZA = 10;

/**
 * Ogni quante ore si puo' richiamare la stessa persona.
 *
 * **Quarantotto.** Un richiamo al giorno diventa carta da parati: si smette di
 * leggerlo dopo tre volte, e la quarta e' quella in cui uno va nelle
 * impostazioni e spegne tutto — e spente restano spente per sempre, anche per
 * la fiamma sulla sua foto che gli avrebbe fatto piacere ricevere.
 *
 * Un giorno si, un giorno no: si nota ancora, e non stanca.
 */
const ORE_FRA_UN_RICHIAMO_E_L_ALTRO = 48;

/**
 * Richiama chi non si fa vedere da qualche giorno.
 *
 * **E' l'unica notifica che non nasce da un fatto.** Tutte le altre raccontano
 * qualcosa che e' successo a chi le riceve — una fiamma, un commento, una
 * vittoria — e per questo sono sempre benvenute. Questa invece la mandiamo noi
 * perche' ci fa comodo, e quel privilegio va speso con misura: solo dopo un
 * giorno di silenzio, non piu' di una ogni due giorni, e solo se ci sono
 * davvero delle gare aperte da guardare.
 *
 * Quest'ultima condizione e' la piu' importante: promettere "ci sono missioni
 * per te" e far trovare una schermata vuota e' peggio che non scrivere niente.
 */
exports.remindQuietUsers = onSchedule(
  { schedule: '0 18 * * *', timeZone: 'Europe/Rome' },
  async () => {
    const adesso = Date.now();
    const soglia = new Date(adesso - ORE_DI_ASSENZA * 3600000);
    const ultimoRichiamo = new Date(
      adesso - ORE_FRA_UN_RICHIAMO_E_L_ALTRO * 3600000
    );

    // **Prima si guarda se c'e' qualcosa da mostrare.** Senza gare aperte il
    // richiamo sarebbe una bugia, e una bugia sola basta a far spegnere le
    // notifiche a qualcuno per sempre.
    const gare = await db
      .collection('challenges')
      .where('endsAt', '>', new Date())
      .limit(1)
      .get();

    if (gare.empty) {
      logger.info('nessuna gara aperta: nessun richiamo');

      return;
    }

    // Le sei del pomeriggio e' l'ora in cui la gente ha il telefono in mano e
    // il tempo per uscire a fare una foto. Alle nove di mattina no.
    const assenti = await db
      .collection('users')
      .where('lastSeenAt', '<', soglia)
      .limit(200)
      .get();

    let mandati = 0;

    for (const persona of assenti.docs) {
      const dati = persona.data();
      const gia = dati.lastReminderAt?.toDate?.();

      if (gia && gia > ultimoRichiamo) {
        continue;
      }

      await db
        .collection('users')
        .doc(persona.id)
        .collection('notifications')
        .doc(`comeback__${new Date().toISOString().slice(0, 10)}`)
        .set({
          kind: 'comeback',
          actorId: '',
          actorUsername: '',
          challengeId: '',
          challengeTitle: '',
          createdAt: admin.firestore.FieldValue.serverTimestamp(),
        });

      await db.collection('users').doc(persona.id).set(
        { lastReminderAt: admin.firestore.FieldValue.serverTimestamp() },
        { merge: true }
      );

      mandati += 1;
    }

    logger.info('richiami mandati', { mandati, esaminati: assenti.size });
  }
);


/** Dove il server si segna le cose che ha gia' fatto. */
const MEMORIA = db.collection('system').doc('annunci');

/**
 * Annuncia la sfida del giorno.
 *
 * **E' l'unico annuncio che parte da noi**, ed e' uno al giorno. Gli annunci
 * per ogni missione nuova sono stati tolti: chiunque puo' lanciare una gara, e
 * il giorno in cui l'app va bene sono decine di telefoni che squillano per
 * decine di gare — nessuno le legge, e chi si stufa spegne le notifiche per
 * sempre, comprese quelle che gli servivano. La sfida del giorno invece e'
 * una, e' a un'ora fissa, ed e' la stessa per tutti: si riconosce e si
 * aspetta, invece di sorprendere.
 *
 * **Non a mezzanotte, quando comincia.** La sfida dura ventiquattro ore esatte
 * e si apre allo scoccare, ma una notifica a quell'ora la sente solo chi non
 * stava dormendo, e la sente male. Alle nove il telefono e' in mano a tutti, e
 * restano quindici ore per uscire a fare la foto.
 *
 * Il documento si trova per nome — le sfide si chiamano con la loro data —
 * quindi qui non c'e' nessuna ricerca: una lettura sola, sempre.
 */
exports.announceDailyChallenge = onSchedule(
  { schedule: '0 9 * * *', timeZone: 'Europe/Rome' },
  async () => {
    // `sv-SE` scrive le date come `2026-09-02`, che e' esattamente il nome che
    // hanno le sfide. Il fuso e' quello italiano: la sfida di oggi e' quella
    // di oggi qui, non a Greenwich.
    const oggi = new Date().toLocaleDateString('sv-SE', {
      timeZone: 'Europe/Rome',
    });

    const memoria = await MEMORIA.get();

    // **Una sola volta al giorno, anche se la sveglia suona due volte.** Una
    // funzione programmata puo' essere rieseguita: senza questo, un secondo
    // giro manderebbe lo stesso annuncio a tutti.
    if (memoria.data()?.ultimaSfida === oggi) {
      logger.info('sfida del giorno gia annunciata', { oggi });

      return;
    }

    const sfida = await db.collection('challenges').doc(`daily-${oggi}`).get();

    if (!sfida.exists) {
      // Le sfide si scrivono in anticipo (`tool/sfide_del_giorno.js`), fino a una
      // data: se sono finite, questo e' il posto in cui ce ne si accorge.
      logger.warn('nessuna sfida del giorno per oggi', { oggi });

      return;
    }

    const titolo = String(sfida.data().title || '').trim();

    await annuncia(
      titolo
        ? `Sfida del giorno: ${titolo}. Gratis, hai 24 ore`
        : 'C\'è la sfida del giorno. Gratis, hai 24 ore',
      { kind: 'daily', challengeId: sfida.id }
    );

    await MEMORIA.set({ ultimaSfida: oggi }, { merge: true });

    logger.info('sfida del giorno annunciata', { oggi, titolo });
  }
);


/**
 * Ogni quanto si puo' dire "ci sono nuove sfide per te".
 *
 * **Tre ore.** Non e' un limite tecnico ma il prezzo di non essere spenti: una
 * notifica per ogni gara creata vuol dire cinque squilli nel pomeriggio in cui
 * qualcuno si diverte a lanciarne cinque, e alla terza la gente non apre l'app
 * — va nelle impostazioni e spegne tutto. Spente restano spente per sempre,
 * anche per la fiamma sulla sua foto che le avrebbe fatto piacere ricevere.
 *
 * Chi lancia una gara mentre l'annuncio e' ancora caldo non perde niente: la
 * sua gara e' gia' in prima pagina, ed e' li' che la gente la trova.
 */
const ORE_FRA_UN_ANNUNCIO_E_L_ALTRO = 3;

/**
 * **Una gara esiste per gli altri solo quando il premio e' in cassa.**
 *
 * Il documento nasce prima del pagamento — `prizeStatus: 'unpaid'` — perche'
 * al pagamento serve qualcosa da pagare. Ma per chi guarda quella gara non c'e'
 * ancora: non compare in home, non si puo' fare. Annunciarla in quel momento
 * voleva dire far squillare tutti i telefoni per una gara che, se chi la lancia
 * chiude il foglio di Stripe, **non esistera' mai**: il tocco su "Paga e lancia"
 * bastava a mandare la notifica, pagato o no.
 *
 * Quindi gli annunci non guardano la nascita del documento ma **il momento in
 * cui diventa visibile**: subito per le gare senza soldi in palio, al passaggio
 * a `held` — quando Stripe conferma l'incasso — per tutte le altre. E' la stessa
 * regola con cui l'app decide cosa mostrare (`Challenge.isPayable`).
 */
function visibileATutti(dati) {
  if (!dati) {
    return false;
  }

  // Con i pagamenti spenti non c'e' niente da aspettare.
  if (process.env.CRASY_PAYMENTS !== 'on') {
    return true;
  }

  if (!dati.prizeCents) {
    return true;
  }

  return dati.prizeStatus === 'held' || dati.prizeStatus === 'paidOut';
}

/**
 * I dati della gara **se e' appena diventata visibile**, altrimenti `null`.
 *
 * Scatta una volta sola per gara: alla nascita se e' gratis, al pagamento se ha
 * un premio. Tutte le scritture dopo — voti, partecipanti, chiusura — trovano la
 * gara gia' visibile prima e non annunciano niente.
 */
function appenaApparsa(event) {
  const prima = event.data?.before?.data();
  const dopo = event.data?.after?.data();

  if (!visibileATutti(dopo) || visibileATutti(prima)) {
    return null;
  }

  return dopo;
}

/**
 * **Dice a tutti che c'e' una gara nuova da fare.**
 *
 * Riguarda solo le gare aperte a chiunque — quelle che compaiono nella scheda
 * delle challenge. Le missioni di party e le sfide mirate hanno gia' il loro
 * avviso, e va solo a chi le riguarda: annunciarle a tutti vorrebbe dire far
 * squillare diecimila telefoni per una cosa fra quattro amici.
 *
 * Non scrive niente nella campanella di nessuno. Una riga per persona sarebbe
 * una scrittura per persona — il conto piu' salato che questa app possa farsi —
 * per dire una cosa che sta gia' in prima pagina: qui serve solo ad accendere
 * lo schermo di chi non ha l'app aperta.
 */
// **Nome nuovo, e non per estetica.** Prima si chiamava `announceNewChallenge`
// e scattava sulla nascita del documento; Firebase non lascia cambiare il tipo
// di evento a una funzione gia' pubblicata, quindi questa e' una funzione nuova
// e la vecchia va cancellata al deploy (rispondere si' alla domanda del CLI).
exports.announceLiveChallenge = onDocumentWritten(
  'challenges/{challengeId}',
  async (event) => {
    // Non alla nascita del documento: quando la gara diventa vera. Vedi
    // `appenaApparsa`.
    const dati = appenaApparsa(event);

    if (!dati) {
      return;
    }

    const gara = { id: event.params.challengeId };

    // Fra amici no: quelle hanno gia' il loro avviso, e va a chi le riguarda.
    if (dati.scope === 'friends' || dati.targetUserId) {
      return;
    }

    // **La sfida del giorno nemmeno: il suo annuncio parte alle nove del suo
    // giorno** (`announceDailyChallenge`). Si scrivono in anticipo, un mese alla
    // volta, e senza questa riga scriverle voleva dire far squillare tutti i
    // telefoni per una gara che comincia fra tre settimane.
    if (dati.kind === 'daily') {
      return;
    }

    // Nata gia' finita, o programmata per un altro giorno: annunciarla adesso
    // vorrebbe dire mandare qualcuno a cercare una cosa che non c'e'.
    const finisce = dati.endsAt?.toMillis?.() || 0;

    if (finisce && finisce <= Date.now()) {
      return;
    }

    // **L'annuncio si prende una volta sola ogni tre ore, e il posto se lo
    // prende prima di parlare.** Due gare create nello stesso secondo
    // arriverebbero tutte e due qui dentro, leggerebbero la stessa memoria
    // vecchia e manderebbero due annunci identici: la transazione fa in modo
    // che a passare sia una sola, e l'altra se ne vada in silenzio.
    const limite = Date.now() - ORE_FRA_UN_ANNUNCIO_E_L_ALTRO * 3600000;

    // **Le missioni del fondo l'annuncio ce l'hanno sempre.**
    //
    // Il limite di uno ogni tre ore esiste per quando a lanciare sono le
    // persone: in una giornata viva sono dieci gare, e dieci notifiche le
    // spegne chiunque. Le missioni del fondo invece sono **tre al giorno, a
    // orari decisi**, e sono li' apposta per far tornare la gente: sono
    // esattamente le notifiche che devono arrivare.
    //
    // E' successo che ne partissero due e nessuno le vedesse, perche' poco
    // prima era uscito l'annuncio di una gara di qualcun altro e il posto era
    // gia' preso. Il posto se lo prendono lo stesso — cosi' una gara lanciata
    // da una persona subito dopo non raddoppia l'avviso — ma non lo aspettano.
    const dalFondo = dati.pagataDalFondo === true;

    const mando = await db.runTransaction(async (t) => {
      const memoria = await t.get(MEMORIA);
      const ultimo = memoria.get('ultimaGaraNuova')?.toMillis?.() || 0;

      if (!dalFondo && ultimo > limite) {
        return false;
      }

      t.set(
        MEMORIA,
        { ultimaGaraNuova: admin.firestore.FieldValue.serverTimestamp() },
        { merge: true }
      );

      return true;
    });

    if (!mando) {
      logger.info('gara nuova senza annuncio: troppo presto', { id: gara.id });

      return;
    }

    // **`newChallenge` e non un nome nuovo**, ed e' la differenza fra una
    // notifica che funziona oggi e una che funziona fra un mese: le app gia'
    // installate sanno gia' portare questo tipo alla scheda delle challenge —
    // il codice c'e' ancora, era rimasto senza nessuno che glielo mandasse.
    // Un tipo inventato adesso lo capirebbe solo chi aggiorna.
    await annuncia('Ci sono nuove sfide per te', {
      kind: 'newChallenge',
      challengeId: gara.id,
    });

    logger.info('gara nuova annunciata', { id: gara.id });
  }
);

/**
 * Un telefono appartiene a un account alla volta.
 *
 * **E' il difetto che faceva arrivare a uno le notifiche di un altro.** Chi
 * prova l'app con due account sullo stesso telefono — cosa normalissima mentre
 * si sviluppa, e non rara fra chi ha un profilo personale e uno di lavoro —
 * lasciava lo stesso indirizzo scritto in tutte e due le caselle. Da quel
 * momento il telefono riceveva **le notifiche di entrambi**: si metteva una
 * fiamma con un account e squillava per l'altro, come se ci si fosse avvisati
 * da soli.
 *
 * L'app toglie il proprio indirizzo quando qualcuno esce davvero, ma chi cambia
 * account senza uscire — o chi esce mentre la rete non va — lo lascia li'. E
 * dall'app non si puo' rimediare: le regole non lasciano a nessuno il permesso
 * di scrivere dentro la casella di qualcun altro, ed e' giusto cosi'.
 *
 * Quindi lo fa il server, appena l'indirizzo compare da qualche parte: lo cerca
 * ovunque e lo lascia **solo dove e' arrivato per ultimo**.
 */
exports.oneDevicePerAccount = onDocumentCreated(
  'users/{userId}/devices/{token}',
  async (event) => {
    const userId = event.params.userId;
    const token = event.params.token;

    // Si cerca per campo e non per nome del documento: il nome, in una query
    // sul gruppo di collezioni, vuole il percorso intero — che e' proprio
    // quello che non si conosce.
    const copie = await db
      .collectionGroup('devices')
      .where('token', '==', token)
      .get();

    const altrove = copie.docs.filter(
      (doc) => doc.ref.parent.parent.id !== userId
    );

    if (altrove.length === 0) {
      return;
    }

    await Promise.all(altrove.map((doc) => doc.ref.delete()));

    logger.info('telefono tolto dagli account vecchi', {
      userId,
      tolti: altrove.length,
    });
  }
);

/**
 * Un amico nuovo entra anche nelle gare fra amici gia' aperte.
 *
 * **Chi la puo' vedere e' scritto dentro la gara**, in `audience`, e quella
 * lista si scrive una volta sola: al lancio, con gli amici di quel momento. E'
 * la scelta giusta per come si leggono le gare — le regole non devono andare a
 * leggere l'elenco degli amici per ogni gara di ogni schermata, che vorrebbe
 * dire pagare una lettura in piu' a testa e, oltre una certa quantita', vedersi
 * rifiutare la query da Firestore.
 *
 * Il prezzo pero' e' che quella lista **invecchia**: chi diventa amico un'ora
 * dopo il lancio non vede una gara che dura sei ore, e non c'e' niente
 * nell'app che glielo spieghi. Non e' un dettaglio di poco conto: uno aggiunge
 * un amico **proprio perche'** gli ha detto di quella gara, apre la scheda
 * degli amici, e la trova vuota.
 *
 * Qui la lista si tiene aggiornata. L'amicizia sono due documenti — uno per
 * parte — e questa funzione scatta su tutti e due: quello di A aggiunge A alle
 * gare di B, quello di B aggiunge B alle gare di A. Nessuno dei due caso va
 * scritto a mano, la simmetria viene da sola.
 *
 * **Solo le gare ancora aperte.** Una finita non si puo' piu' giocare, e
 * infilarcisi dentro vorrebbe dire comparire fra i destinatari di una cosa che
 * si e' persa per definizione. `arrayUnion` non aggiunge due volte, quindi
 * un'amicizia disfatta e rifatta non gonfia niente.
 */
/**
 * Quante persone al massimo si avvisano quando nasce una missione di party.
 *
 * **Cento, e l'elenco dei destinatari puo' arrivare a trecento.** Non e' un
 * limite di spesa: e' un limite di senso. Una missione riservata "agli amici"
 * con trecento destinatari non e' piu' una cosa fra amici, e trecento telefoni
 * che squillano insieme sono esattamente l'annuncio di massa che questa app ha
 * smesso di mandare. Chi ha piu' di cento amici la vede lo stesso, aprendo il
 * party.
 */
const AMICI_DA_AVVISARE = 100;

/**
 * Avvisa gli amici quando nasce una **missione del party**.
 *
 * **E' l'unica notizia "c'e' una missione nuova" rimasta**, ed e' diversa dagli
 * annunci che sono stati tolti per una ragione sola: chi la riceve. Quegli
 * annunci andavano a tutti, per ogni gara pubblica che qualcuno lanciasse —
 * decine di telefoni che squillano per gare che non riguardano nessuno, finche'
 * qualcuno si stufa e spegne le notifiche, comprese quelle che gli servivano.
 *
 * Questa va **solo a chi sta dentro `audience`**, cioe' agli amici di chi l'ha
 * lanciata al momento del lancio. Li riguarda per definizione, ed e' l'unico
 * modo in cui possono sapere che c'e' qualcosa: una missione di party vive solo
 * dentro la scheda Party, che nessuno ha motivo di aprire se non sa che c'e'
 * qualcosa dentro.
 *
 * **Le sfide mirate non passano di qui.** Quelle le annuncia il telefono che le
 * lancia, nel momento in cui le lancia, con il nome di chi e' stato sfidato
 * dentro — vedi `DuelController`. Avvisarle anche da qui vorrebbe dire due
 * notifiche per la stessa sfida.
 *
 * Il nome del documento porta dentro la missione: se questa funzione venisse
 * rieseguita, riscriverebbe le stesse righe invece di crearne di nuove, e il
 * push parte solo sulla **nascita** di un documento.
 */
// Nome nuovo per lo stesso motivo di `announceLiveChallenge`: la vecchia
// `notifyFriendsOnPartyChallenge` scattava sulla nascita e va cancellata.
exports.notifyFriendsOnLivePartyChallenge = onDocumentWritten(
  'challenges/{challengeId}',
  async (event) => {
    // Come l'annuncio a tutti: una missione con un premio non pagato non la
    // vede nessuno, e avvisare gli amici vorrebbe dire mandarli a cercarla.
    const dati = appenaApparsa(event);

    if (!dati) {
      return;
    }

    // Solo le riservate al gruppo, e solo quelle senza un destinatario unico.
    if (dati.scope !== 'friends' || dati.targetUserId) {
      return;
    }

    // Chi l'ha lanciata, anche in anonimo: serve solo a non avvisare lui.
    const autore = await autoreDi(event.params.challengeId, dati);
    const nome = String(dati.createdByUsername || '');
    const anonimo = dati.anonimo === true;
    const titolo = String(dati.title || '');
    const destinatari = (dati.audience || [])
      .filter((id) => typeof id === 'string' && id && id !== '*' && id !== autore)
      .slice(0, AMICI_DA_AVVISARE);

    if (destinatari.length === 0) {
      return;
    }

    const scrittura = db.batch();

    for (const id of destinatari) {
      scrittura.set(
        db
          .collection('users')
          .doc(id)
          .collection('notifications')
          .doc(`party_${event.params.challengeId}`),
        {
          kind: 'partyMission',
          // **In anonimo, niente nome e niente faccia.** La campanella mostra
          // la foto di `actorId`: lasciarlo scritto vorrebbe dire firmare la
          // missione proprio dove la si annuncia.
          actorId: anonimo ? '' : autore,
          actorUsername: anonimo ? '' : nome,
          ...(anonimo ? { anonimo: true } : {}),
          challengeId: event.params.challengeId,
          challengeTitle: titolo,
          createdAt: admin.firestore.FieldValue.serverTimestamp(),
        }
      );
    }

    await scrittura.commit();

    logger.info('missione di party annunciata agli amici', {
      challengeId: event.params.challengeId,
      quanti: destinatari.length,
    });
  }
);

exports.openFriendChallengesToNewFriend = onDocumentCreated(
  'users/{userId}/friends/{friendId}',
  async (event) => {
    const nuovo = String(event.params.userId || '');
    const padrone = String(event.params.friendId || '');

    if (!nuovo || !padrone || nuovo === padrone) {
      return;
    }

    const adesso = admin.firestore.Timestamp.now();

    // Le gare **sue**, riservate agli amici, non ancora scadute. Il tetto e'
    // basso di proposito: sono le gare aperte di una persona sola, e se
    // qualcuno ne avesse lanciate cinquanta insieme il problema sarebbe
    // quello, non questa funzione.
    //
    // **Le anonime restano fuori, apposta.** Hanno l'autore vuoto, quindi
    // questa ricerca non le trova: e va bene cosi'. Una missione che compare
    // a un amico nuovo un attimo dopo l'amicizia direbbe chi l'ha lanciata.
    const aperte = await admin
      .firestore()
      .collection('challenges')
      .where('createdByUserId', '==', padrone)
      .where('endsAt', '>', adesso)
      .limit(50)
      .get();

    const daAprire = aperte.docs.filter((doc) => {
      const dati = doc.data() || {};
      const pubblica = (dati.audience || ['*']).includes('*');

      // **Le pubbliche si saltano.** Hanno `*` dentro `audience`: aggiungerci
      // un identificativo non cambierebbe chi le vede, e allungherebbe una
      // lista che ha un tetto di trecento nelle regole.
      if (pubblica || dati.scope !== 'friends') {
        return false;
      }

      // **Una sfida mirata non si apre a nessun altro.** E' una cosa fra due
      // persone: allargarla a un amico arrivato dopo vorrebbe dire far leggere
      // a un terzo una sfida che non lo riguarda, e far comparire quella riga
      // nel suo party come se fosse sua.
      if (dati.targetUserId) {
        return false;
      }

      const quanti = (dati.audience || []).length;

      // Il tetto delle regole e' trecento. Superarlo qui vorrebbe dire scrivere
      // un documento che poi **nessuno puo' piu' aggiornare**, nemmeno per
      // correggerlo: la regola guarda la dimensione a ogni scrittura.
      return quanti < 300 && !(dati.audience || []).includes(nuovo);
    });

    if (daAprire.length === 0) {
      return;
    }

    const scrittura = admin.firestore().batch();

    for (const doc of daAprire) {
      scrittura.update(doc.ref, {
        audience: admin.firestore.FieldValue.arrayUnion(nuovo),
      });
    }

    await scrittura.commit();

    logger.info('Gare fra amici aperte a chi e\' arrivato dopo', {
      nuovo,
      padrone,
      quante: daAprire.length,
    });
  }
);

/**
 * Tiene il conto delle fiamme, al posto del telefono.
 *
 * **Prima lo faceva chi votava, e a numeri veri si rompeva.** La fiamma e il
 * contatore stavano nella stessa transazione: duecento persone che votano la
 * stessa foto negli ultimi trenta secondi si scontrano tutte su **quel**
 * documento — Firestore ne regge circa una scrittura al secondo — e la
 * transazione che perde non rallenta, **fallisce**. Una fiamma persa, in una
 * gara con dei soldi in palio, proprio nel minuto in cui la gente vota.
 *
 * Adesso il telefono scrive soltanto il proprio voto: un documento per persona,
 * dove non c'e' nessuno con cui scontrarsi. Il contatore lo muove questa
 * funzione, e **se trova traffico riprova invece di arrendersi** — un secondo
 * di ritardo su un numero, invece di un voto perso.
 *
 * **E il numero non si vede mentre si vota**, quindi il ritardo non lo nota
 * nessuno: durante una gara le fiamme sono nascoste a tutti tranne che
 * all'autore della foto. Vedi `visibleVotes` nell'app.
 *
 * `increment` e non una lettura seguita da una scrittura: e' un'operazione che
 * il database sa fare da solo, senza bisogno che qualcuno legga prima — ed e'
 * l'unica forma che regge due scritture arrivate nello stesso istante.
 */
exports.countVote = onDocumentWritten(
  {
    document: 'users/{userId}/votes/{voteId}',
    // **Se non riesce, riprova.** Prima ogni errore finiva in un avviso nei
    // log e la fiamma restava data ma non contata: un numero piu' basso di
    // quello che dicevano le notifiche, in una gara con dei soldi in palio.
    // Riprovare e' sicuro perche' ogni evento si conta una volta sola: vedi
    // il segno in `fiammeContate` qui sotto.
    retry: true,
  },
  async (event) => {
    const prima = event.data?.before;
    const dopo = event.data?.after;

    const cera = prima?.exists ?? false;
    const ce = dopo?.exists ?? false;

    // Nato o morto. Un voto che viene riscritto uguale non cambia il conto.
    if (cera === ce) {
      return;
    }

    const dati = (ce ? dopo.data() : prima.data()) || {};
    const challengeId = String(dati.challengeId || '');
    const entryId = String(dati.entryId || '');

    if (!challengeId || !entryId) {
      logger.warn('voto senza gara o senza foto', { path: event.data?.after?.ref.path });

      return;
    }

    // Una fiamma tolta qui sotto perche' oltre il limite non era mai stata
    // contata: togliendola non si toglie niente.
    if (!ce && dati.scartata === true) {
      return;
    }

    const gara = await db.collection('challenges').doc(challengeId).get();

    if (!gara.exists) {
      return;
    }

    // **A conti rifatti non si tocca piu' niente.** Chiudendo la gara le
    // fiamme si contano dai voti stessi — vedi `fiammeVereDi` — e i numeri
    // giusti vengono riscritti. Un evento arrivato in ritardo li sposterebbe
    // di nuovo, e la classifica finale non direbbe piu' chi ha vinto.
    if (gara.get('fiammeRicontate') === true) {
      return;
    }

    // **Dopo la sirena una fiamma non la toglie chi l'ha data**: le regole
    // non lo lasciano fare. Se sparisce e' il server che ripulisce un account
    // cancellato, e il risultato di una gara finita non cambia per questo.
    const fine = gara.get('endsAt');

    if (!ce && fine && Date.parse(event.time) >= fine.toMillis()) {
      return;
    }

    // **Tre per gara, e lo sa anche il server.** L'app le conta da se', ma
    // all'avvio — prima che arrivasse l'elenco dei voti — ne lasciava dare
    // di piu', e chi scrive sul database direttamente non passa dall'app.
    if (ce) {
      const quante = await db
        .collection('users')
        .doc(event.params.userId)
        .collection('votes')
        .where('challengeId', '==', challengeId)
        .count()
        .get();

      if (quante.data().count > FIAMME_PER_GARA) {
        try {
          await dopo.ref.update({ scartata: true });
          await dopo.ref.delete();
        } catch (error) {
          // Tolta nel frattempo da chi l'aveva data: e' gia' a posto.
          if (error.code !== 5) {
            throw error;
          }
        }

        logger.warn('fiamma oltre le tre della gara: tolta', {
          userId: event.params.userId,
          challengeId,
        });

        return;
      }
    }

    const foto = db
      .collection('challenges')
      .doc(challengeId)
      .collection('entries')
      .doc(entryId);

    // **Ogni evento si conta una volta sola.** Firebase consegna questi
    // eventi "almeno una volta": capita, di rado, che lo stesso arrivi due
    // volte, e con il riprovare acceso capitera' di piu'. Il segno e
    // l'incremento partono insieme: se il segno c'e' gia', non parte nessuno
    // dei due.
    const scrittura = db.batch();

    scrittura.create(db.collection('fiammeContate').doc(event.id), {
      at: admin.firestore.FieldValue.serverTimestamp(),
      challengeId,
      entryId,
      delta: ce ? 1 : -1,
    });
    scrittura.update(foto, {
      votes: admin.firestore.FieldValue.increment(ce ? 1 : -1),
    });

    try {
      await scrittura.commit();
    } catch (error) {
      // 6 = gia' esiste: questo evento e' gia' stato contato.
      if (error.code === 6) {
        return;
      }

      // 5 = non trovato. **La foto puo' non esserci piu'**: una gara
      // cancellata, una foto tolta dalle segnalazioni. Il voto resta nella
      // cartella di chi l'ha dato e non ha piu' niente da contare.
      if (error.code === 5) {
        logger.warn(`Fiamma non contata su ${challengeId}/${entryId}: la foto non c'e' piu'.`);

        return;
      }

      throw error;
    }
  }
);

/** Quante fiamme ha ognuno in una gara: `Challenge.firesPerChallenge` nell'app. */
const FIAMME_PER_GARA = 3;

/**
 * **Le fiamme di una gara contate dai voti, non dal contatore.**
 *
 * Il contatore sulla foto lo muove `countVote` un attimo dopo il voto: di
 * solito un secondo, a volte di piu'. Chi apre la gara alla sirena la fa
 * chiudere subito, e le fiamme degli ultimi secondi potevano non essere ancora
 * arrivate sul numero: il premio andava a chi era primo un secondo prima.
 *
 * I voti invece sono gia' tutti li': dopo la sirena le regole non ne lasciano
 * scrivere ne' togliere. Contarli e' il risultato esatto. E si contano come
 * dice la gara, non come sono scritti: una fiamma per foto per persona, tre
 * per persona, niente alla propria foto — anche per i voti scritti prima che
 * le regole lo imponessero.
 *
 * Torna `null` se non si riesce (per esempio l'indice non e' ancora pronto):
 * allora decide il contatore, come prima.
 */
async function fiammeVereDi(challengeId) {
  try {
    const voti = await db
      .collectionGroup('votes')
      .where('challengeId', '==', challengeId)
      .get();
    const perPersona = new Map();

    for (const voto of voti.docs) {
      const chi = voto.ref.parent.parent ? voto.ref.parent.parent.id : '';
      const foto = String(voto.get('entryId') || '');

      if (!chi || !foto || foto === chi) {
        continue;
      }

      const quando = voto.get('createdAt');
      const elenco = perPersona.get(chi) || [];

      elenco.push({ foto, quando: quando ? quando.toMillis() : 0 });
      perPersona.set(chi, elenco);
    }

    const conti = new Map();

    for (const elenco of perPersona.values()) {
      elenco.sort((a, b) => a.quando - b.quando);

      const date = new Set();

      for (const { foto } of elenco) {
        if (date.size >= FIAMME_PER_GARA) {
          break;
        }

        if (!date.has(foto)) {
          date.add(foto);
          conti.set(foto, (conti.get(foto) || 0) + 1);
        }
      }
    }

    return conti;
  } catch (error) {
    logger.warn('Fiamme non ricontate dai voti: decide il contatore.', {
      challengeId,
      errore: error.message,
    });

    return null;
  }
}

/**
 * Tiene il conto di quanti sono in gara, al posto del telefono.
 *
 * **Stessa storia delle fiamme, e stessa cura.** Il numero stava nella stessa
 * transazione della partecipazione: mille persone che entrano nella sfida del
 * giorno nel minuto dopo la notifica si scontravano tutte sul documento della
 * gara, e chi perdeva lo scontro **non vedeva rallentare l'invio: lo vedeva
 * fallire**. Con la foto gia' scattata.
 *
 * Adesso la partecipazione si scrive da sola, e il conteggio arriva subito
 * dopo. Il numero puo' restare indietro di un secondo — nessuno guarda quel
 * numero con il cronometro — ma **la partecipazione non si perde piu'**.
 *
 * La sottrazione, quando una foto viene rifiutata dal controllo, sta gia' in
 * `moderateEntryPhoto`: le due si compensano.
 */
/**
 * **Chi si ritira libera il posto, e lascia una lapide.**
 *
 * Togliere la propria foto da una gara in corso era vietato: le regole lo
 * permettevano solo a gara finita, cioe' quando non serve piu' a niente. Chi si
 * pentiva — una foto venuta male, un posto che non voleva piu' far vedere, un
 * ripensamento — non aveva nessuna strada.
 *
 * Aprirlo pero' tocca due cose che la cancellazione da sola non sistema.
 *
 * **Il conteggio.** `countParticipant` sale alla creazione e non scendeva mai:
 * senza questa funzione, ogni ritiro bruciava un posto per sempre. Una gara da
 * dieci con tre ritiri ne accetterebbe sette.
 *
 * **La foto.** Resterebbe su Storage: un file che nessuno vede piu', che
 * continuiamo a pagare, e soprattutto che continua a esistere dopo che qualcuno
 * ha chiesto di toglierlo. Quando uno dice "non voglio piu' che ci sia", il
 * minimo e' che non ci sia.
 *
 * **E la lapide, che e' la parte meno ovvia.** Senza, ritirarsi e ripartecipare
 * diventa cambiare la mano dopo aver visto le carte: mandi una foto, guardi
 * quante fiamme prende, la togli e ne mandi un'altra. E' esattamente la cosa
 * che l'app impedisce non lasciando sostituire la foto. Qui resta scritto chi
 * si e' ritirato, e le regole non lo fanno rientrare in quella gara.
 *
 * Il diritto di andarsene resta intero. Quello di rigiocare il turno no.
 */
exports.freeSlotOnEntryRemoved = onDocumentDeleted(
  'challenges/{challengeId}/entries/{entryId}',
  async (event) => {
    const { challengeId, entryId } = event.params;
    const dati = event.data?.data() || {};

    // **A gara finita non e' un ritiro: e' la pulizia.** Le partecipazioni di
    // una gara vecchia le cancella `purgeOldChallenges`, e prima questa
    // funzione le trattava come foto ritirate: contava un partecipante in
    // meno, scriveva la lapide, e **buttava il file — anche quello della foto
    // che aveva vinto**, cioe' il trofeo. Dei file di una gara finita si
    // occupa solo la pulizia, che sa quale tenere.
    const gara = await db.collection('challenges').doc(challengeId).get();
    const fine = gara.exists ? gara.get('endsAt') : null;

    if (!gara.exists || !fine || fine.toMillis() <= Date.now()) {
      return;
    }

    try {
      await db
        .collection('challenges')
        .doc(challengeId)
        .update({
          participantsCount: admin.firestore.FieldValue.increment(-1),
        });
    } catch (error) {
      logger.warn(`Posto non liberato su ${challengeId}.`, error);
    }

    // **La lapide la scrive il server, non il telefono.** Scritta dall'app
    // sarebbe un documento che chi si ritira puo' anche non scrivere — e chi
    // non la scrive rientra.
    try {
      await db
        .collection('challenges')
        .doc(challengeId)
        .collection('withdrawn')
        .doc(entryId)
        .set({
          at: admin.firestore.FieldValue.serverTimestamp(),
        });
    } catch (error) {
      logger.error(`Lapide non scritta su ${challengeId}/${entryId}.`, error);
    }

    // Le fiamme che aveva preso tornano a chi gliele aveva date: la foto non
    // si vede piu', e senza questo restavano contate fra le tre di ognuno.
    // **Solo a gara aperta**: a gara finita le fiamme non servono piu' a
    // nessuno, e qui passa anche lo spazzino che svuota le gare vecchie — una
    // ricerca per ogni foto buttata sarebbe solo un conto da pagare.
    // Qui la gara e' aperta per forza: vedi sopra.
    await liberaLeFiamme(challengeId, entryId);

    const path = dati.storagePath;

    if (!path) {
      return;
    }

    try {
      const magazzino = magazzinoDi(dati);

      // La foto e la sua miniatura: salgono insieme, se ne vanno insieme.
      await magazzino.file(path).delete({ ignoreNotFound: true });
      await magazzino.file(miniaturaDi(path)).delete({ ignoreNotFound: true });
    } catch (error) {
      logger.warn(`Foto di ${entryId} non cancellata.`, error);
    }
  }
);

exports.countParticipant = onDocumentCreated(
  'challenges/{challengeId}/entries/{entryId}',
  async (event) => {
    try {
      await db
        .collection('challenges')
        .doc(event.params.challengeId)
        .update({
          participantsCount: admin.firestore.FieldValue.increment(1),
        });
    } catch (error) {
      logger.warn(
        `Partecipante non contato su ${event.params.challengeId}.`,
        error
      );
    }
  }
);

/**
 * **Dice a chi e' gia' in gara che e' scesa un'altra persona.**
 *
 * ## Perche' non bastava quella che c'era
 *
 * Di partecipazioni l'app ne annunciava una sola, e andava a chi **ha lanciato
 * la missione**: la sua gara si riempie, ed e' una buona notizia. Chi invece
 * aveva mandato la foto e stava aspettando il risultato non riceveva niente —
 * e per lui la notizia e' l'opposto: da quel momento il premio se lo gioca con
 * una persona in piu', e la foto che un'ora prima era la migliore delle tre
 * magari adesso non lo e'.
 *
 * E' l'unica notizia dell'app che riporta indietro chi aveva gia' fatto la sua
 * mossa. Tutte le altre arrivano a cose fatte: questa arriva mentre la gara e'
 * ancora aperta, quando tornare a guardare serve ancora a qualcosa.
 *
 * ## Perche' la scrive il server
 *
 * Perche' chi partecipa non ha, e non deve avere, l'elenco di chi altro
 * partecipa: gliene servirebbero i nomi per scrivere a ognuno, e quello e' un
 * elenco di persone che si legge dalla gara e non da un telefono. E perche'
 * una ventina di scritture lanciate da un telefono che puo' morire a meta'
 * avvisano mezza gara e l'altra meta' no.
 *
 * ## Le tre volte in cui non parte
 *
 * **Nelle sfide a due.** Li' di rivali ce n'e' uno, lo si conosce per nome, e
 * la sua mossa ha gia' una notifica sua (`duelCompleted`).
 *
 * **A chi ha lanciato la missione.** Riceve gia' `participation` per la stessa
 * cosa, e due notifiche per un fatto solo sono una notifica rotta.
 *
 * **Oltre i trenta in gara.** Non e' un limite tecnico ma una soglia di senso:
 * in una gara da sei persone una in piu' cambia davvero le probabilita', in una
 * da duecento non cambia niente e il telefono squillerebbe tutto il giorno per
 * nulla. Una notifica che arriva sempre e' una notifica che non si legge mai.
 */
exports.avvisaIRivali = onDocumentCreated(
  'challenges/{challengeId}/entries/{entryId}',
  async (event) => {
    const { challengeId } = event.params;
    const entry = event.data;
    const sfidante = entry && entry.get('userId');

    if (!sfidante) {
      return;
    }

    try {
      const gara = await db.collection('challenges').doc(challengeId).get();

      if (!gara.exists || gara.get('targetUserId')) {
        return;
      }

      const padrone = await autoreDi(gara);

      // **In anonimo l'avviso a chi l'ha lanciata lo scrive il server.** Di
      // solito lo scrive il telefono di chi partecipa, che pero' di una gara
      // anonima non sa — e non deve sapere — a chi mandarlo.
      if (gara.get('anonimo') === true && padrone && padrone !== sfidante) {
        await scriviAChiSiENascosto(
          padrone,
          `gara_${challengeId}_${sfidante}`,
          {
            kind: 'participation',
            actorId: sfidante,
            actorUsername: entry.get('authorName') || '',
            challengeId,
            challengeTitle: gara.get('title') || '',
          }
        );
      }

      // Si leggono trentuno partecipazioni e non trenta: con la trentunesima in
      // mano si sa di essere oltre la soglia senza dover contare tutto.
      const dentro = await db
        .collection('challenges')
        .doc(challengeId)
        .collection('entries')
        .limit(31)
        .get();

      if (dentro.size > 30) {
        return;
      }

      const rivali = new Set();

      dentro.forEach((foto) => {
        const chi = foto.get('userId');

        if (chi && chi !== sfidante && chi !== padrone) {
          rivali.add(chi);
        }
      });

      if (rivali.size === 0) {
        return;
      }

      // **Il nome del documento porta dentro chi e' scesa in gara**, quindi un
      // secondo passaggio sulla stessa partecipazione riscrive la stessa riga
      // invece di aggiungerne una: la push si aggancia alla nascita di un
      // documento, e riscriverne uno che esiste non fa squillare niente.
      const riga = {
        kind: 'rival',
        actorId: sfidante,
        actorUsername: entry.get('authorName') || '',
        challengeId,
        challengeTitle: gara.get('title') || '',
        // **La foto, cosi' il tocco atterra su quella e non sulla gara.** La
        // domanda di chi legge questa notifica e' una sola — *con cosa prova a
        // battermi?* — e farla finire su una griglia da cui cercare la foto
        // nuova e' farle fare il lavoro che il server ha gia' fatto.
        entryId: event.params.entryId,
        createdAt: admin.firestore.FieldValue.serverTimestamp(),
      };

      const mazzo = db.batch();

      rivali.forEach((chi) => {
        mazzo.set(
          db
            .collection('users')
            .doc(chi)
            .collection('notifications')
            .doc(`rivale_${challengeId}_${sfidante}`),
          riga
        );
      });

      await mazzo.commit();

      logger.info('rivali avvisati', { challengeId, quanti: rivali.size });
    } catch (error) {
      logger.warn(`Rivali non avvisati su ${challengeId}.`, error);
    }
  }
);

/**
 * **La serie: da quanti giorni di fila partecipa.**
 *
 * Era l'unica cosa che legava un giorno al successivo, e non c'era: ogni
 * mattina CRASY ricominciava da zero, e chi aveva giocato dieci giorni di
 * seguito non aveva niente che lo dicesse — a lui, e agli altri.
 *
 * **La conta il server e non il telefono**, per la stessa ragione per cui non
 * e' il telefono a dire quanti soldi hai in portafoglio: un numero che vale
 * qualcosa, scritto da chi lo possiede, non e' un numero. Qui l'app non puo'
 * toccarlo — le regole glielo vietano — e questa funzione lo muove solo quando
 * arriva una foto vera in una gara vera.
 *
 * ## Quando si rompe
 *
 * Si rompe saltando **un giorno intero**, e non e' una scelta morbida: a
 * mezzanotte la gara del giorno cambia, e chi partecipa la sera e poi la
 * mattina dopo ha giocato due giorni diversi a sei ore di distanza. Contare le
 * ventiquattro ore invece dei giorni di calendario spezzerebbe la serie a
 * qualcuno che non ha saltato niente — ed e' il tipo di ingiustizia che non si
 * spiega e fa smettere.
 *
 * Il giorno e' quello italiano, non quello di Greenwich: una foto mandata
 * all'una di notte deve contare per la notte appena passata, come la conta chi
 * l'ha scattata.
 */
exports.aggiornaLaSerie = onDocumentCreated(
  'challenges/{challengeId}/entries/{entryId}',
  async (event) => {
    const entry = event.data;
    const userId = entry && entry.get('userId');

    if (!userId) {
      return;
    }

    // Il giorno come lo vive chi gioca, non come lo vede il server. Senza il
    // fuso, fra l'una e le due di notte la data cambierebbe un'ora dopo che e'
    // cambiata sul telefono di chi ha mandato la foto.
    const oggi = new Intl.DateTimeFormat('en-CA', {
      timeZone: 'Europe/Rome',
    }).format(new Date());

    const utente = db.collection('users').doc(userId);

    try {
      const record = await db.runTransaction(async (giro) => {
        const profilo = await giro.get(utente);

        if (!profilo.exists) {
          return null;
        }

        const ultimo = profilo.get('lastPlayedOn') || '';

        // Gia' contato oggi. **Succede sempre**: cinque partecipazioni al
        // giorno vuol dire cinque passaggi di qui, e senza questa riga la
        // serie direbbe cinque giorni dopo un pomeriggio.
        if (ultimo === oggi) {
          return null;
        }

        const ieri = new Intl.DateTimeFormat('en-CA', {
          timeZone: 'Europe/Rome',
        }).format(new Date(Date.now() - 24 * 60 * 60 * 1000));

        const serie = ultimo === ieri ? (profilo.get('streak') || 0) + 1 : 1;
        const migliore = Math.max(serie, profilo.get('bestStreak') || 0);

        giro.update(utente, {
          streak: serie,
          bestStreak: migliore,
          lastPlayedOn: oggi,
        });

        return migliore;
      });

      // **Il record della serie entra nel gioco** (il traguardo "Costante").
      // Si legge da qui e non si ricalcola: la serie e' una sola, e la conta
      // questa funzione. Un gioco che non si aggiorna non ferma la serie.
      if (record) {
        await gioco.proteggi(
          () => gioco.registra(userId, { metrica: 'serieRecord', valore: record }),
          'serie'
        );
      }
    } catch (error) {
      logger.warn(`Serie non aggiornata per ${userId}.`, error);
    }
  }
);

/**
 * **Il livello nuovo, detto con una notifica.** Solo questo: le sfide fatte si
 * festeggiano dentro l'app, mentre la si usa. Una notifica per ogni sfida
 * sarebbero quattro al giorno per la stessa cosa — e una notifica che arriva
 * sempre e' una notifica che si spegne.
 */
exports.avvisaDelLivello = onDocumentUpdated('gioco/{userId}', async (event) => {
  const prima = Number(event.data.before.get('livello')) || 1;
  const dopo = Number(event.data.after.get('livello')) || 1;

  if (dopo <= prima) {
    return;
  }

  const giocate = await gioco.leRegole();
  const livello = giocate.livelli.find((l) => l.numero === dopo);

  await mandaAUnaPersona(
    event.params.userId,
    livello ? `Sei salito al livello ${dopo}: ${livello.nome}` : `Sei salito al livello ${dopo}`,
    { kind: 'livello' }
  );
});

/**
 * **Spegne le serie di chi ha saltato un giorno.**
 *
 * Senza questa, un numero vecchio resterebbe scritto per sempre: chi ha
 * giocato dieci giorni di fila e poi e' sparito per un mese continuerebbe a
 * mostrare "10 giorni" sul proprio profilo, e la serie smetterebbe di voler
 * dire qualcosa per tutti — anche per chi la sta facendo davvero.
 *
 * Gira una volta al giorno a notte fonda, quando la gente dorme e nessuno
 * guarda il proprio profilo mentre il numero cambia.
 */
exports.spegniLeSerieInterrotte = onSchedule(
  { schedule: '15 3 * * *', timeZone: 'Europe/Rome' },
  async () => {
    const ieri = new Intl.DateTimeFormat('en-CA', {
      timeZone: 'Europe/Rome',
    }).format(new Date(Date.now() - 24 * 60 * 60 * 1000));

    // Chi ha giocato ieri o oggi tiene la sua serie. Tutti gli altri l'hanno
    // persa — e si cercano solo quelli che ne hanno ancora una da perdere.
    const interrotte = await db
      .collection('users')
      .where('streak', '>', 0)
      .where('lastPlayedOn', '<', ieri)
      .limit(500)
      .get();

    if (interrotte.empty) {
      return;
    }

    const scrittura = db.batch();

    for (const profilo of interrotte.docs) {
      // `bestStreak` non si tocca: il record e' una cosa fatta, e le cose
      // fatte non si cancellano perche' uno ha saltato un giorno.
      scrittura.update(profilo.ref, { streak: 0 });
    }

    await scrittura.commit();

    logger.info(`Serie interrotte: ${interrotte.size}.`);
  }
);

// **Gli amici che hai gia' in rubrica.** Vedi rubrica.js: l'indice dei numeri
// vive solo sul server, e i numeri che arrivano dalla rubrica non si scrivono
// da nessuna parte.
exports.aggiornaIndiceRubrica = require('./rubrica').aggiornaIndiceRubrica;
exports.trovaDallaRubrica = require('./rubrica').trovaDallaRubrica;

/**
 * **"C'e' una versione nuova": push a ogni telefono, email a ogni iscritto.**
 *
 * Parte creando un documento in `annunci` dalla console di Firebase. Nessuno
 * dall'app lo puo' scrivere: le regole su `annunci` non esistono, quindi e'
 * tutto chiuso.
 *
 * Campi, tutti facoltativi:
 *
 * - `linkIos`, `linkAndroid`: dove si scarica. Finiscono nell'email.
 * - `testoIos`, `testoAndroid`: la frase della notifica, per sistema.
 * - `push`, `email`: `false` per saltarne uno.
 *
 * **Arriva anche alle versioni vecchie**, ed e' tutto il motivo per cui passa
 * di qui: la notifica la mostra il telefono, non l'app, quindi non serve che
 * la versione installata sappia niente di aggiornamenti. Si bussa a ogni
 * indirizzo uno per uno — non dal canale `tutti`, a cui le versioni piu'
 * vecchie non si sono mai iscritte — e ognuno riceve il testo del suo sistema:
 * a un iPhone "apri TestFlight", a un Android "scarica dal link".
 *
 * **Una volta sola.** Il documento si segna prima di spedire: se la funzione
 * venisse richiamata sullo stesso documento, la seconda volta trova il segno e
 * si ferma, invece di mandare a tutti la stessa email due volte.
 */
exports.annunciaAggiornamento = onDocumentCreated(
  {
    document: 'annunci/{id}',
    secrets: [posta.SMTP_PASSWORD, posta.RESEND_API_KEY],
    timeoutSeconds: 540,
    memory: '512MiB',
  },
  async (event) => {
    const ref = event.data?.ref;
    const dati = event.data?.data() || {};

    if (!ref) {
      return;
    }

    const libero = await db.runTransaction(async (t) => {
      const ora = await t.get(ref);

      if (ora.get('stato')) {
        return false;
      }

      t.update(ref, { stato: 'in corso' });

      return true;
    });

    if (!libero) {
      return;
    }

    const esito = { push: null, email: null };

    try {
      if (dati.push !== false) {
        esito.push = await pushAggiornamento({
          ios:
            dati.testoIos ||
            "C'è una nuova versione di CRASY. Apri TestFlight e tocca AGGIORNA.",
          android:
            dati.testoAndroid ||
            "C'è una nuova versione di CRASY. Scaricala dal link che ti abbiamo mandato per email.",
        });
      }

      if (dati.email !== false) {
        esito.email = await emailAggiornamento({
          linkIos: dati.linkIos || '',
          linkAndroid: dati.linkAndroid || '',
        });
      }

      await ref.update({
        stato: 'fatto',
        esito,
        finitoIl: admin.firestore.FieldValue.serverTimestamp(),
      });
    } catch (guaio) {
      logger.error('annuncio aggiornamento fallito', { guaio: String(guaio) });
      await ref.update({ stato: 'fallito', esito, guaio: String(guaio) });
    }
  }
);

/**
 * La notifica, a ogni telefono, con il testo del suo sistema.
 *
 * I telefoni del sito (`web`) si saltano: li' l'app si aggiorna da sola
 * ricaricando la pagina.
 */
async function pushAggiornamento(testi) {
  const telefoni = await db.collectionGroup('devices').get();
  const perIndirizzo = new Map();

  for (const doc of telefoni.docs) {
    if (!perIndirizzo.has(doc.id)) {
      perIndirizzo.set(doc.id, doc);
    }
  }

  const gruppi = { ios: [], android: [] };

  for (const doc of perIndirizzo.values()) {
    const sistema = String(doc.get('platform') || '').toLowerCase();

    if (sistema in gruppi) {
      gruppi[sistema].push(doc);
    }
  }

  const conto = { ios: 0, android: 0, fallite: 0 };

  for (const sistema of Object.keys(gruppi)) {
    const docs = gruppi[sistema];
    const messaggio = {
      notification: { title: 'CRASY', body: testi[sistema] },
      apns: { payload: { aps: { sound: SUONO_APPLE, badge: 1 } } },
      android: {
        priority: 'high',
        notification: { sound: SUONO_ANDROID, color: ROSSO, channelId: CANALE_ANDROID },
      },
    };

    for (let inizio = 0; inizio < docs.length; inizio += 500) {
      const pezzo = docs.slice(inizio, inizio + 500);
      const risposta = await admin.messaging().sendEachForMulticast({
        ...messaggio,
        tokens: pezzo.map((doc) => doc.id),
      });

      conto[sistema] += risposta.successCount;
      conto.fallite += risposta.failureCount;

      // Gli indirizzi morti si tolgono, come in `annuncia`.
      await Promise.all(
        risposta.responses.map((r, i) => {
          const codice = r.error?.code || '';

          return codice === 'messaging/registration-token-not-registered' ||
            codice === 'messaging/invalid-registration-token'
            ? pezzo[i].ref.delete()
            : null;
        })
      );
    }
  }

  logger.info('push aggiornamento', conto);

  return conto;
}

/**
 * L'email, a ogni iscritto che ne ha una.
 *
 * Una alla volta e con una piccola pausa: la casella e' una casella normale,
 * e cento email nello stesso secondo dallo stesso mittente sono il modo piu'
 * rapido per finire nello spam di tutti.
 */
async function emailAggiornamento({ linkIos, linkAndroid }) {
  const link = linkIos || linkAndroid;

  if (!link) {
    throw new Error('Manca il link: scrivi almeno linkIos o linkAndroid.');
  }

  const androidRiga = linkAndroid
    ? '<b>Android:</b> <a href="' +
      linkAndroid +
      '" style="color:#FA0000;">scarica la nuova versione da qui</a>, ' +
      'poi aprila e tocca Installa.'
    : '';
  const iosRiga = linkIos
    ? '<b>iPhone:</b> apri TestFlight e tocca AGGIORNA accanto a CRASY. ' +
      'Oppure usa il tasto qui sopra.'
    : '';

  const html = posta.vestito({
    titolo: "C'è una versione nuova",
    testo:
      'Abbiamo sistemato il caricamento dei video e altre cose. ' +
      'La versione che hai non funziona più bene: aggiornala per ' +
      'continuare a partecipare alle sfide.',
    tasto: linkIos ? 'AGGIORNA SU IPHONE' : 'SCARICA PER ANDROID',
    link,
    nota: [iosRiga, androidRiga].filter(Boolean).join('<br><br>'),
  });

  const conto = { inviate: 0, fallite: 0 };
  let pagina;

  do {
    const elenco = await admin.auth().listUsers(1000, pagina);

    for (const utente of elenco.users) {
      if (!utente.email || utente.disabled) {
        continue;
      }

      try {
        await posta.spedisci({
          from: '"CRASY" <' + posta.CASELLA + '>',
          to: utente.email,
          subject: "C'è una nuova versione di CRASY",
          html,
        });
        conto.inviate += 1;
      } catch (guaio) {
        conto.fallite += 1;
      }

      await new Promise((fatto) => setTimeout(fatto, 400));
    }

    pagina = elenco.pageToken;
  } while (pagina);

  logger.info('email aggiornamento', conto);

  return conto;
}

/**
 * **Una missione aspetta qualcuno: lo si avvisa.**
 *
 * Chi l'ha scritta sta aspettando, e una coda che nessuno guarda e' un no detto
 * male. Una riga sul telefono di chi modera, e una email a info@ con il testo
 * intero: non tutti hanno l'app in mano quando arriva, e dalla email si capisce
 * se e' urgente senza aprire niente.
 *
 * Le fermate dalle parole restano solo nel pannello: non c'e' niente da decidere,
 * e chi prova venti volte non deve poter far squillare venti volte un telefono.
 */
exports.avvisaDellaProposta = onDocumentCreated(
  {
    document: 'missioniProposte/{propostaId}',
    secrets: [posta.SMTP_PASSWORD, posta.RESEND_API_KEY],
  },
  async (event) => {
    await avvisaChiModera(event.data?.data());
  }
);

/**
 * **Una missione pagata entra in coda solo adesso.** Prima del pagamento non c'e' niente da
 * guardare: chi chiude il foglio di Stripe non deve far squillare il telefono di nessuno.
 */
exports.avvisaDellaPropostaPagata = onDocumentUpdated(
  {
    document: 'missioniProposte/{propostaId}',
    secrets: [posta.SMTP_PASSWORD, posta.RESEND_API_KEY],
  },
  async (event) => {
    if (event.data?.before.get('stato') === 'daPagare') {
      await avvisaChiModera(event.data.after.data());
    }
  }
);

async function avvisaChiModera(dati) {
  if (!dati || !['daControllare', 'daConfermare'].includes(dati.stato)) {
    return;
  }

  const voto = Number.isInteger(dati.voto) ? `${dati.voto}/100` : 'senza voto';
  const conferma = dati.stato === 'daConfermare';
  const pagata = dati.pagataIl
    ? `Ha già pagato: se non decidi entro ${payments.ORE_DI_REVISIONE} ore gli tornano i soldi in automatico.`
    : '';
  const frase = `${conferma ? 'Da confermare' : 'Da controllare'} (${voto}): ${dati.title}`;

  const chi = await db.collection('impostazioni').doc('amministratori').get();
  const amministratori = (chi.exists && chi.get('uids')) || [];

  await Promise.all(
    amministratori.map((uid) =>
      mandaAUnaPersona(uid, frase, {
        kind: 'moderazione',
        challengeId: '',
      }).catch((errore) => {
        logger.warn('avviso a chi modera non partito', { uid, errore });
      })
    )
  );

  const motivo = dati.giudizio?.motivo
    ? dati.giudizio.motivo
    : dati.giudizio?.perche ? `L'AI non ha risposto: ${dati.giudizio.perche}` : '';
  const parole = (dati.filtro?.gialle || []).map((g) => g.termine).join(', ');

  try {
    await posta.spedisci({
      from: '"CRASY" <' + posta.CASELLA + '>',
      to: 'info@crasyapp.com',
      subject: `Missione ${conferma ? 'da confermare' : 'da controllare'}: ${dati.title}`,
      text: [
        `${dati.title}`,
        `${dati.brief}`,
        dati.duelMessage ? `Messaggio: ${dati.duelMessage}` : '',
        `Voto: ${voto}`,
        motivo ? `Perché: ${motivo}` : '',
        parole ? `Parole: ${parole}` : '',
        pagata,
        `Di: @${dati.username}`,
        'https://crasyapp.com/admin/#/missioni',
      ]
        .filter(Boolean)
        .join('\n\n'),
    });
  } catch (errore) {
    logger.error('email a chi modera non partita', errore);
  }
}
