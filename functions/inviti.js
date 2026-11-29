'use strict';

/**
 * **Il programma inviti di CRASY: codici, attribuzioni, inviti validi, bonus.**
 *
 * Le regole stanno in `inviti_regole.js`; qui c'e' il collegamento con il
 * database. Tutto quello che conta lo scrive il server:
 *
 * - `inviti/{uid}` — il codice di quella persona, quanti ha invitato, quanti
 *   valgono, chi ha invitato **lei**, la missione che vale per la promozione,
 *   il bonus. Lo legge solo il proprietario; non lo scrive nessun telefono.
 * - `codiciInvito/{codice}` — di chi e' un codice. Non lo legge nessun telefono:
 *   altrimenti si potrebbero provare i codici uno per uno per scoprire chi c'e'.
 * - `invitiTelefoni/{impronta}` — i numeri di telefono che hanno gia' fatto
 *   valere un invito. Un numero vale **una volta per sempre**, anche se
 *   l'account viene cancellato e rifatto.
 * - `invitiRifiutati/{auto}` — i tentativi respinti, con il motivo: li guarda
 *   il pannello, per riconoscere chi ci prova.
 * - `config/referral` — la promozione: accesa o spenta, quanto vale, quanti
 *   inviti servono. Si cambia dal pannello.
 *
 * ## Il bonus non e' denaro prelevabile, per ora
 *
 * Il bonus si scrive nel registro dei movimenti (`users/{uid}/ledger/bonus_invito`)
 * e in `inviti/{uid}.bonus`, ma **non entra nel saldo del portafoglio** e quindi
 * non si preleva. Prima di renderlo prelevabile vanno chiariti il trattamento
 * fiscale, la compatibilita' con Stripe Connect e la disciplina delle operazioni
 * a premio (DPR 430/2001): vedi `legale.md`. Per questo la promozione nasce
 * spenta.
 */

const { onCall, HttpsError } = require('firebase-functions/v2/https');
const { onDocumentWritten, onDocumentUpdated } = require('firebase-functions/v2/firestore');
const { onSchedule } = require('firebase-functions/v2/scheduler');
const { defineSecret } = require('firebase-functions/params');
const logger = require('firebase-functions/logger');
const admin = require('firebase-admin');

const regole = require('./inviti_regole');
const { autoreDi } = require('./autori');
const { oggiInItalia } = require('./calendario_del_fondo');

const db = admin.firestore();
const PEPE_RUBRICA = defineSecret('PEPE_RUBRICA');

const INVITI = db.collection('inviti');
const CODICI = db.collection('codiciInvito');
const TELEFONI = db.collection('invitiTelefoni');
const RIFIUTATI = db.collection('invitiRifiutati');
const PROMOZIONE = db.collection('config').doc('referral');

/** Quanti bonus sono stati dati: lo scrive solo il server, lo leggono tutti. */
const POSTI = db.collection('config').doc('referralPosti');

/** L'identificativo del movimento del bonus: uno per account, sempre lo stesso. */
const MOVIMENTO_DEL_BONUS = 'bonus_invito';

async function laPromozione() {
  const foglio = await PROMOZIONE.get();

  return regole.promozioneDa(foglio.exists ? foglio.data() : null);
}

function serveUnAccount(request) {
  const uid = request.auth && request.auth.uid;

  if (!uid) {
    throw new HttpsError('unauthenticated', 'Serve un account.');
  }

  return uid;
}

/**
 * **Il codice di una persona, creato la prima volta che serve.** Un codice
 * nuovo nasce con `create`, che fallisce se esiste gia': due persone non
 * possono ritrovarsi lo stesso codice nemmeno se lo pescano nello stesso
 * istante.
 */
async function codiceDi(uid) {
  const ref = INVITI.doc(uid);
  const gia = await ref.get();

  if (gia.exists && gia.get('codice')) {
    return gia.get('codice');
  }

  for (let tentativo = 0; tentativo < 8; tentativo += 1) {
    const codice = regole.nuovoCodice();

    try {
      return await db.runTransaction(async (tx) => {
        const io = await tx.get(ref);

        if (io.exists && io.get('codice')) {
          return io.get('codice');
        }

        tx.create(CODICI.doc(codice), { uid, creatoIl: admin.firestore.FieldValue.serverTimestamp() });
        tx.set(
          ref,
          {
            codice,
            creatoIl: admin.firestore.FieldValue.serverTimestamp(),
            invitati: (io.exists && io.get('invitati')) || 0,
            validi: (io.exists && io.get('validi')) || 0,
          },
          { merge: true }
        );

        return codice;
      });
    } catch (errore) {
      // Un codice gia' preso: se ne pesca un altro.
      if (errore && (errore.code === 6 || /ALREADY_EXISTS/.test(String(errore.message)))) {
        continue;
      }

      throw errore;
    }
  }

  throw new HttpsError('resource-exhausted', 'Non riusciamo a creare il codice. Riprova.');
}

