'use strict';

/**
 * **Il trend del momento e le classifiche del giorno e della settimana.**
 *
 * Le regole stanno in `classifiche_regole.js`; qui c'e' il collegamento con il
 * database. Due funzioni a orario, nessuna chiamabile da un telefono, e tutto
 * quello che scrivono sta in `classifiche/`, che nessun telefono puo' scrivere
 * (vedi `firestore.rules`). E' la ragione per cui non si possono gonfiare: il
 * telefono legge un numero, non lo manda.
 *
 * ## Perche' un documento solo e non un campo su ogni gara
 *
 * Il punteggio del trend cambia ogni dieci minuti per ogni gara aperta.
 * Scriverlo dentro `challenges/{id}` vorrebbe dire risvegliare, ogni dieci
 * minuti e per ogni gara, tutte le funzioni che ascoltano le gare (annunci,
 * party, vittorie): un costo per niente e un rischio vero. In un documento solo,
 * `classifiche/tendenza`, l'app lo legge con una lettura e lo applica alla lista
 * che ha gia'.
 *
 * ## Perche' una raccolta per la settimana
 *
 * Le gare finite si cancellano dopo quarantotto ore (`purgeOldChallenges`), e
 * una classifica della settimana costruita su di esse il giovedi' avrebbe
 * dimenticato il lunedi'. Ogni quarto d'ora il server fotografa le gare della
 * settimana in `classifiche/raccolta_{settimana}` — titolo, premio, chi l'ha
 * lanciata, chi ha vinto, quanti erano, quante fiamme — e le classifiche si
 * calcolano da li'. Una gara vive almeno quarantotto ore dopo la fine, quindi
 * nessuna sfugge alla fotografia.
 */

const { onSchedule } = require('firebase-functions/v2/scheduler');
const logger = require('firebase-functions/logger');
const admin = require('firebase-admin');

const regole = require('./classifiche_regole');
const { autoreDi } = require('./autori');

const db = admin.firestore();
const ORA = 60 * 60 * 1000;
const CLASSIFICHE = db.collection('classifiche');

/** Le gare aperte che si vedono in home: pubbliche, pagate o gratis, uscite. */
function apertaATutti(dati, adesso) {
  const fine = dati.endsAt && typeof dati.endsAt.toMillis === 'function' ? dati.endsAt.toMillis() : 0;
  const pubblica = Array.isArray(dati.audience) ? dati.audience.includes('*') : true;
  const pagata = (Number(dati.prizeCents) || 0) === 0 || dati.prizeStatus === 'held';

  return fine > adesso && pubblica && !dati.targetUserId && pagata && dati.inRevisione !== true;
}

function ms(valore) {
  return valore && typeof valore.toMillis === 'function' ? valore.toMillis() : 0;
}

/** Le fiamme di una gara: chi le ha date, a quale foto, quando. */
async function fiammeDi(challengeId) {
  const voti = await db.collectionGroup('votes').where('challengeId', '==', challengeId).get();

  return voti.docs.map((voto) => ({
    tipo: 'fiamma',
    chi: voto.ref.parent.parent ? voto.ref.parent.parent.id : '',
    foto: String(voto.get('entryId') || ''),
    quando: ms(voto.get('createdAt')),
  }));
}

/** Le foto approvate di una gara, come fatti. */
async function fotoDi(challengeId, da) {
  const foto = await db
    .collection('challenges')
    .doc(challengeId)
    .collection('entries')
    .where('createdAt', '>=', admin.firestore.Timestamp.fromMillis(da))
    .get();

  return foto.docs
    .filter((doc) => (doc.get('moderation') || 'approved') === 'approved')
    .map((doc) => ({ tipo: 'foto', chi: doc.id, quando: ms(doc.get('createdAt')) }));
}

/**
 * **Il trend del momento**, ogni dieci minuti: per ogni gara aperta a tutti,
 * quanto sta crescendo e quante fiamme ha in tutto.
 */
async function calcolaLaTendenzaOra(adesso = Date.now()) {
  const aperte = await db
    .collection('challenges')
    .where('endsAt', '>', admin.firestore.Timestamp.fromMillis(adesso))
    .limit(400)
    .get();

  const punteggi = {};
  const da = adesso - regole.FINESTRA_ORE * ORA;

  for (const gara of aperte.docs) {
    const dati = gara.data();

    if (!apertaATutti(dati, adesso)) {
      continue;
    }

    try {
      const [fiamme, foto, autore] = await Promise.all([fiammeDi(gara.id), fotoDi(gara.id, da), autoreDi(gara)]);
      const esito = regole.punteggioDiTendenza({
        fatti: [...foto, ...fiamme],
        adesso,
        nataIl: ms(dati.startsAt) || ms(dati.createdAt) || adesso,
        creatore: autore,
      });

      punteggi[gara.id] = {
        t: esito.punteggio,
        p: esito.persone,
        // Le fiamme di tutti, tolte quelle alla propria foto: e' "piu' popolari".
        f: fiamme.filter((f) => f.chi && f.chi !== f.foto).length,
      };
    } catch (errore) {
      logger.error(`Tendenza non calcolata per ${gara.id}.`, errore);
    }
  }

  await CLASSIFICHE.doc('tendenza').set({
    aggiornataAlle: admin.firestore.Timestamp.fromMillis(adesso),
    finestraOre: regole.FINESTRA_ORE,
    punteggi,
  });

  return punteggi;
}

