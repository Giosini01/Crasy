'use strict';

/**
 * **Una CRASY finta, sugli emulatori, per guardarla da localhost.**
 *
 * Scrive un account di prova con amici, gare aperte e chiuse, vittorie, inviti a
 * meta' strada e la promozione accesa; poi calcola trend e classifiche come fa
 * il server ogni dieci minuti. Serve a vedere le schermate nuove senza toccare
 * la produzione.
 *
 * **Si rifiuta di girare fuori dagli emulatori**: senza `FIRESTORE_EMULATOR_HOST`
 * e `FIREBASE_AUTH_EMULATOR_HOST`, o con un progetto che non comincia per
 * `demo-`, si ferma prima di scrivere una riga.
 *
 *     firebase emulators:start --only auth,firestore,functions,storage --project demo-crasy
 *     # in un altro terminale, dalla cartella functions:
 *     FIRESTORE_EMULATOR_HOST=localhost:8080 FIREBASE_AUTH_EMULATOR_HOST=localhost:9099 \
 *       GCLOUD_PROJECT=demo-crasy node tool/semina_demo.js
 *
 * Accesso: `demo@crasy.test`, password `crasydemo`.
 */

const PROGETTO = process.env.GCLOUD_PROJECT || 'demo-crasy';

if (!process.env.FIRESTORE_EMULATOR_HOST || !process.env.FIREBASE_AUTH_EMULATOR_HOST || !PROGETTO.startsWith('demo-')) {
  console.error('Solo sugli emulatori: servono FIRESTORE_EMULATOR_HOST, FIREBASE_AUTH_EMULATOR_HOST e un progetto demo-.');
  process.exit(1);
}

const admin = require('firebase-admin');

admin.initializeApp({ projectId: PROGETTO });

const db = admin.firestore();
const { Timestamp } = admin.firestore;
const ORA = 60 * 60 * 1000;
const ADESSO = Date.now();
const quando = (msFa) => Timestamp.fromMillis(ADESSO - msFa);
const HUB = process.env.FIREBASE_EMULATOR_HUB || 'localhost:4400';

const foto = (seme, w = 800, h = 1000) => `https://picsum.photos/seed/crasy-${seme}/${w}/${h}`;
const faccia = (n) => `https://i.pravatar.cc/300?img=${n}`;

const IO = { uid: 'demo', username: 'tu.demo', email: 'demo@crasy.test', faccia: 12 };
const AMICI = [
  { uid: 'martina', username: 'martina', faccia: 5 },
  { uid: 'marco', username: 'marco.b', faccia: 13 },
  { uid: 'giulia', username: 'giulia_v', faccia: 9 },
  { uid: 'luca', username: 'luca', faccia: 15 },
  { uid: 'sara', username: 'sara.crazy', faccia: 16 },
  { uid: 'davide', username: 'davide', faccia: 33 },
  { uid: 'chiara', username: 'chiaretta', faccia: 20 },
  { uid: 'ale', username: 'ale.x', faccia: 51 },
];
const ALTRI = [
  { uid: 'nina', username: 'nina.napoli', faccia: 44 },
  { uid: 'teo', username: 'teo', faccia: 59 },
];
const TUTTI = [IO, ...AMICI, ...ALTRI];
const nomeDi = (uid) => TUTTI.find((p) => p.uid === uid).username;

async function triggers(accesi) {
  try {
    await fetch(`http://${HUB}/functions/${accesi ? 'enable' : 'disable'}BackgroundTriggers`, { method: 'PUT' });
  } catch (errore) {
    console.warn('Hub degli emulatori non raggiunto: i trigger restano come sono.', errore.message);
  }
}