/** `ilMioInvito`: il codice di chi chiama, creato se non c'e'. */
const ilMioInvito = onCall(async (request) => {
  const uid = serveUnAccount(request);

  return { codice: await codiceDi(uid) };
});

async function registraIlRifiuto(chi, codice, motivo) {
  try {
    await RIFIUTATI.add({ chi, codice: codice || '', motivo, il: admin.firestore.FieldValue.serverTimestamp() });
  } catch (errore) {
    logger.error('Rifiuto di un invito non registrato.', errore);
  }
}

/**
 * **`usaCodiceInvito`: chi si sta iscrivendo dice chi l'ha invitato.**
 *
 * Si puo' fare una volta sola e solo durante l'iscrizione: dopo, l'invito non
 * si attribuisce piu' e quello gia' attribuito non cambia. Torna il nome di chi
 * ha invitato, per dirlo a schermo, oppure il motivo per cui non vale.
 */
const usaCodiceInvito = onCall(async (request) => {
  const uid = serveUnAccount(request);
  const codice = regole.normalizzaCodice(request.data && request.data.codice);

  if (!codice) {
    return { ok: false, motivo: 'codice-scritto-male' };
  }

  const [foglioCodice, io, profilo, account] = await Promise.all([
    CODICI.doc(codice).get(),
    INVITI.doc(uid).get(),
    db.collection('users').doc(uid).get(),
    admin.auth().getUser(uid),
  ]);
  const invitanteUid = foglioCodice.exists ? String(foglioCodice.get('uid') || '') : '';
  let invitanteEmail = '';
  let invitanteNome = '';

  if (invitanteUid && invitanteUid !== uid) {
    const [lui, suoProfilo] = await Promise.all([
      admin.auth().getUser(invitanteUid).catch(() => null),
      db.collection('users').doc(invitanteUid).get(),
    ]);

    invitanteEmail = (lui && lui.email) || '';
    invitanteNome = String(suoProfilo.get('username') || '');
  }

  const oggi = oggiInItalia();
  const suoInvito = invitanteUid ? await INVITI.doc(invitanteUid).get() : null;
  const diOggi = suoInvito && suoInvito.exists ? suoInvito.get('oggi') || {} : {};
  const motivo = regole.motivoPerNonAttribuire({
    invitante: invitanteUid ? { uid: invitanteUid, email: invitanteEmail } : null,
    invitato: {
      uid,
      email: account.email || '',
      natoIl: account.metadata && account.metadata.creationTime ? Date.parse(account.metadata.creationTime) : 0,
      iscrizioneFinita: profilo.exists && profilo.get('onboardingCompleted') === true,
      giaInvitato: io.exists && Boolean(io.get('invitatoDa')),
    },
    attribuzioniDiOggi: diOggi.giorno === oggi ? Number(diOggi.quanti) || 0 : 0,
  });

  if (motivo) {
    if (motivo !== 'gia-attribuito') {
      await registraIlRifiuto(uid, codice, motivo);
    }

    return { ok: false, motivo };
  }

  try {
    await db.runTransaction(async (tx) => {
      const [mio, suo] = await Promise.all([tx.get(INVITI.doc(uid)), tx.get(INVITI.doc(invitanteUid))]);

      // **Immutabile**: se nel frattempo e' arrivato un altro codice, vince
      // quello arrivato prima e questo non cambia niente.
      if (mio.exists && mio.get('invitatoDa')) {
        throw new Error('gia-attribuito');
      }

      const suoOggi = (suo.exists && suo.get('oggi')) || {};

      tx.set(
        INVITI.doc(uid),
        {
          invitatoDa: invitanteUid,
          codiceUsato: codice,
          attribuitoIl: admin.firestore.FieldValue.serverTimestamp(),
          registratoIl: account.metadata && account.metadata.creationTime
            ? admin.firestore.Timestamp.fromMillis(Date.parse(account.metadata.creationTime))
            : admin.firestore.FieldValue.serverTimestamp(),
          valido: false,
        },
        { merge: true }
      );
      tx.set(
        INVITI.doc(invitanteUid),
        {
          invitati: admin.firestore.FieldValue.increment(1),
          oggi: { giorno: oggi, quanti: (suoOggi.giorno === oggi ? Number(suoOggi.quanti) || 0 : 0) + 1 },
        },
        { merge: true }
      );
    });
  } catch (errore) {
    if (errore && errore.message === 'gia-attribuito') {
      return { ok: false, motivo: 'gia-attribuito' };
    }

    throw errore;
  }

  logger.info('invito attribuito', { invitato: uid, invitante: invitanteUid });

  return { ok: true, invitante: invitanteNome };
});

