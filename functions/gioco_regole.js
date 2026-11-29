'use strict';

/**
 * **Le regole del gioco: traguardi, XP e livelli.**
 *
 * Qui c'e' solo la logica, senza Firebase: chi conta cosa, quando una sfida e'
 * fatta, quanti XP vale, a che livello si e'. Il server (`gioco.js`) legge e
 * scrive il database e chiede qui ogni decisione; i test la provano senza un
 * database. Cosi' la regola che assegna dei punti esiste in un posto solo.
 *
 * ## Cosa si conta, e perche' solo questo
 *
 * Solo **fatti veri che il server vede**: una foto approvata in gara, una
 * fiamma data o ricevuta, un'amicizia, un commento sotto la foto di un altro,
 * una vittoria, un giorno di gioco, la serie. Niente che si possa dichiarare
 * dal telefono, e niente che si conti aprendo una schermata.
 *
 * Fuori, di proposito: gli inviti (CRASY non registra chi ha portato chi, vedi
 * `invite_friend.dart`), le visite ai profili (si conterebbero aprendo una
 * schermata), le condivisioni su Instagram (non si possono verificare), le
 * conversazioni (non c'e' una chat). In CRASY "completare una missione" e'
 * mandarci la foto: e' la metrica `foto`.
 */

const { oggiInItalia } = require('./calendario_del_fondo');

/** Cosa si puo' contare, detto come lo leggerebbe una persona. */
const METRICHE = {
  foto: 'foto mandate in gara e approvate',
  fiammeDate: 'fiamme date alle foto degli altri',
  fiammeRicevute: 'fiamme ricevute',
  amici: 'amicizie',
  commenti: 'foto di altri commentate',
  vittorie: 'missioni vinte',
  giorniGiocati: 'giorni in cui si e\' giocato',
  serieRecord: 'giorni di fila, il record',
};

/**
 * **Le metriche che valgono come record, non come conteggio.** La serie la
 * calcola gia' il server (`aggiornaLaSerie`): qui si tiene il massimo, che non
 * scende quando la serie si rompe.
 */
const A_VALORE = new Set(['serieRecord']);

/** Le icone che l'app sa disegnare. Una sconosciuta diventa la stella. */
const ICONE = ['foto', 'fiamma', 'amici', 'commento', 'coppa', 'serie', 'calendario', 'stella'];

function intero(valore, minimo, massimo, nome) {
  const numero = Number(valore);

  if (!Number.isInteger(numero) || numero < minimo || numero > massimo) {
    throw new Error(`${nome}: un numero intero da ${minimo} a ${massimo}.`);
  }

  return numero;
}

function testo(valore, massimo, nome) {
  const pulito = String(valore === undefined || valore === null ? '' : valore).trim();

  if (!pulito || pulito.length > massimo) {
    throw new Error(`${nome}: da 1 a ${massimo} caratteri.`);
  }

  return pulito;
}

function sfida(grezza, dove) {
  if (!grezza || typeof grezza !== 'object') {
    throw new Error(`${dove}: non e' una sfida.`);
  }

  const id = String(grezza.id || '');

  if (!/^[a-z0-9_]{2,40}$/.test(id)) {
    throw new Error(`${dove}: l'id va scritto con lettere minuscole, numeri e _ (2-40).`);
  }

  const metrica = String(grezza.metrica || '');

  if (!METRICHE[metrica]) {
    throw new Error(`${id}: la metrica "${metrica}" non esiste. Si puo' usare: ${Object.keys(METRICHE).join(', ')}.`);
  }

  return {
    id,
    titolo: testo(grezza.titolo, 40, `${id}.titolo`),
    descrizione: testo(grezza.descrizione, 120, `${id}.descrizione`),
    icona: ICONE.includes(grezza.icona) ? grezza.icona : 'stella',
    metrica,
    obiettivo: intero(grezza.obiettivo, 1, 100000, `${id}.obiettivo`),
    xp: intero(grezza.xp, 0, 10000, `${id}.xp`),
    attiva: grezza.attiva !== false,
  };
}

