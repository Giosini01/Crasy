'use strict';

/**
 * **Le regole del trend e delle classifiche, senza Firebase.**
 *
 * Qui c'e' solo la logica: quanto "sta crescendo" una gara, e chi va in cima a
 * ogni classifica di un periodo. Il server (`classifiche.js`) legge il database
 * e chiede qui ogni decisione; i test la provano senza un database. Come per il
 * gioco (`gioco_regole.js`), una regola che mette qualcuno in cima esiste in un
 * posto solo.
 *
 * ## Il trend del momento
 *
 * La domanda e' **cosa sta crescendo adesso**, non cosa e' grande. Una gara di
 * tre giorni con trenta foto e' grande; una di due ore con otto foto arrivate
 * nell'ultima ora sta crescendo, ed e' quella da mostrare in cima.
 *
 * - **Si contano solo i fatti delle ultime sei ore**, ognuno pesato per quanto
 *   e' recente: un fatto di adesso vale uno, uno di due ore fa la meta', uno di
 *   quattro ore fa un quarto (`MEZZA_VITA_ORE`). E' la velocita', non il
 *   totale: una gara che si e' fermata scende da sola anche se e' piena.
 * - **Una foto vale tre fiamme.** Mandare una foto costa uscire di casa e una
 *   delle cinque partecipazioni del giorno; una fiamma costa un tocco.
 * - **Conta quante persone, non quanti tocchi.** Il punteggio si moltiplica per
 *   una parte fissa piu' una parte che cresce con la varieta' delle persone
 *   (`persone / fatti`): dieci fatti da dieci persone valgono di piu' di dieci
 *   fatti da tre persone. E' la difesa contro chi prova a spingere una gara con
 *   pochi account.
 * - **Le gare vecchie scendono.** Il punteggio si divide per l'eta' della gara
 *   (`1 + ore / 24` alla 0,8): a parita' di velocita', quella nata stamattina
 *   sta sopra quella nata tre giorni fa. Senza questo, una gara lunga con tanto
 *   pubblico resterebbe in cima per sempre.
 *
 * ## Cosa non si conta, per costruzione
 *
 * - **Le fiamme alla propria foto.** Sono permesse (vedi il README), ma qui non
 *   dicono niente: le puo' dare chiunque, a se stesso.
 * - **Le fiamme di chi ha lanciato la gara.** Spingere la propria gara non e'
 *   un segnale di interesse del pubblico.
 * - **Le foto non ancora approvate, o tolte.** Non le vede nessuno.
 * - **Piu' di tre fiamme a persona per gara.** Il tetto esiste gia' nell'app;
 *   qui si rifa', perche' chi scrive sul database direttamente lo scavalca.
 *
 * ## Le classifiche di un periodo
 *
 * Si calcolano da un elenco di gare "fotografate" dal server (vedi
 * `classifiche.js`): cosa c'era in palio, chi l'ha lanciata, chi ha vinto,
 * quanti erano, quante fiamme. Mai da qualcosa che scrive un telefono.
 */

const MEZZA_VITA_ORE = 2;
const FINESTRA_ORE = 6;
const PESO_FOTO = 3;
const PESO_FIAMMA = 1;
const FIAMME_PER_GARA = 3;
const ORA = 60 * 60 * 1000;
const GIORNO = 24 * ORA;
const QUANTI_IN_CLASSIFICA = 10;

/** La commissione di CRASY, come in `payments.js`: il vincitore incassa il resto. */
const COMMISSIONE_PUNTI_BASE = 1000;

function nettoDelPremio(prizeCents) {
  const premio = Math.max(0, Math.trunc(Number(prizeCents) || 0));

  return premio - Math.floor((premio * COMMISSIONE_PUNTI_BASE) / 10000);
}