/**
 * **Se l'invito di [uid] vale adesso, lo fa valere.** Si chiama quando
 * l'iscrizione si completa, e dal giro di controllo. Non fa niente se l'invito
 * non c'e', se e' gia' stato deciso, o se l'iscrizione non e' finita.
 */
async function decidiLInvito(uid) {
  const ref = INVITI.doc(uid);
  const invito = await ref.get();

  if (!invito.exists || !invito.get('invitatoDa') || invito.get('valido') === true || invito.get('motivoNonValido')) {
    return null;
  }

  const [account, profilo] = await Promise.all([
    admin.auth().getUser(uid).catch(() => null),
    db.collection('users').doc(uid).get(),
  ]);

  if (!account || !profilo.exists) {
    return null;
  }

  const numero = account.phoneNumber || '';
  const impronta = numero ? regole.improntaDelTelefono(numero, PEPE_RUBRICA.value()) : '';
  const invitante = String(invito.get('invitatoDa'));

  return db.runTransaction(async (tx) => {
    const [ora, telefono] = await Promise.all([tx.get(ref), impronta ? tx.get(TELEFONI.doc(impronta)) : null]);

    if (ora.get('valido') === true || ora.get('motivoNonValido')) {
      return null;
    }

    const esito = regole.esitoDellInvito({
      emailConfermata: account.emailVerified === true,
      // Il telefono si guarda sull'account, non sul profilo: il segno sul
      // profilo lo scrive l'app, il numero sull'account lo scrive Firebase.
      telefonoVerificato: Boolean(numero) && profilo.get('phoneVerified') === true,
      iscrizioneFinita: profilo.get('onboardingCompleted') === true,
      telefonoGiaUsato: Boolean(telefono && telefono.exists && telefono.get('invitato') !== uid),
    });

    if (!esito.pronto) {
      return null;
    }

    if (esito.motivo) {
      tx.update(ref, { motivoNonValido: esito.motivo, decisoIl: admin.firestore.FieldValue.serverTimestamp() });

      return esito.motivo;
    }

    tx.update(ref, { valido: true, validatoIl: admin.firestore.FieldValue.serverTimestamp() });
    tx.set(TELEFONI.doc(impronta), { invitato: uid, il: admin.firestore.FieldValue.serverTimestamp() });
    tx.set(INVITI.doc(invitante), { validi: admin.firestore.FieldValue.increment(1) }, { merge: true });

    return 'valido';
  }).then(async (esito) => {
    if (esito === 'valido') {
      logger.info('invito valido', { invitato: uid, invitante });
      await controllaIlBonus(invitante);
    } else if (esito) {
      await registraIlRifiuto(uid, String(invito.get('codiceUsato') || ''), esito);
    }

    return esito;
  });
}

/**
 * **Il bonus, se c'e' tutto.** In una transazione: si rilegge lo stato, si
 * controlla che il bonus non ci sia gia', e si scrivono insieme il bonus e la
 * riga del registro con l'identificativo fisso. Una seconda chiamata, anche
 * nello stesso istante, trova il bonus gia' scritto e non fa niente.
 */