function senzaDoppioni(elenco, dove) {
  const visti = new Set();

  for (const voce of elenco) {
    if (visti.has(voce.id)) {
      throw new Error(`${dove}: l'id "${voce.id}" c'e' due volte.`);
    }

    visti.add(voce.id);
  }

  return elenco;
}

/**
 * **Le regole come devono essere, o un errore che dice cosa manca.**
 *
 * Le regole si cambiano dal pannello senza toccare il codice, quindi passano
 * tutte da qui prima di essere salvate: una soglia scritta male non deve poter
 * regalare XP a tutti, ne' bloccare il gioco a nessuno.
 */
function valida(grezze) {
  if (!grezze || typeof grezze !== 'object') {
    throw new Error('Le regole sono vuote.');
  }

  // **Le sfide del giorno non ci sono piu'** (29 novembre 2026). Erano quattro
  // su sei, ogni giorno le stesse, e dopo una settimana non chiedevano piu'
  // niente a nessuno. Un `giornaliere` scritto in `config/gioco` prima di oggi
  // si ignora: non si valida, non si salva, e non da' piu' XP.
  const permanenti = senzaDoppioni(
    (Array.isArray(grezze.permanenti) ? grezze.permanenti : []).map((voce, i) =>
      sfida(voce, `permanente ${i + 1}`)
    ),
    'permanenti'
  );

  if (permanenti.length > 100) {
    throw new Error('Le sfide permanenti vanno da 0 a 100.');
  }

  const livelli = Array.isArray(grezze.livelli) ? grezze.livelli : [];

  if (livelli.length < 2 || livelli.length > 30) {
    throw new Error('I livelli vanno da 2 a 30.');
  }

  const scale = livelli.map((voce, i) => ({
    numero: i + 1,
    nome: testo(voce && voce.nome, 30, `livello ${i + 1}.nome`),
    xp: intero(voce && voce.xp, 0, 10000000, `livello ${i + 1}.xp`),
  }));

  if (scale[0].xp !== 0) {
    throw new Error('Il primo livello parte da 0 XP.');
  }

  for (let i = 1; i < scale.length; i += 1) {
    if (scale[i].xp <= scale[i - 1].xp) {
      throw new Error(`Il livello ${i + 1} deve chiedere piu' XP del livello ${i}.`);
    }
  }

  return {
    versione: intero(grezze.versione === undefined ? 1 : grezze.versione, 1, 1000000, 'versione'),
    permanenti,
    livelli: scale,
  };
}

// ---------------------------------------------------------------------------
// Lo stato di una persona
// ---------------------------------------------------------------------------

function statoIniziale() {
  return {
    xp: 0,
    livello: 1,
    sfideCompletate: 0,
    contatori: {},
    completate: {},
    giorno: '',
    oggi: { scelte: [], contatori: {}, completate: {} },
  };
}

/** Il livello per una quantita' di XP: numero, nome, da dove parte e dove arriva. */
function livelloDi(xp, livelli) {
  let attuale = livelli[0];

  for (const livello of livelli) {
    if (xp >= livello.xp) {
      attuale = livello;
    }
  }

  const prossimo = livelli.find((livello) => livello.numero === attuale.numero + 1) || null;

  return {
    numero: attuale.numero,
    nome: attuale.nome,
    xpDa: attuale.xp,
    xpA: prossimo ? prossimo.xp : null,
    progresso: prossimo ? Math.min(1, (xp - attuale.xp) / (prossimo.xp - attuale.xp)) : 1,
  };
}

/**
 * **Il giorno nuovo**: i contatori di oggi ripartono da zero. Non c'e' piu'
 * nessuna sfida del giorno da scegliere: `oggi.scelte` resta vuoto, e c'e'
 * ancora solo perche' le versioni dell'app uscite prima di toglierle lo
 * leggono.
 */
function rinnova(stato, regole, uid, oggi) {
  if (stato.giorno === oggi && stato.oggi && Array.isArray(stato.oggi.scelte)) {
    return stato;
  }

  return {
    ...statoIniziale(),
    ...stato,
    giorno: oggi,
    oggi: { scelte: [], contatori: {}, completate: {} },
  };
}