/**
 * **Quanto sta crescendo una gara, adesso.**
 *
 * `fatti`: `{ tipo: 'foto' | 'fiamma', chi, quando, foto }` — `chi` e' chi l'ha
 * fatto, `foto` (solo per le fiamme) l'identificativo della foto votata, che su
 * CRASY e' l'identificativo di chi l'ha mandata.
 */
function punteggioDiTendenza({ fatti, adesso, nataIl, creatore = '' }) {
  const inizio = adesso - FINESTRA_ORE * ORA;
  const fiammePerPersona = new Map();
  const persone = new Set();
  let peso = 0;
  let contati = 0;

  // Dal piu' vecchio: il tetto delle tre fiamme tiene le prime date.
  const ordinati = [...(fatti || [])].sort((a, b) => (a.quando || 0) - (b.quando || 0));

  for (const fatto of ordinati) {
    const quando = Number(fatto.quando) || 0;
    const chi = String(fatto.chi || '');

    if (!chi || quando < inizio || quando > adesso + 5 * 60 * 1000) {
      continue;
    }

    if (fatto.tipo === 'fiamma') {
      if (chi === creatore || chi === String(fatto.foto || '')) {
        continue;
      }

      const date = (fiammePerPersona.get(chi) || 0) + 1;

      fiammePerPersona.set(chi, date);

      if (date > FIAMME_PER_GARA) {
        continue;
      }
    } else if (fatto.tipo !== 'foto') {
      continue;
    }

    const oreFa = Math.max(0, (adesso - quando) / ORA);
    const freschezza = Math.pow(0.5, oreFa / MEZZA_VITA_ORE);

    peso += (fatto.tipo === 'foto' ? PESO_FOTO : PESO_FIAMMA) * freschezza;
    contati += 1;
    persone.add(chi);
  }

  if (!contati) {
    return { punteggio: 0, fatti: 0, persone: 0 };
  }

  const varieta = persone.size / contati;
  const etaOre = Math.max(0, (adesso - (Number(nataIl) || adesso)) / ORA);
  const vecchiaia = Math.pow(1 + etaOre / 24, 0.8);
  const punteggio = (peso * (0.5 + 0.5 * Math.sqrt(varieta))) / vecchiaia;

  return {
    punteggio: Math.round(punteggio * 1000) / 1000,
    fatti: contati,
    persone: persone.size,
  };
}

// ---------------------------------------------------------------------------
// I periodi, all'ora italiana
// ---------------------------------------------------------------------------

/** Anno, mese, giorno, ora e minuti di un istante, a Roma. */
function partiARoma(ms) {
  const parti = new Intl.DateTimeFormat('en-GB', {
    timeZone: 'Europe/Rome',
    year: 'numeric',
    month: '2-digit',
    day: '2-digit',
    hour: '2-digit',
    minute: '2-digit',
    second: '2-digit',
    hourCycle: 'h23',
  }).formatToParts(new Date(ms));
  const valore = (tipo) => Number(parti.find((p) => p.type === tipo).value);

  return {
    anno: valore('year'),
    mese: valore('month'),
    giorno: valore('day'),
    ora: valore('hour'),
    minuto: valore('minute'),
    secondo: valore('second'),
  };
}

/** Il millisecondo della mezzanotte italiana del giorno che contiene [ms]. */
function mezzanotteARoma(ms) {
  const p = partiARoma(ms);

  return ms - ((p.ora * 60 + p.minuto) * 60 + p.secondo) * 1000 - (ms % 1000);
}

function dueCifre(n) {
  return String(n).padStart(2, '0');
}

/**
 * **Il giorno e la settimana di adesso, in Italia**: come si chiamano e da
 * quando partono. La settimana e' quella ISO, da lunedi', e si chiama
 * `2026-W48`.
 */
