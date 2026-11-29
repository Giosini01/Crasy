'use strict';

/**
 * **Le regole degli inviti e della promozione, senza Firebase.**
 *
 * Il server (`inviti.js`) legge e scrive il database e chiede qui ogni
 * decisione: se un codice e' scritto bene, se un invito si puo' attribuire, se
 * vale, se il bonus va dato. I test la provano senza un database.
 *
 * ## Le tre cose che deve impedire
 *
 * 1. **Invitarsi da soli.** Il codice non vale per chi lo possiede, e non vale
 *    nemmeno per un indirizzo email che e' lo stesso dell'invitante scritto in
 *    un altro modo (`mario.rossi@gmail.com` e `mariorossi+2@gmail.com` sono la
 *    stessa casella).
 * 2. **Fabbricare account.** Un invito conta solo quando l'account nuovo ha
 *    confermato l'email, verificato il telefono e finito l'iscrizione; e un
 *    numero di telefono fa valere **un invito solo, per sempre** — anche se
 *    l'account viene cancellato e rifatto.
 * 3. **Cambiare le carte dopo.** L'attribuzione si fa durante l'iscrizione e
 *    poi non si tocca piu'; il bonus si da' una volta per account, con un
 *    identificativo fisso che rende impossibile scriverlo due volte.
 *
 * Le regole del database fanno il resto: nessun telefono scrive niente di
 * tutto questo (vedi `firestore.rules`, `inviti` e `codiciInvito`).
 */

const crypto = require('crypto');

/** Le lettere di un codice: niente 0/O, 1/I/L, che si confondono a voce. */
const ALFABETO = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
const LUNGHEZZA = 6;

/** Fino a quando, dopo la nascita dell'account, si puo' dire chi ci ha invitato. */
const GIORNI_PER_ATTRIBUIRE = 7;

/** Quanti inviti al giorno puo' ricevere lo stesso codice, al massimo. */
const ATTRIBUZIONI_AL_GIORNO = 30;

const GIORNO = 24 * 60 * 60 * 1000;

/**
 * La promozione come parte: spenta. La si accende dal pannello.
 *
 * **I posti sono pochi, e si dice.** Il bonus va ai primi `posti` che completano
 * tutte e due le condizioni; finiti quelli, la promozione e' chiusa anche se e'
 * accesa. Il conto sta in `config/referralPosti`, e si muove nella stessa
 * transazione del bonus: due persone nello stesso istante non possono prendersi
 * l'ultimo posto in due.
 */
const PROMOZIONE_DI_PARTENZA = Object.freeze({
  attiva: false,
  bonusCents: 500,
  invitiRichiesti: 5,
  premioMinimoCents: 100,
  posti: 50,
});

function nuovoCodice(caso = crypto.randomInt) {
  let codice = '';

  for (let i = 0; i < LUNGHEZZA; i += 1) {
    codice += ALFABETO[caso(ALFABETO.length)];
  }

  return codice;
}

/**
 * Un codice scritto da una persona, riportato alla sua forma: maiuscole, senza
 * spazi ne' trattini. `null` se non puo' essere un codice di CRASY.
 */
function normalizzaCodice(testo) {
  const pulito = String(testo || '')
    .toUpperCase()
    .replace(/[\s-]/g, '');

  if (pulito.length !== LUNGHEZZA) {
    return null;
  }

  for (const lettera of pulito) {
    if (!ALFABETO.includes(lettera)) {
      return null;
    }
  }

  return pulito;
}

/**
 * **La casella vera dietro un indirizzo.** Il `+qualcosa` non cambia casella
 * con nessun fornitore serio; i punti non contano per Gmail.
 */
function emailCanonica(email) {
  const testo = String(email || '').trim().toLowerCase();
  const chiocciola = testo.lastIndexOf('@');

  if (chiocciola <= 0) {
    return testo;
  }

  let nome = testo.slice(0, chiocciola).split('+')[0];
  let dominio = testo.slice(chiocciola + 1);

  if (dominio === 'googlemail.com') {
    dominio = 'gmail.com';
  }

  if (dominio === 'gmail.com') {
    nome = nome.replace(/\./g, '');
  }

  return `${nome}@${dominio}`;
}

function intero(valore, minimo, massimo, ripiego) {
  const numero = Number(valore);

  return Number.isInteger(numero) && numero >= minimo && numero <= massimo ? numero : ripiego;
}

/** La promozione letta da `config/referral`, con i limiti messi. */
function promozioneDa(dati) {
  const d = dati || {};

  return {
    attiva: d.attiva === true,
    bonusCents: intero(d.bonusCents, 100, 5000, PROMOZIONE_DI_PARTENZA.bonusCents),
    invitiRichiesti: intero(d.invitiRichiesti, 1, 50, PROMOZIONE_DI_PARTENZA.invitiRichiesti),
    premioMinimoCents: intero(d.premioMinimoCents, 100, 10000, PROMOZIONE_DI_PARTENZA.premioMinimoCents),
    posti: intero(d.posti, 1, 100000, PROMOZIONE_DI_PARTENZA.posti),
  };
}

/**
 * **La promozione che arriva dal pannello**, o un errore che dice cosa non va.
 * Diversa da [promozioneDa]: li' un valore sbagliato diventa quello di
 * partenza, qui torna indietro, perche' chi lo scrive deve saperlo.
 */