async function persone() {
  for (const [i, p] of TUTTI.entries()) {
    try {
      await admin.auth().deleteUser(p.uid);
    } catch {
      // Non c'era.
    }

    await admin.auth().createUser({
      uid: p.uid,
      email: p.email || `${p.uid}@crasy.test`,
      password: 'crasydemo',
      emailVerified: true,
      phoneNumber: `+3933300000${String(i).padStart(2, '0')}`,
      displayName: p.username,
    });

    await db.collection('users').doc(p.uid).set({
      username: p.username,
      bio: p.uid === IO.uid ? 'Faccio cose assurde, con prove.' : '',
      city: '',
      photoUrl: faccia(p.faccia),
      birthDate: Timestamp.fromDate(new Date(1996, 4, 12)),
      createdAt: quando(40 * 24 * ORA),
      updatedAt: quando(ORA),
      onboardingCompleted: true,
      phoneVerified: true,
      legalVersion: '1.6',
      legalAcceptedAt: quando(39 * 24 * ORA),
      tutorialSeen: true,
      contactsPromptSeen: true,
      permissionsSeen: true,
      streak: p.uid === IO.uid ? 6 : 0,
      bestStreak: p.uid === IO.uid ? 9 : 0,
      livello: p.uid === IO.uid ? 4 : 2,
      verificato: p.uid === 'sara',
      totalWonCents: 0,
      totalWonCount: 0,
      totalStakedCents: 0,
      totalStakedCount: 0,
    });
  }

  // Amici in due sensi, e chi seguo.
  const lotto = db.batch();

  for (const a of AMICI) {
    lotto.set(db.doc(`users/${IO.uid}/friends/${a.uid}`), { username: a.username, since: quando(20 * 24 * ORA) });
    lotto.set(db.doc(`users/${a.uid}/friends/${IO.uid}`), { username: IO.username, since: quando(20 * 24 * ORA) });
  }

  for (const s of ALTRI) {
    lotto.set(db.doc(`users/${IO.uid}/following/${s.uid}`), { username: s.username, since: quando(5 * 24 * ORA) });
  }

  await lotto.commit();
}

let numeroGara = 0;

/** Una gara con le sue foto e le sue fiamme. */
async function gara({ titolo, consegna, premio, autore, apertaDaOre, chiudeFraOre, foto: chi = [], fiamme = [], vincitore = null, posti = 15, anonimo = false }) {
  numeroGara += 1;
  const id = `demo-${String(numeroGara).padStart(2, '0')}`;
  const ref = db.collection('challenges').doc(id);
  const finita = chiudeFraOre < 0;
  const datiVincitore = vincitore
    ? {
        winnerEntryId: vincitore,
        winnerUserId: vincitore,
        winnerUsername: nomeDi(vincitore),
        winnerMediaUrl: foto(`${id}-${vincitore}`),
        winnerMediaKind: 'photo',
        winnerVotes: fiamme.filter((f) => f.a === vincitore).length,
      }
    : { winnerEntryId: null };

  await ref.set({
    title: titolo,
    brief: consegna,
    rules: ['Una sola foto a testa.', 'Si scatta sul momento.'],
    criteri: 'Vince chi lo fa meglio, con la faccia più seria.',
    prizeCents: premio,
    scope: 'global',
    place: '',
    audience: ['*'],
    mediaKind: 'photo',
    source: 'instant',
    maxParticipants: posti,
    createdByUserId: anonimo ? '' : autore,
    createdByUsername: anonimo ? '' : nomeDi(autore),
    anonimo,
    startsAt: quando(apertaDaOre * ORA),
    createdAt: quando(apertaDaOre * ORA),
    endsAt: Timestamp.fromMillis(ADESSO + chiudeFraOre * ORA),
    participantsCount: chi.length,
    prizeStatus: premio === 0 ? 'held' : finita && vincitore ? 'paidOut' : 'held',
    ...datiVincitore,
  });

  if (anonimo) {
    await db.collection('autoriAnonimi').doc(id).set({ uid: autore });
  }

  for (const [i, uid] of chi.entries()) {
    await ref.collection('entries').doc(uid).set({
      userId: uid,
      authorName: nomeDi(uid),
      challengeTitle: titolo,
      mediaUrl: foto(`${id}-${uid}`),
      thumbUrl: foto(`${id}-${uid}`, 320, 400),
      mediaKind: 'photo',
      caption: '',
      votes: fiamme.filter((f) => f.a === uid).length,
      isWinner: vincitore === uid,
      moderation: 'approved',
      createdAt: quando(Math.max(0.1, apertaDaOre - 0.5 - i * 0.4) * ORA),
    });
  }

  for (const f of fiamme) {
    await db.doc(`users/${f.da}/votes/${id}__${f.a}`).set({
      challengeId: id,
      entryId: f.a,
      createdAt: quando(f.oreFa * ORA),
    });
  }

  return id;
}

const fiammeDa = (chi, a, oreFa) => chi.map((da, i) => ({ da, a, oreFa: oreFa + i * 0.15 }));

