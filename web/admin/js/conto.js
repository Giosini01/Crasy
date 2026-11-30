/*
 * **L'estratto conto di CRASY**: entrate tue, spese voce per voce, risultato, e perche'.
 *
 * Un componente solo, letto dalla panoramica, da Soldi e da Spese: prima ognuna faceva le
 * sue sottrazioni, e i tre "ti resta" non tornavano fra loro. Il conto lo fa il server
 * (`functions/conto.js`); qui si mette in ordine, dall'alto in basso come si legge un
 * estratto: cosa e' entrato di tuo, cosa e' uscito, quanto resta.
 */
import { euro, html, numero, quando } from './base.js';

const TIPO = { vero: 'vero', stima: 'stima', 'scritta da te': 'scritta da te' };

function rigaVoce(voce, { conGruppo = false } = {}) {
  return html`<tr>
    <td>
      ${conGruppo ? html`<span class="sotto-riga">${voce.gruppo} · </span>` : ''}${voce.nome}
      ${voce.nota ? html`<div class="sotto-riga">${voce.nota}</div>` : ''}
    </td>
    <td class="num sotto-riga">${voce.quante ? numero(voce.quante) : ''}</td>
    <td class="num sotto-riga">${voce.tipo ? TIPO[voce.tipo] || voce.tipo : ''}</td>
    <td class="num">${euro(voce.cents)}</td>
  </tr>`;
}

function rigaTotale(nome, cents, { rosso = false } = {}) {
  return html`<tr>
    <td><b>${nome}</b></td><td></td><td></td>
    <td class="num"><b class="${rosso ? 'rosso' : ''}">${euro(cents)}</b></td>
  </tr>`;
}

/** Il numero grande, con sotto da dove viene. Per la panoramica e per la testa di Soldi. */
export function risultatoInBreve(c) {
  const sotto = c.risultato < 0;

  return html`
    <div class="numero ${sotto ? 'numero--allarme' : ''}">
      <div class="occhiello ${sotto ? 'occhiello--rosso' : ''}">Risultato, ${c.giorni} giorni</div>
      <div class="numero__cifra">${euro(c.risultato)}</div>
      <div class="numero__nota">entrate ${euro(c.entrate.totale)} − spese ${euro(c.uscite.totale)}</div>
    </div>
  `;
}

/** Il perche' di un risultato sotto zero, con le cifre. Niente se non e' sotto. */
export function perche(c) {
  if (!c.perche || !c.perche.length) {
    return '';
  }

  return html`<div class="avviso">
    <strong>Perché sei sotto zero.</strong>
    <ul style="margin:8px 0 0;padding-left:18px">
      ${c.perche.map((frase) => html`<li>${frase}</li>`)}
    </ul>
  </div>`;
}

/** Le fonti che non hanno risposto: il risultato e' incompleto, e lo si dice. */
function mancano(c) {
  return c.mancano && c.mancano.length
    ? html`<div class="avviso"><strong>Conto incompleto.</strong> Non hanno risposto: ${c.mancano.join(', ')}. Le cifre qui sotto non le contano.</div>`
    : '';
}