async function controllaIlBonus(uid, promozione = null) {
  const promo = promozione || (await laPromozione());

  if (!promo.attiva) {
    return false;
  }

  const ref = INVITI.doc(uid);
  const movimento = db.collection('users').doc(uid).collection('ledger').doc(MOVIMENTO_DEL_BONUS);

  const dato = await db.runTransaction(async (tx) => {
    const [stato, riga, posti] = await Promise.all([tx.get(ref), tx.get(movimento), tx.get(POSTI)]);

    if (!stato.exists || riga.exists || !regole.bonusDaDare(stato.data(), promo)) {
      return false;
    }

    // **I posti finiti chiudono la promozione.** Chi completa le condizioni
    // dopo non riceve niente; se il pannello alza i posti, il giro di
    // controllo lo ritrova.
    const assegnati = (posti.exists && Number(posti.get('assegnati'))) || 0;

    if (regole.postiRimasti(promo, assegnati) <= 0) {
      return false;
    }

    tx.set(POSTI, { assegnati: assegnati + 1, aggiornatoIl: admin.firestore.FieldValue.serverTimestamp() }, { merge: true });

    const transazione = `${MOVIMENTO_DEL_BONUS}_${uid}`;

    tx.update(ref, {
      bonus: {
        stato: 'accreditato',
        cents: promo.bonusCents,
        il: admin.firestore.FieldValue.serverTimestamp(),
        transazione,
        prelevabile: false,
      },
    });
    tx.create(movimento, {
      kind: 'bonus',
      amountCents: promo.bonusCents,
      challengeId: '',
      challengeTitle: '',
      source: 'crasy',
      note: 'Bonus della promozione inviti: credito promozionale, non ancora prelevabile.',
      transazione,
      prelevabile: false,
      at: admin.firestore.FieldValue.serverTimestamp(),
    });

    return true;
  });

  if (dato) {
    logger.info('bonus inviti accreditato', { uid, cents: promo.bonusCents });
  }

  return dato;
}

/**
 * **L'iscrizione e' finita: l'invito si decide.** Si guarda il passaggio, non
 * ogni scrittura del profilo: il profilo cambia di continuo (foto, serie,
 * livello) e ogni volta non c'e' niente da decidere.
 */
const decidiGliInviti = onDocumentWritten(
  { document: 'users/{userId}', secrets: [PEPE_RUBRICA] },
  async (evento) => {
    const prima = (evento.data && evento.data.before && evento.data.before.data()) || {};
    const dopo = (evento.data && evento.data.after && evento.data.after.data()) || null;
    const completo = (p) => p && p.onboardingCompleted === true && p.phoneVerified === true;

    if (!dopo || !completo(dopo) || completo(prima)) {
      return;
    }

    await decidiLInvito(evento.params.userId);
  }
);

/**
 * **La missione della promozione: quando il premio e' consegnato.** E' il
 * momento in cui si sa che la gara era pubblica, pagata, uscita, e che non e'
 * stata ne' annullata ne' rimborsata.
 */
const contaLaMissione = onDocumentUpdated('challenges/{challengeId}', async (evento) => {
  const prima = evento.data.before.data() || {};
  const dopo = evento.data.after.data() || {};

  if (prima.prizeStatus === 'paidOut' || dopo.prizeStatus !== 'paidOut') {
    return;
  }

  const autore = await autoreDi(evento.data.after);
  const promo = await laPromozione();

  if (!autore || autore === 'crasy' || !regole.missioneValida(dopo, autore, regole.PROMOZIONE_DI_PARTENZA.premioMinimoCents)) {
    return;
  }

  const ref = INVITI.doc(autore);

  await db.runTransaction(async (tx) => {
    const stato = await tx.get(ref);

    if (stato.exists && stato.get('missione')) {
      return;
    }

    tx.set(
      ref,
      {
        missione: {
          challengeId: evento.params.challengeId,
          titolo: String(dopo.title || ''),
          premio: Number(dopo.prizeCents) || 0,
          il: admin.firestore.FieldValue.serverTimestamp(),
        },
      },
      { merge: true }
    );
  });

  await controllaIlBonus(autore, promo);
});

/**
 * **Il giro di controllo, ogni ora.** Rifa' quello che un trigger saltato
 * avrebbe lasciato indietro: gli inviti attribuiti e non ancora decisi, e i
 * bonus maturati mentre la promozione era spenta e adesso e' accesa.
 */
async function ricontrollaTutto() {
  const promo = await laPromozione();
  const sospesi = await INVITI.where('valido', '==', false).limit(300).get();
  let decisi = 0;
  let bonus = 0;

  for (const invito of sospesi.docs) {
    if (invito.get('motivoNonValido')) {
      continue;
    }

    try {
      if (await decidiLInvito(invito.id)) {
        decisi += 1;
      }
    } catch (errore) {
      logger.error(`Invito ${invito.id} non deciso.`, errore);
    }
  }

  if (promo.attiva) {
    const pronti = await INVITI.where('validi', '>=', promo.invitiRichiesti).limit(500).get();

    for (const stato of pronti.docs) {
      if (!stato.get('bonus') && stato.get('missione')) {
        try {
          if (await controllaIlBonus(stato.id, promo)) {
            bonus += 1;
          }
        } catch (errore) {
          logger.error(`Bonus di ${stato.id} non controllato.`, errore);
        }
      }
    }
  }

  return { decisi, bonus };
}