async function gare() {
  // --- Aperte ---------------------------------------------------------------
  const calda = await gara({
    titolo: 'Il cartello più assurdo della tua città',
    consegna: 'Fotografa un cartello vero, che esiste, e che non ha senso.',
    premio: 2000,
    autore: 'martina',
    apertaDaOre: 2,
    chiudeFraOre: 6,
    foto: ['marco', 'giulia', 'luca', 'sara', IO.uid],
    fiamme: [
      ...fiammeDa(['luca', 'sara', 'davide', 'chiara', 'ale'], 'marco', 0.3),
      ...fiammeDa(['martina', 'nina'], IO.uid, 0.2),
      ...fiammeDa(['teo'], 'giulia', 0.1),
    ],
  });

  await gara({
    titolo: 'Colazione nel posto sbagliato',
    consegna: 'Fai colazione dove nessuno la farebbe. Con il cornetto.',
    premio: 500,
    autore: 'luca',
    apertaDaOre: 20,
    chiudeFraOre: 4,
    foto: ['martina', 'chiara', 'ale', 'davide', 'nina', 'teo', 'sara', 'giulia'],
    fiamme: [...fiammeDa(['marco', 'luca'], 'chiara', 10), ...fiammeDa(['sara'], 'ale', 9)],
  });

  await gara({
    titolo: 'Il tuo animale fa il serio',
    consegna: 'Il tuo animale, in posa da ritratto ufficiale.',
    premio: 0,
    autore: 'sara',
    apertaDaOre: 1,
    chiudeFraOre: 23,
    foto: ['davide'],
    fiamme: fiammeDa(['marco', 'giulia', 'luca'], 'davide', 0.2),
  });

  const mia = await gara({
    titolo: 'Balla in mezzo alla piazza',
    consegna: 'Dieci secondi di ballo nella piazza più affollata che trovi.',
    premio: 1000,
    autore: IO.uid,
    apertaDaOre: 5,
    chiudeFraOre: 19,
    foto: ['chiara', 'ale', 'martina'],
    fiamme: fiammeDa(['marco', 'luca', 'sara', 'giulia'], 'chiara', 1.5),
    posti: 10,
  });

  await gara({
    titolo: 'Il selfie con uno sconosciuto',
    consegna: 'Chiedi un selfie a uno sconosciuto. Deve sorridere.',
    premio: 300,
    autore: 'nina',
    apertaDaOre: 30,
    chiudeFraOre: 0.4,
    foto: ['teo', 'marco'],
    fiamme: fiammeDa(['nina'], 'teo', 20),
  });

  // --- Chiuse questa settimana, con un vincitore ----------------------------
  await gara({
    titolo: 'La faccia più seria al supermercato',
    consegna: 'Una foto seria, serissima, davanti al banco dei formaggi.',
    premio: 1500,
    autore: 'marco',
    apertaDaOre: 40,
    chiudeFraOre: -16,
    foto: [IO.uid, 'giulia', 'luca'],
    fiamme: fiammeDa(['marco', 'sara', 'ale', 'chiara'], IO.uid, 20),
    vincitore: IO.uid,
  });

  await gara({
    titolo: 'Un tramonto senza filtri',
    consegna: 'Un tramonto, adesso, senza ritocchi.',
    premio: 800,
    autore: 'giulia',
    apertaDaOre: 30,
    chiudeFraOre: -6,
    foto: [IO.uid, 'martina', 'davide', 'ale'],
    fiamme: fiammeDa(['luca', 'sara', 'chiara'], IO.uid, 8),
    vincitore: IO.uid,
  });

  await gara({
    titolo: 'Il piatto più strano del menù',
    consegna: 'Ordina il piatto più strano e fotografalo prima di assaggiarlo.',
    premio: 1200,
    autore: IO.uid,
    apertaDaOre: 36,
    chiudeFraOre: -10,
    foto: ['sara', 'luca', 'davide', 'chiara', 'nina'],
    fiamme: fiammeDa(['marco', 'giulia', 'ale', 'teo', IO.uid], 'sara', 12),
    vincitore: 'sara',
  });

  await gara({
    titolo: 'Salta in una pozzanghera',
    consegna: 'Il salto, il tonfo, gli schizzi.',
    premio: 2500,
    autore: 'davide',
    apertaDaOre: 50,
    chiudeFraOre: -26,
    foto: ['marco', 'chiara', 'teo'],
    fiamme: fiammeDa(['luca', 'sara', 'ale', 'giulia', 'nina'], 'marco', 30),
    vincitore: 'marco',
  });

  // I totali di sempre sui profili, come li scrive il server al pagamento.
  const totali = {
    [IO.uid]: { totalWonCents: 1350 + 720 + 900, totalWonCount: 3, totalStakedCents: 2200, totalStakedCount: 2 },
    sara: { totalWonCents: 1080, totalWonCount: 1 },
    marco: { totalWonCents: 2250 + 4500, totalWonCount: 2, totalStakedCents: 1500, totalStakedCount: 1 },
    martina: { totalStakedCents: 2000, totalStakedCount: 1 },
    davide: { totalStakedCents: 2500, totalStakedCount: 1 },
    giulia: { totalStakedCents: 800, totalStakedCount: 1 },
  };

  for (const [uid, campi] of Object.entries(totali)) {
    await db.collection('users').doc(uid).set(campi, { merge: true });
  }

  // Un'altra vittoria vecchia per il profilo: le gare si cancellano dopo due giorni,
  // ma il trofeo resta finche' la gara c'e'.
  await db.collection('users').doc(IO.uid).set({ walletCents: 2970 }, { merge: true });

  // Due commenti sotto la foto calda, per provare la chiocciola.
  const commenti = db.collection(`challenges/${calda}/entries/marco/comments`);

  await commenti.add({ userId: 'luca', authorName: 'luca', text: 'Questo cartello esiste davvero?', mentions: [], createdAt: quando(0.2 * ORA) });
  await commenti.add({
    userId: 'marco',
    authorName: 'marco.b',
    text: '@luca giuro, è sotto casa mia',
    mentions: [{ userId: 'luca', username: 'luca' }],
    createdAt: quando(0.1 * ORA),
  });

  return { calda, mia };
}