function periodiDi(adesso) {
  const oggi = partiARoma(adesso);
  const inizioGiorno = mezzanotteARoma(adesso);

  // Il giorno della settimana, da un mezzogiorno UTC dello stesso giorno: non
  // cambia con l'ora legale.
  const mezzogiorno = Date.UTC(oggi.anno, oggi.mese - 1, oggi.giorno, 12);
  const giornoDellaSettimana = (new Date(mezzogiorno).getUTCDay() + 6) % 7; // 0 = lunedi'
  const inizioSettimana = mezzanotteARoma(inizioGiorno - giornoDellaSettimana * GIORNO + 12 * ORA);

  // La settimana ISO: quella che contiene il giovedi'.
  const giovedi = new Date(mezzogiorno + (3 - giornoDellaSettimana) * GIORNO);
  const annoIso = giovedi.getUTCFullYear();
  const primoGennaio = Date.UTC(annoIso, 0, 1, 12);
  const numero = 1 + Math.floor((giovedi.getTime() - primoGennaio) / (7 * GIORNO));

  return {
    giorno: `${oggi.anno}-${dueCifre(oggi.mese)}-${dueCifre(oggi.giorno)}`,
    inizioGiorno,
    settimana: `${annoIso}-W${dueCifre(numero)}`,
    inizioSettimana,
  };
}

// ---------------------------------------------------------------------------
// Le classifiche di un periodo
// ---------------------------------------------------------------------------

/**
 * Una gara fotografata dal server, ridotta a quello che serve alle classifiche.
 * Accetta i dati di un documento `challenges/{id}` piu' `fiamme` e `autore` (il
 * vero autore anche per le anonime, da `autori.js`).
 */
function fotoDellaGara(id, dati, { fiamme = 0, autore = '' } = {}) {
  const ms = (valore) => (valore && typeof valore.toMillis === 'function' ? valore.toMillis() : Number(valore) || 0);
  const pubblico = Array.isArray(dati.audience) ? dati.audience.includes('*') : true;

  return {
    id,
    titolo: String(dati.title || ''),
    autore: String(autore || dati.createdByUserId || ''),
    autoreNome: String(dati.createdByUsername || ''),
    anonima: dati.anonimo === true,
    pagataDaCrasy: dati.paidByCrasy === true,
    pubblica: pubblico && !dati.targetUserId,
    giornaliera: dati.isDaily === true,
    premio: Math.max(0, Math.trunc(Number(dati.prizeCents) || 0)),
    statoPremio: String(dati.prizeStatus || ''),
    partecipanti: Math.max(0, Math.trunc(Number(dati.participantsCount) || 0)),
    fiamme: Math.max(0, Math.trunc(Number(fiamme) || 0)),
    vincitore: String(dati.winnerUserId || ''),
    vincitoreNome: String(dati.winnerUsername || ''),
    iniziataIl: ms(dati.startsAt),
    finitaIl: ms(dati.endsAt),
  };
}

function inCima(mappa, ordine) {
  return [...mappa.values()].sort(ordine).slice(0, QUANTI_IN_CLASSIFICA);
}

/**
 * **Le classifiche di un periodo** `[da, a)`, da un elenco di gare fotografate.
 *
 * - `vincitori`: chi si e' preso piu' soldi, al netto, con le gare **finite**
 *   nel periodo e il premio davvero pagato (`paidOut`);
 * - `vittorie`: chi ha vinto piu' gare finite nel periodo, contando solo quelle
 *   con almeno due partecipanti — vincere da soli non e' vincere;
 * - `creator`: chi ha messo piu' soldi in palio con gare **lanciate** nel
 *   periodo e pagate davvero, a parita' chi ha fatto giocare piu' persone. Fuori
 *   le anonime (chi non si firma non sale in classifica, come nella classifica
 *   di sempre), le missioni pagate da CRASY e quelle rimborsate;
 * - `partecipate` e `popolari`: le gare vive nel periodo con piu' partecipanti e
 *   con piu' fiamme.
 *
 * Tutte guardano solo le gare **pubbliche**: una gara fra amici o una sfida a
 * una persona sola si gioca in pochi, e la si potrebbe vincere apposta.
 */