function promozioneDalPannello(dati) {
  const d = dati || {};
  const controlla = (nome, valore, minimo, massimo) => {
    const numero = Number(valore);

    if (!Number.isInteger(numero) || numero < minimo || numero > massimo) {
      throw new Error(`${nome}: un numero intero da ${minimo} a ${massimo}.`);
    }

    return numero;
  };

  return {
    attiva: d.attiva === true,
    bonusCents: controlla('bonusCents', d.bonusCents, 100, 5000),
    invitiRichiesti: controlla('invitiRichiesti', d.invitiRichiesti, 1, 50),
    premioMinimoCents: controlla('premioMinimoCents', d.premioMinimoCents, 100, 10000),
    posti: controlla('posti', d.posti, 1, 100000),
  };
}

/** Quanti bonus restano da dare, mai sotto zero. */
function postiRimasti(promozione, assegnati) {
  return Math.max(0, promozione.posti - Math.max(0, Number(assegnati) || 0));
}

/**
 * **Se un codice si puo' attribuire a chi si sta iscrivendo.** Torna `null`
 * se si', altrimenti il motivo (una parola, che l'app traduce).
 *
 * - `invitante`: `{ uid, email }` del proprietario del codice;
 * - `invitato`: `{ uid, email, natoIl, iscrizioneFinita, giaInvitato }`;
 * - `attribuzioniDiOggi`: quante ne ha gia' ricevute oggi quel codice.
 */
function motivoPerNonAttribuire({ invitante, invitato, attribuzioniDiOggi = 0, adesso = Date.now() }) {
  if (!invitante || !invitante.uid) {
    return 'codice-inesistente';
  }

  if (invitante.uid === invitato.uid) {
    return 'auto-invito';
  }

  if (invitato.giaInvitato) {
    return 'gia-attribuito';
  }

  if (invitato.iscrizioneFinita) {
    return 'troppo-tardi';
  }

  if (invitato.natoIl && adesso - invitato.natoIl > GIORNI_PER_ATTRIBUIRE * GIORNO) {
    return 'troppo-tardi';
  }

  if (invitante.email && invitato.email && emailCanonica(invitante.email) === emailCanonica(invitato.email)) {
    return 'auto-invito';
  }

  if (attribuzioniDiOggi >= ATTRIBUZIONI_AL_GIORNO) {
    return 'troppi-oggi';
  }

  return null;
}

/**
 * **Se un invito attribuito adesso vale.** `null` se vale, altrimenti perche'
 * no. `pronto` dice se si puo' gia' decidere: finche' l'iscrizione non e'
 * finita non si decide niente, si aspetta.
 */
function esitoDellInvito({ emailConfermata, telefonoVerificato, iscrizioneFinita, telefonoGiaUsato }) {
  if (!emailConfermata || !telefonoVerificato || !iscrizioneFinita) {
    return { pronto: false, motivo: null };
  }

  if (telefonoGiaUsato) {
    return { pronto: true, motivo: 'telefono-gia-usato' };
  }

  return { pronto: true, motivo: null };
}

/**
 * **Se una gara vale come "la missione" della promozione**: pubblica, con un
 * premio pagato davvero da chi l'ha lanciata, e arrivata in fondo con il premio
 * consegnato (`paidOut`). Una gara annullata o rimborsata non ci arriva mai.
 */
function missioneValida(gara, autore, premioMinimoCents) {
  if (!gara || !autore) {
    return false;
  }

  const pubblica = Array.isArray(gara.audience) ? gara.audience.includes('*') : true;

  return (
    pubblica &&
    !gara.targetUserId &&
    gara.paidByCrasy !== true &&
    gara.prizeStatus === 'paidOut' &&
    (Number(gara.prizeCents) || 0) >= premioMinimoCents
  );
}

/**
 * **Se il bonus va dato adesso.** Una volta sola per account: se c'e' gia', no,
 * qualunque cosa dicano i numeri.
 */
function bonusDaDare(stato, promozione) {
  const s = stato || {};

  if (!promozione.attiva || s.bonus) {
    return false;
  }

  const missione = s.missione;

  return (
    (Number(s.validi) || 0) >= promozione.invitiRichiesti &&
    Boolean(missione && missione.challengeId) &&
    (Number(missione.premio) || 0) >= promozione.premioMinimoCents
  );
}

/** L'impronta di un numero di telefono, con la parola segreta davanti. */
function improntaDelTelefono(numero, pepe) {
  return crypto
    .createHmac('sha256', String(pepe || ''))
    .update(`invito|${String(numero || '').replace(/[^\d+]/g, '')}`)
    .digest('hex');
}

module.exports = {
  ALFABETO,
  LUNGHEZZA,
  GIORNI_PER_ATTRIBUIRE,
  ATTRIBUZIONI_AL_GIORNO,
  PROMOZIONE_DI_PARTENZA,
  nuovoCodice,
  normalizzaCodice,
  emailCanonica,
  promozioneDa,
  promozioneDalPannello,
  postiRimasti,
  motivoPerNonAttribuire,
  esitoDellInvito,
  missioneValida,
  bonusDaDare,
  improntaDelTelefono,
};