/** **L'estratto per intero**, dall'alto in basso. */
export function estratto(c) {
  const entrate = c.entrate.voci;
  const uscite = c.uscite.voci;

  return html`
    ${mancano(c)}
    ${perche(c)}

    <div class="numeri">
      ${risultatoInBreve(c)}
      <div class="numero">
        <div class="occhiello">Entrate tue</div>
        <div class="numero__cifra">${euro(c.entrate.totale)}</div>
        <div class="numero__nota">${c.inAttesa ? `di cui ${euro(c.inAttesa)} su missioni ancora in gara: possono tornare indietro` : 'quello che resta a CRASY'}</div>
      </div>
      <div class="numero">
        <div class="occhiello">Spese</div>
        <div class="numero__cifra">${euro(c.uscite.totale)}</div>
        <div class="numero__nota">di cui Stripe ${euro(c.uscite.stripe)}</div>
      </div>
    </div>

    <h3 class="occhiello" style="margin:26px 0 8px">1 · Cosa è entrato di tuo</h3>
    <div class="tabella-giro"><table>
      <thead><tr><th>Voce</th><th class="num">Quante</th><th class="num"></th><th class="num">Quanto</th></tr></thead>
      <tbody>
        ${entrate.map((voce) => rigaVoce(voce))}
        ${rigaTotale('Totale entrate', c.entrate.totale)}
      </tbody>
    </table></div>

    <h3 class="occhiello" style="margin:26px 0 8px">2 · Cosa è uscito</h3>
    <div class="tabella-giro"><table>
      <thead><tr><th>Voce, dalla più grande</th><th class="num">Quante</th><th class="num">Che cifra è</th><th class="num">Quanto</th></tr></thead>
      <tbody>
        ${uscite.length
          ? uscite.map((voce) => rigaVoce(voce, { conGruppo: true }))
          : html`<tr><td colspan="4" class="sotto-riga">Nessuna spesa nel periodo.</td></tr>`}
        ${rigaTotale('Totale spese', c.uscite.totale)}
      </tbody>
    </table></div>
    <p class="sotto-riga" style="margin:8px 0 0">
      “Vero” è letto da Stripe o dalla fattura; “stima” è calcolato (l'AI sui gettoni, Firebase sul listino);
      “scritta da te” sono le spese fisse, che si cambiano in <a href="#/spese">Spese</a>.
    </p>

    <h3 class="occhiello" style="margin:26px 0 8px">3 · Quanto resta</h3>
    <div class="tabella-giro"><table>
      <tbody>
        ${rigaTotale('Entrate tue', c.entrate.totale)}
        ${rigaTotale('− Spese', -c.uscite.totale)}
        ${rigaTotale('= Risultato', c.risultato, { rosso: c.risultato < 0 })}
      </tbody>
    </table></div>

    <h3 class="occhiello" style="margin:26px 0 8px">4 · Il giro dei soldi che non sono tuoi</h3>
    <div class="numeri">
      <div class="numero"><div class="occhiello">Entrati su Stripe</div><div class="numero__cifra">${euro(c.giro.incassato)}</div><div class="numero__nota">tutti i pagamenti, prima di ogni divisione</div></div>
      <div class="numero"><div class="occhiello">Girati ai vincitori</div><div class="numero__cifra">${euro(c.giro.aiVincitori)}</div><div class="numero__nota">premi spostati sui loro conti Stripe</div></div>
      <div class="numero"><div class="occhiello">Rimborsati</div><div class="numero__cifra">${euro(c.giro.rimborsi)}</div><div class="numero__nota">missioni annullate o senza nessuno</div></div>
      <div class="numero"><div class="occhiello">Ricariche del fondo</div><div class="numero__cifra">${euro(c.giro.ricaricheFondo)}</div><div class="numero__nota">soldi tuoi per i premi delle missioni automatiche</div></div>
      <div class="numero"><div class="occhiello">Mandati sul tuo conto</div><div class="numero__cifra">${euro(c.giro.inBanca)}</div><div class="numero__nota">bonifici da Stripe alla tua banca</div></div>
    </div>
    <p class="sotto-riga" style="margin:8px 0 0">
      Non entrano nel risultato: sono premi di altri, soldi restituiti, o soldi tuoi che cambiano posto.
      Le ricariche del fondo sono soldi che metti tu: i premi che pagano non sono contati come spesa.
    </p>

    ${c.incassi && c.incassi.length
      ? html`<details class="dettagli">
          <summary>5 · Incasso per incasso (${numero(c.incassi.length)})</summary>
          <div class="tabella-giro"><table>
            <thead><tr>
              <th>Quando</th><th>Cosa</th><th class="num">Pagato</th><th class="num">Reso</th>
              <th class="num">Stripe</th><th class="num">Al vincitore</th><th class="num">Tuo</th><th>Stato</th>
            </tr></thead>
            <tbody>
              ${c.incassi.map(
                (r) => html`<tr>
                  <td class="nowrap">${quando(r.quando)}</td>
                  <td>${r.cosa}${r.titolo ? html`<div class="sotto-riga">${r.titolo}</div>` : ''}</td>
                  <td class="num">${euro(r.pagato)}</td>
                  <td class="num">${r.reso ? euro(r.reso) : '—'}</td>
                  <td class="num">${euro(r.stripe)}</td>
                  <td class="num">${r.alVincitore ? euro(r.alVincitore) : '—'}</td>
                  <td class="num"><b class="${r.tuo < 0 ? 'rosso' : ''}">${euro(r.tuo)}</b></td>
                  <td class="sotto-riga">${r.stato}</td>
                </tr>`
              )}
            </tbody>
          </table></div>
          <p class="sotto-riga" style="margin:8px 0 0">“Tuo” qui è già senza la commissione di Stripe su quell'incasso.</p>
        </details>`
      : html`<p class="vuoto">Nessun incasso nel periodo.</p>`}
  `;
}