/**
 * **Un evento ripetuto non conta due volte, uno annullato non conta.**
 *
 * Ogni fatto ha una chiave — "la fiamma di Anna alla foto di Bruno in quella
 * gara" — e un foglio che dice se oggi vale. Qui si decide di quanto si muove
 * il contatore quando quel fatto arriva (`attivo`) o se ne va (`!attivo`):
 *
 * - arriva la prima volta: +1, anche oggi;
 * - arriva di nuovo mentre vale gia' (il server riprova): niente;
 * - se ne va (fiamma tolta, foto ritirata): -1, e anche oggi se oggi aveva
 *   contato;
 * - torna dopo essersene andato: +1 al totale, ma **oggi solo se era contato
 *   oggi**. Togliere e rimettere la stessa fiamma il giorno dopo non fa una
 *   sfida del giorno nuova.
 */
function decidi(evento, attivo, oggi) {
  const valeva = Boolean(evento && evento.attivo === true);

  if (attivo) {
    if (valeva) {
      return { delta: 0 };
    }

    if (!evento) {
      return { delta: 1, contaOggi: true, evento: { attivo: true, giorno: oggi } };
    }

    const stessoGiorno = evento.giorno === oggi;

    return { delta: 1, contaOggi: stessoGiorno, evento: { attivo: true, giorno: evento.giorno || '' } };
  }

  if (!valeva) {
    return { delta: 0 };
  }

  return { delta: -1, contaOggi: evento.giorno === oggi, evento: { attivo: false, giorno: evento.giorno || '' } };
}

/**
 * **Un fatto entra nello stato: contatori, sfide fatte, XP, livello.**
 *
 * `delta` per i conteggi (+1, -1), `valore` per i record. Torna lo stato nuovo
 * e i premi da scrivere, ognuno con la chiave che lo rende unico per sempre
 * (`p_...`). Una sfida fatta non
 * si disfa quando un contatore scende: i punti dati restano dati, ma per
 * riprenderli bisogna rifare tutto da capo con fatti nuovi.
 */
function applica({ stato, regole, uid, oggi, metrica, delta = 0, valore = null, contaOggi = true, adesso = Date.now() }) {
  const base = rinnova(stato || statoIniziale(), regole, uid, oggi);
  const nuovo = {
    ...base,
    contatori: { ...(base.contatori || {}) },
    completate: { ...(base.completate || {}) },
    oggi: {
      scelte: [...base.oggi.scelte],
      contatori: { ...(base.oggi.contatori || {}) },
      completate: { ...(base.oggi.completate || {}) },
    },
  };
  const livelloPrima = livelloDi(nuovo.xp || 0, regole.livelli).numero;

  if (valore !== null && valore !== undefined) {
    nuovo.contatori[metrica] = Math.max(nuovo.contatori[metrica] || 0, Number(valore) || 0);
  } else if (delta) {
    nuovo.contatori[metrica] = Math.max(0, (nuovo.contatori[metrica] || 0) + delta);

    if (contaOggi && !A_VALORE.has(metrica)) {
      nuovo.oggi.contatori[metrica] = Math.max(0, (nuovo.oggi.contatori[metrica] || 0) + delta);
    }
  }

  const premi = [];

  for (const voce of regole.permanenti) {
    if (voce.attiva && !nuovo.completate[voce.id] && (nuovo.contatori[voce.metrica] || 0) >= voce.obiettivo) {
      nuovo.completate[voce.id] = adesso;
      premi.push({ chiave: `p_${voce.id}`, tipo: 'permanente', sfida: voce.id, titolo: voce.titolo, xp: voce.xp, giorno: oggi });
    }
  }

  nuovo.xp = (nuovo.xp || 0) + premi.reduce((somma, premio) => somma + premio.xp, 0);
  nuovo.sfideCompletate = (nuovo.sfideCompletate || 0) + premi.length;
  nuovo.livello = livelloDi(nuovo.xp, regole.livelli).numero;

  return { stato: nuovo, premi, livelloPrima, livelloDopo: nuovo.livello };
}

module.exports = {
  METRICHE,
  A_VALORE,
  ICONE,
  valida,
  statoIniziale,
  livelloDi,
  rinnova,
  decidi,
  applica,
  oggiInItalia,
};
