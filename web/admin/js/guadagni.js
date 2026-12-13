/*
 * **Guadagni: quanto ti resta davvero, nel periodo che scegli.**
 *
 * Si legge dall'alto in basso: quante missioni sono partite, quanto abbiamo trattenuto,
 * quanto se n'e' preso Stripe, il netto, quanto sono costati i servizi, il risultato.
 *
 * **Stripe c'e', ma non e' una spesa tua**: si prende la sua parte dal saldo Stripe
 * prima che i soldi arrivino, e su ogni missione pagata con la carta quella parte la
 * coprono le spese di incasso pagate da chi lancia. Il numero da guardare e' il netto.
 * Le spese che escono davvero dal tuo portafoglio sono i servizi: AI, Firebase e
 * Google, le spese fisse. Il conto lo fa il server (`functions/guadagni_regole.js`).
 */
import { dillo, euro, html, metti, numero, pannello, tasti, testata } from './base.js';

const PERIODI = [
  { id: 'oggi', nome: 'Oggi' },
  { id: 'settimana', nome: '7 giorni' },
  { id: 'mese', nome: 'Questo mese' },
  { id: 'anno', nome: 'Quest’anno' },
  { id: 'scegli', nome: 'Scegli le date' },
];

const GIORNO_VALIDO = /^\d{4}-\d{2}-\d{2}$/;

function dataCorta(giorno) {
  const [a, m, g] = giorno.split('-').map(Number);

  return new Date(a, m - 1, g).toLocaleDateString('it-IT', { weekday: 'short', day: 'numeric', month: 'short' });
}

function meseLungo(mese) {
  const [a, m] = mese.split('-').map(Number);

  return new Date(a, m - 1, 1).toLocaleDateString('it-IT', { month: 'long', year: 'numeric' });
}

function oggi() {
  return new Date().toLocaleDateString('sv-SE', { timeZone: 'Europe/Rome' });
}

/** La riga di una cascata: nome, nota, cifra. Le uscite si scrivono con il meno. */
function voce(nome, cents, { nota = '', meno = false, forte = false, tenue = false, rosso = false } = {}) {
  return html`<tr style="${tenue ? 'color:var(--fioco)' : ''}">
    <td>${forte ? html`<b>${nome}</b>` : nome}${nota ? html`<div class="sotto-riga">${nota}</div>` : ''}</td>
    <td class="num">${forte ? html`<b class="${rosso ? 'rosso' : ''}">${meno ? '− ' : ''}${euro(cents)}</b>` : html`${meno ? '− ' : ''}${euro(cents)}`}</td>
  </tr>`;
}

function cascata(t, r) {
  return html`<div class="tabella-giro" style="margin-bottom:18px"><table>
    <tbody>
      ${voce('Trattenuto sulle missioni', t.trattenutoMissioni, {
        nota: 'Il 10% del premio, i 5 centesimi di servizio e le spese di incasso che paga chi lancia.',
      })}
      ${t.mance ? voce('Mance', t.mance) : ''}
      ${t.speseDiPrelievo ? voce('Spese di prelievo trattenute', t.speseDiPrelievo, { nota: 'Un euro a ogni prelievo dei vincitori.' }) : ''}
      ${voce('Trattenuto', t.trattenuto, { forte: true })}
      ${voce('Stripe · commissioni sui pagamenti con la carta', t.stripeIncassi, {
        meno: true,
        tenue: true,
        nota: 'Circa 0,25 € + 1,5% per ogni pagamento con la carta. Le paga chi lancia: sono già dentro il trattenuto qui sopra (le spese di incasso), quindi si annullano.',
      })}
      ${t.stripeAltro ? voce('Stripe · conti dei vincitori e altro', t.stripeAltro, {
        meno: true,
        tenue: true,
        nota: '2 € al mese per ogni vincitore con un conto attivo, e gli extra. Li prende Stripe dal saldo Stripe; l’euro di spese a ogni prelievo serve a coprirli.',
      }) : ''}
      ${voce('Netto su Stripe', t.netto, { forte: true, rosso: t.netto < 0 })}
      ${voce('AI (giudizi delle missioni)', t.ai, { meno: true, nota: 'Stima dai gettoni dichiarati da OpenAI.' })}
      ${voce('Firebase e Google', t.google, { meno: true, nota: r.googleStimato ? 'Stima: la media degli ultimi trenta giorni, uguale per ogni giorno.' : 'Dalla fattura di Google.' })}
      ${voce('Spese fisse', t.fisse, { meno: true, nota: 'La quota del periodo: un abbonamento annuale pesa un trecentosessantacinquesimo al giorno.' })}
      ${voce('Servizi', t.servizi, { meno: true, forte: true })}
      ${voce('Risultato', t.risultato, { forte: true, rosso: t.risultato < 0 })}
    </tbody>
  </table></div>`;
}

/**
 * **Dove vanno i tuoi guadagni**, detto come una ricevuta: hai guadagnato tanto; tanto
 * va a Stripe per questo, tanto a Google per quello, tanto all'AI; ti resta tanto.
 * Ogni destinazione con il suo perche', dalla piu' pesante.
 */