function classificheDel({ gare, da, a, adesso = Date.now() }) {
  const pubbliche = (gare || []).filter((g) => g && g.pubblica);
  const finite = pubbliche.filter((g) => g.finitaIl >= da && g.finitaIl < Math.min(a, adesso));
  const vincitori = new Map();
  const vittorie = new Map();
  const creator = new Map();

  for (const gara of finite) {
    if (!gara.vincitore) {
      continue;
    }

    if (gara.premio > 0 && gara.statoPremio === 'paidOut') {
      const riga = vincitori.get(gara.vincitore) || { userId: gara.vincitore, username: gara.vincitoreNome, cents: 0, count: 0 };

      riga.cents += nettoDelPremio(gara.premio);
      riga.count += 1;
      riga.username = riga.username || gara.vincitoreNome;
      vincitori.set(gara.vincitore, riga);
    }

    if (gara.partecipanti >= 2) {
      const riga = vittorie.get(gara.vincitore) || { userId: gara.vincitore, username: gara.vincitoreNome, cents: 0, count: 0 };

      riga.count += 1;
      riga.username = riga.username || gara.vincitoreNome;
      vittorie.set(gara.vincitore, riga);
    }
  }

  for (const gara of pubbliche) {
    const lanciataNelPeriodo = gara.iniziataIl >= da && gara.iniziataIl < a;
    const pagata = gara.premio > 0 && (gara.statoPremio === 'held' || gara.statoPremio === 'paidOut');

    if (!lanciataNelPeriodo || !pagata || gara.anonima || gara.pagataDaCrasy || !gara.autore || gara.autore === 'crasy') {
      continue;
    }

    const riga = creator.get(gara.autore) || { userId: gara.autore, username: gara.autoreNome, cents: 0, count: 0, partecipanti: 0 };

    riga.cents += gara.premio;
    riga.count += 1;
    riga.partecipanti += gara.partecipanti;
    riga.username = riga.username || gara.autoreNome;
    creator.set(gara.autore, riga);
  }

  const vive = pubbliche.filter((g) => g.iniziataIl < a && g.finitaIl >= da && g.statoPremio !== 'refunded');
  const missione = (g) => ({
    challengeId: g.id,
    titolo: g.titolo,
    autore: g.anonima ? '' : g.autoreNome,
    vincitore: g.vincitoreNome,
    premio: g.premio,
    partecipanti: g.partecipanti,
    fiamme: g.fiamme,
    finitaIl: g.finitaIl,
  });

  return {
    vincitori: inCima(vincitori, (x, y) => y.cents - x.cents || y.count - x.count || x.username.localeCompare(y.username)),
    vittorie: inCima(vittorie, (x, y) => y.count - x.count || x.username.localeCompare(y.username)),
    creator: inCima(creator, (x, y) => y.cents - x.cents || y.partecipanti - x.partecipanti || x.username.localeCompare(y.username)),
    partecipate: vive
      .filter((g) => g.partecipanti > 0)
      .sort((x, y) => y.partecipanti - x.partecipanti || y.fiamme - x.fiamme || x.titolo.localeCompare(y.titolo))
      .slice(0, QUANTI_IN_CLASSIFICA)
      .map(missione),
    popolari: vive
      .filter((g) => g.fiamme > 0)
      .sort((x, y) => y.fiamme - x.fiamme || y.partecipanti - x.partecipanti || x.titolo.localeCompare(y.titolo))
      .slice(0, QUANTI_IN_CLASSIFICA)
      .map(missione),
  };
}

module.exports = {
  FINESTRA_ORE,
  MEZZA_VITA_ORE,
  QUANTI_IN_CLASSIFICA,
  punteggioDiTendenza,
  periodiDi,
  mezzanotteARoma,
  fotoDellaGara,
  classificheDel,
  nettoDelPremio,
};