async function inviti() {
  // Il codice dell'account di prova: 4 iscritti, 3 validi, e la missione non ancora.
  await db.collection('codiciInvito').doc('CRZ7K2').set({ uid: IO.uid, creatoIl: quando(10 * 24 * ORA) });
  await db.collection('inviti').doc(IO.uid).set({
    codice: 'CRZ7K2',
    creatoIl: quando(10 * 24 * ORA),
    invitati: 4,
    validi: 3,
  });

  for (const [i, uid] of ['chiara', 'ale', 'davide', 'teo'].entries()) {
    await db.collection('inviti').doc(uid).set({
      invitatoDa: IO.uid,
      codiceUsato: 'CRZ7K2',
      attribuitoIl: quando((9 - i) * 24 * ORA),
      registratoIl: quando((9 - i) * 24 * ORA),
      valido: uid !== 'teo',
      ...(uid !== 'teo' ? { validatoIl: quando((8 - i) * 24 * ORA) } : {}),
    });
  }

  await db.collection('invitiRifiutati').add({ chi: 'nina', codice: 'CRZ7K2', motivo: 'troppo-tardi', il: quando(3 * ORA) });

  // La promozione accesa, solo qui: in produzione nasce spenta.
  await db.collection('config').doc('referral').set({
    attiva: true,
    bonusCents: 500,
    invitiRichiesti: 5,
    premioMinimoCents: 100,
    posti: 50,
  });
  await db.collection('config').doc('referralPosti').set({ assegnati: 13 });
}

async function gioco() {
  await db.collection('gioco').doc(IO.uid).set({
    xp: 820,
    livello: 4,
    sfideCompletate: 5,
    contatori: { foto: 14, fiammeDate: 38, fiammeRicevute: 52, amici: 8, commenti: 6, vittorie: 3, giorniGiocati: 12, serieRecord: 9 },
    completate: { primi_scatti: ADESSO - 9 * 24 * ORA, prima_vittoria: ADESSO - 2 * 24 * ORA, socializzatore: ADESSO - ORA },
    giorno: '',
    oggi: { scelte: [], contatori: {}, completate: {} },
  });
}

async function main() {
  await triggers(false);

  try {
    await persone();
    await gare();
    await inviti();
    await gioco();
  } finally {
    await triggers(true);
  }

  // Il trend e le classifiche, come li calcola il server a orario.
  const classifiche = require('../classifiche');

  await classifiche.calcolaLaTendenzaOra();
  await classifiche.calcolaLeClassificheOra();

  console.log('Fatto. Accesso: demo@crasy.test / crasydemo');
}

main().then(
  () => process.exit(0),
  (errore) => {
    console.error(errore);
    process.exit(1);
  }
);