/**
 * **Le classifiche di oggi e della settimana**, ogni quarto d'ora: prima la
 * fotografia delle gare della settimana, poi i conti.
 */
async function calcolaLeClassificheOra(adesso = Date.now()) {
  const periodi = regole.periodiDi(adesso);
  const raccoltaRef = CLASSIFICHE.doc(`raccolta_${periodi.settimana}`);
  const [raccolta, tendenza, gare] = await Promise.all([
    raccoltaRef.get(),
    CLASSIFICHE.doc('tendenza').get(),
    db
      .collection('challenges')
      .where('endsAt', '>=', admin.firestore.Timestamp.fromMillis(periodi.inizioSettimana))
      .limit(1000)
      .get(),
  ]);

  const fotografate = { ...((raccolta.exists && raccolta.get('gare')) || {}) };
  const fiammeDellaTendenza = (tendenza.exists && tendenza.get('punteggi')) || {};

  for (const gara of gare.docs) {
    const dati = gara.data();
    const gia = fotografate[gara.id];
    const finita = ms(dati.endsAt) <= adesso;

    // Una gara finita e gia' fotografata con il premio deciso non cambia piu':
    // non si rilegge, e non si ricontano le sue fiamme.
    if (gia && gia.chiusa && (gia.statoPremio === 'paidOut' || gia.statoPremio === 'refunded' || !gia.premio)) {
      continue;
    }

    try {
      let fiamme = fiammeDellaTendenza[gara.id] ? fiammeDellaTendenza[gara.id].f : null;

      if (fiamme === null || finita) {
        const conto = await db.collectionGroup('votes').where('challengeId', '==', gara.id).count().get();

        fiamme = conto.data().count;
      }

      fotografate[gara.id] = {
        ...regole.fotoDellaGara(gara.id, dati, { fiamme, autore: await autoreDi(gara) }),
        chiusa: finita && Boolean(dati.winnerEntryId || dati.prizeStatus === 'refunded'),
      };
    } catch (errore) {
      logger.error(`Gara ${gara.id} non fotografata.`, errore);
    }
  }

  const elenco = Object.values(fotografate);
  const giorno = regole.classificheDel({ gare: elenco, da: periodi.inizioGiorno, a: periodi.inizioGiorno + 25 * ORA, adesso });
  const settimana = regole.classificheDel({ gare: elenco, da: periodi.inizioSettimana, a: periodi.inizioSettimana + 8 * 24 * ORA, adesso });
  const quando = admin.firestore.Timestamp.fromMillis(adesso);
  const lotto = db.batch();

  lotto.set(raccoltaRef, { settimana: periodi.settimana, aggiornataAlle: quando, gare: fotografate });
  lotto.set(CLASSIFICHE.doc('oggi'), { periodo: periodi.giorno, aggiornataAlle: quando, ...giorno });
  lotto.set(CLASSIFICHE.doc('settimana'), { periodo: periodi.settimana, aggiornataAlle: quando, ...settimana });
  await lotto.commit();

  // La raccolta di due settimane fa non serve piu' a niente.
  const vecchia = regole.periodiDi(periodi.inizioSettimana - 8 * 24 * ORA).settimana;

  await CLASSIFICHE.doc(`raccolta_${vecchia}`).delete().catch(() => {});

  return { giorno, settimana };
}

const calcolaLaTendenza = onSchedule(
  { schedule: 'every 10 minutes', timeZone: 'Europe/Rome', timeoutSeconds: 300, memory: '512MiB' },
  async () => {
    await calcolaLaTendenzaOra();
  }
);

const calcolaLeClassifiche = onSchedule(
  { schedule: 'every 15 minutes', timeZone: 'Europe/Rome', timeoutSeconds: 300, memory: '512MiB' },
  async () => {
    await calcolaLeClassificheOra();
  }
);

module.exports = {
  calcolaLaTendenza,
  calcolaLeClassifiche,
  calcolaLaTendenzaOra,
  calcolaLeClassificheOra,
};