function doveVanno(t, r) {
  const destinazioni = [
    // Stripe voce per voce, ognuna con il suo perche' scritto dal server
    // (`functions/spiegazioni.js`): quanti pagamenti, quanti vincitori, quanto.
    ...(t.stripeVoci || []).map((voce) => ({
      chi: `Stripe · ${voce.nome.replace(/^Extra: /, '')}`,
      cents: voce.cents,
      perche: voce.perche,
    })),
    {
      chi: 'Google',
      cents: t.google,
      perche: r.googleStimato
        ? 'per Firebase: database, foto, funzioni del server. È una stima, la media degli ultimi trenta giorni.'
        : 'per Firebase: database, foto, funzioni del server.',
    },
    {
      chi: 'OpenAI',
      cents: t.ai,
      perche: 'per l’AI che controlla le missioni prima che escano.',
    },
    ...(t.fisseVoci || []).map((voce) => ({
      chi: voce.nome,
      cents: voce.cents,
      perche: 'spesa fissa: la parte che tocca a questo periodo.',
    })),
  ]
    .filter((d) => d.cents > 0)
    .sort((x, y) => y.cents - x.cents);

  const resta = t.trattenuto - destinazioni.reduce((somma, d) => somma + d.cents, 0);

  return html`<article class="carta" style="margin-bottom:18px">
    <div class="occhiello" style="margin-bottom:6px">Dove vanno i tuoi guadagni</div>
    <div style="font-size:26px;font-weight:800;margin-bottom:4px">Hai guadagnato ${euro(t.trattenuto)}</div>
    <p class="sotto-riga" style="margin:0 0 14px">Quello che CRASY ha tenuto da ${r.missioniContate ? `${numero(t.missioni)} ${t.missioni === 1 ? 'missione' : 'missioni'}` : 'le missioni'}${t.mance ? ', dalle mance' : ''}${t.speseDiPrelievo ? ' e dalle spese di prelievo' : ''}. I premi non ci sono: vanno ai vincitori.</p>
    ${destinazioni.length
      ? html`<div class="righe">
          ${destinazioni.map(
            (d) => html`<div style="display:flex;justify-content:space-between;gap:14px;align-items:flex-start">
              <div><b>${d.chi}</b> <span class="sotto-riga">— ${d.perche}</span></div>
              <b class="nowrap">${euro(d.cents)}</b>
            </div>`
          )}
        </div>`
      : html`<p class="vuoto" style="padding:6px 0">Nessuna spesa nel periodo.</p>`}
    <div style="display:flex;justify-content:space-between;gap:14px;margin-top:14px;padding-top:12px;border-top:1px solid var(--riga)">
      <b>${resta >= 0 ? 'Ti restano' : 'Sei sotto di'}</b>
      <b class="${resta < 0 ? 'rosso' : ''}" style="font-size:20px">${euro(Math.abs(resta))}</b>
    </div>
    ${resta < 0
      ? html`<p class="sotto-riga" style="margin-top:6px">Le spese del periodo sono più di quello che hai guadagnato: con pochi euro trattenuti a missione, i servizi pesano finché le missioni sono poche.</p>`
      : ''}
  </article>`;
}

function numeri(t, r) {
  const sotto = t.risultato < 0;

  return html`<div class="numeri" style="margin-bottom:18px">
    <div class="numero">
      <div class="occhiello">Missioni lanciate</div>
      <div class="numero__cifra">${r.missioniContate ? numero(t.missioni) : '—'}</div>
      <div class="numero__nota">${r.missioniContate
        ? `${numero(t.dallaCarta)} con la carta · ${numero(t.dalPortafoglio)} col portafoglio · ${numero(t.dalFondo)} dal fondo`
        : 'non ancora contate'}</div>
    </div>
    <div class="numero">
      <div class="occhiello">Trattenuto</div>
      <div class="numero__cifra">${euro(t.trattenuto)}</div>
      <div class="numero__nota">quello che resta a CRASY, prima di Stripe</div>
    </div>
    <div class="numero">
      <div class="occhiello occhiello--rosso">Netto</div>
      <div class="numero__cifra">${euro(t.netto)}</div>
      <div class="numero__nota">dopo Stripe (${euro(t.stripe)}, dal saldo Stripe)</div>
    </div>
    <div class="numero">
      <div class="occhiello">Servizi</div>
      <div class="numero__cifra">${euro(t.servizi)}</div>
      <div class="numero__nota">AI ${euro(t.ai)} · Google ${euro(t.google)} · fisse ${euro(t.fisse)}</div>
    </div>
    <div class="numero ${sotto ? 'numero--allarme' : ''}">
      <div class="occhiello ${sotto ? 'occhiello--rosso' : ''}">Risultato</div>
      <div class="numero__cifra">${euro(t.risultato)}</div>
      <div class="numero__nota">netto − servizi</div>
    </div>
  </div>`;
}