const ricontrollaGliInviti = onSchedule(
  { schedule: 'every 60 minutes', timeZone: 'Europe/Rome', secrets: [PEPE_RUBRICA], timeoutSeconds: 300 },
  async () => {
    const esito = await ricontrollaTutto();

    logger.info('giro degli inviti', esito);
  }
);

// ---------------------------------------------------------------------------
// Il pannello
// ---------------------------------------------------------------------------

/** Cosa vede il pannello: la promozione, i numeri, chi invita, i bonus, i rifiuti. */
async function perIlPannello() {
  const [promo, posti, codici, attribuiti, validi, bonus, classifica, accreditati, rifiutati] = await Promise.all([
    laPromozione(),
    POSTI.get(),
    CODICI.count().get(),
    INVITI.where('invitatoDa', '!=', '').count().get(),
    INVITI.where('valido', '==', true).count().get(),
    INVITI.where('bonus.stato', '==', 'accreditato').count().get(),
    INVITI.orderBy('validi', 'desc').limit(20).get(),
    INVITI.where('bonus.stato', '==', 'accreditato').limit(100).get(),
    RIFIUTATI.orderBy('il', 'desc').limit(50).get(),
  ]);

  const nomi = new Map();
  const daLeggere = new Set([
    ...classifica.docs.map((d) => d.id),
    ...accreditati.docs.map((d) => d.id),
    ...rifiutati.docs.map((d) => String(d.get('chi') || '')),
  ]);

  await Promise.all(
    [...daLeggere].filter(Boolean).map(async (uid) => {
      const profilo = await db.collection('users').doc(uid).get();

      nomi.set(uid, String(profilo.get('username') || ''));
    })
  );

  const ms = (v) => (v && typeof v.toMillis === 'function' ? v.toMillis() : null);

  return {
    promozione: promo,
    assegnati: (posti.exists && Number(posti.get('assegnati'))) || 0,
    numeri: {
      codici: codici.data().count,
      attribuiti: attribuiti.data().count,
      validi: validi.data().count,
      bonus: bonus.data().count,
      bonusCents: accreditati.docs.reduce((t, d) => t + (Number(d.get('bonus.cents')) || 0), 0),
    },
    classifica: classifica.docs
      .filter((d) => (Number(d.get('validi')) || 0) > 0 || (Number(d.get('invitati')) || 0) > 0)
      .map((d) => ({
        uid: d.id,
        username: nomi.get(d.id) || '',
        codice: d.get('codice') || '',
        invitati: Number(d.get('invitati')) || 0,
        validi: Number(d.get('validi')) || 0,
        missione: Boolean(d.get('missione')),
        bonus: Boolean(d.get('bonus')),
      })),
    bonus: accreditati.docs.map((d) => ({
      uid: d.id,
      username: nomi.get(d.id) || '',
      cents: Number(d.get('bonus.cents')) || 0,
      il: ms(d.get('bonus.il')),
      transazione: d.get('bonus.transazione') || '',
      missione: d.get('missione.titolo') || '',
    })),
    rifiutati: rifiutati.docs.map((d) => ({
      chi: d.get('chi') || '',
      username: nomi.get(String(d.get('chi') || '')) || '',
      codice: d.get('codice') || '',
      motivo: d.get('motivo') || '',
      il: ms(d.get('il')),
    })),
  };
}

/** La promozione scritta dal pannello, controllata prima di salvarla. */
async function scriviLaPromozione(dati, chi) {
  let promo;

  try {
    promo = regole.promozioneDalPannello(dati);
  } catch (errore) {
    throw new HttpsError('invalid-argument', errore.message);
  }

  await PROMOZIONE.set({
    ...promo,
    aggiornataIl: admin.firestore.FieldValue.serverTimestamp(),
    aggiornataDa: chi,
  });

  return { promozione: promo };
}

module.exports = {
  ilMioInvito,
  usaCodiceInvito,
  decidiGliInviti,
  contaLaMissione,
  ricontrollaGliInviti,
  perIlPannello,
  scriviLaPromozione,
  ricontrollaTutto,
  decidiLInvito,
  controllaIlBonus,
  codiceDi,
  PEPE_RUBRICA,
};