function tabella(r) {
  const perMese = r.giorni > 62;
  const righe = perMese ? r.perMese : r.perGiorno;

  if (!righe.length) {
    return html`<p class="vuoto">Nessun giorno nel periodo.</p>`;
  }

  return html`
    <div class="occhiello" style="margin:22px 0 10px">${perMese ? 'Mese per mese' : 'Giorno per giorno'}</div>
    <div class="tabella-giro"><table>
      <thead><tr>
        <th>${perMese ? 'Mese' : 'Giorno'}</th>
        <th class="num">Missioni</th>
        <th class="num">Trattenuto</th>
        <th class="num">Stripe</th>
        <th class="num">Netto</th>
        <th class="num">Servizi</th>
        <th class="num">Risultato</th>
      </tr></thead>
      <tbody>
        ${righe.map(
          (x) => html`<tr>
            <td class="nowrap">${perMese ? meseLungo(x.giorno) : dataCorta(x.giorno)}</td>
            <td class="num">${r.missioniContate ? numero(x.missioni) : '—'}</td>
            <td class="num">${euro(x.trattenuto)}</td>
            <td class="num fioco">${euro(x.stripe)}</td>
            <td class="num">${euro(x.netto)}</td>
            <td class="num">${euro(x.servizi)}</td>
            <td class="num"><b class="${x.risultato < 0 ? 'rosso' : ''}">${euro(x.risultato)}</b></td>
          </tr>`
        )}
      </tbody>
    </table></div>`;
}

function scelta(periodo, da, a) {
  return html`
    <div class="schede">
      ${PERIODI.map(
        (p) => html`<a class="scheda ${p.id === periodo ? 'scelta' : ''}" href="#/guadagni/${p.id}">${p.nome}</a>`
      )}
    </div>
    ${periodo === 'scegli'
      ? html`<div style="display:flex;gap:12px;align-items:flex-end;flex-wrap:wrap;margin:-8px 0 22px">
          <div><label for="guadagniDa">Dal</label><input id="guadagniDa" type="date" value="${da}" max="${oggi()}"></div>
          <div><label for="guadagniA">Al</label><input id="guadagniA" type="date" value="${a}" max="${oggi()}"></div>
          <button class="tasto tasto--nero" data-fai="mostra">Mostra</button>
        </div>`
      : ''}`;
}

export async function mostraGuadagni(contenuto, parametri, ancoraQui) {
  const periodo = PERIODI.some((p) => p.id === parametri[0]) ? parametri[0] : 'mese';
  const da = GIORNO_VALIDO.test(parametri[1] || '') ? parametri[1] : `${oggi().slice(0, 7)}-01`;
  const a = GIORNO_VALIDO.test(parametri[2] || '') ? parametri[2] : oggi();

  metti(
    contenuto,
    html`
      ${testata('Guadagni', 'Quanto ti resta davvero. Stripe si vede, ma non è una spesa tua: le spese vere sono i servizi.')}
      ${scelta(periodo, da, a)}
      <p class="carico">Carico…</p>
    `
  );

  tasti(contenuto, {
    mostra: async () => {
      const dal = document.getElementById('guadagniDa').value;
      const al = document.getElementById('guadagniA').value;

      if (!GIORNO_VALIDO.test(dal) || !GIORNO_VALIDO.test(al) || al < dal) {
        dillo('Scegli due date, la seconda dopo la prima.', { errore: true });

        return;
      }

      location.hash = `#/guadagni/scegli/${dal}/${al}`;
    },
  });

  const r = await pannello('guadagni', periodo === 'scegli' ? { da, a } : { periodo });

  if (!ancoraQui()) {
    return;
  }

  const t = r.totali;

  metti(
    contenuto,
    html`
      ${testata('Guadagni', 'Quanto ti resta davvero. Stripe si vede, ma non è una spesa tua: le spese vere sono i servizi.')}
      ${scelta(periodo, r.da, r.a)}
      <p class="sotto-riga" style="margin:-8px 0 16px">
        ${r.da === r.a ? dataCorta(r.da) : `Dal ${dataCorta(r.da)} al ${dataCorta(r.a)}`} · ${numero(r.giorni)} ${r.giorni === 1 ? 'giorno' : 'giorni'}
        ${t.premiInPalio ? html` · premi messi in palio ${euro(t.premiInPalio)} (vanno ai vincitori, non sono tuoi)` : ''}
        ${t.annullate ? html` · ${numero(t.annullate)} ${t.annullate === 1 ? 'missione annullata o rimborsata' : 'missioni annullate o rimborsate'}` : ''}
      </p>
      ${r.mancano && r.mancano.length
        ? html`<div class="avviso" style="margin-bottom:18px"><strong>Conto incompleto.</strong> Non hanno risposto: ${r.mancano.join(', ')}.</div>`
        : ''}
      ${doveVanno(t, r)}
      ${numeri(t, r)}
      ${t.inAttesa
        ? html`<p class="sotto-riga" style="margin:-6px 0 18px">${euro(t.inAttesa)} del trattenuto viene da missioni ancora aperte: se nessuno partecipa, tornano indietro.</p>`
        : ''}
      ${cascata(t, r)}
      ${tabella(r)}
    `
  );
}
