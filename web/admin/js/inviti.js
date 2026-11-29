/*
 * **Gli inviti e la promozione.**
 *
 * Sopra la promozione: accesa o spenta, quanto vale, cosa chiede. **Nasce spenta**: il
 * bonus e' denaro dato da CRASY per farsi conoscere, e prima di accenderlo vanno chiariti
 * fisco, Stripe e la disciplina delle operazioni a premio (vedi `legale.md`). Anche
 * accesa, il bonus si registra come credito promozionale e **non si preleva**.
 *
 * Sotto i numeri, chi invita di piu', i bonus dati con il loro identificativo, e i
 * tentativi respinti con il motivo: e' li' che si riconosce chi ci prova. Tutto lo scrive
 * il server (`functions/inviti.js`); da qui si cambia solo la promozione.
 */
import { chiedi, dillo, euro, html, metti, nome, numero, pannello, quando, tasti, testata } from './base.js';

const MOTIVI = {
  'codice-scritto-male': 'codice scritto male',
  'codice-inesistente': 'codice inesistente',
  'auto-invito': 'si è invitato da solo',
  'troppo-tardi': 'iscrizione già finita',
  'troppi-oggi': 'troppi inviti in un giorno',
  'telefono-gia-usato': 'telefono già usato per un invito',
};

export async function mostraInviti(contenuto, parametri, ancoraQui) {
  const dati = await pannello('inviti');

  if (!ancoraQui()) {
    return;
  }

  const p = dati.promozione;
  const n = dati.numeri;

  metti(
    contenuto,
    html`
      ${testata('Inviti', 'Codici personali, inviti validi e la promozione dei bonus. Un invito vale quando l’amico ha confermato email e telefono e finito l’iscrizione.')}

      <div class="numeri" style="margin-bottom:18px">
        <div class="numero"><div class="occhiello">Codici</div><div class="numero__cifra">${numero(n.codici)}</div></div>
        <div class="numero"><div class="occhiello">Iscritti con un codice</div><div class="numero__cifra">${numero(n.attribuiti)}</div></div>
        <div class="numero"><div class="occhiello occhiello--rosso">Validi</div><div class="numero__cifra">${numero(n.validi)}</div></div>
        <div class="numero"><div class="occhiello">Bonus dati</div><div class="numero__cifra">${numero(n.bonus)}</div><div class="numero__nota">${euro(n.bonusCents)}</div></div>
      </div>

      <article class="carta" style="margin-bottom:18px">
        <div class="pastiglie" style="margin-bottom:10px">
          <span class="pastiglia ${p.attiva ? 'pastiglia--rossa' : ''}">${p.attiva ? 'Promozione accesa' : 'Promozione spenta'}</span>
          <span class="pastiglia ${dati.assegnati >= p.posti ? 'pastiglia--rossa' : ''}">${dati.assegnati >= p.posti ? 'Posti esauriti' : `Restano ${numero(p.posti - dati.assegnati)} posti`}</span>
          <span class="pastiglia">Bonus non prelevabile</span>
        </div>
        <p class="sotto-riga" style="margin:0 0 12px">
          ${numero(p.invitiRichiesti)} amici validi + una missione pubblica da almeno ${euro(p.premioMinimoCents)}, arrivata in fondo con il premio consegnato: ${euro(p.bonusCents)}, una volta per account, ai primi ${numero(p.posti)}. Dati finora: ${numero(dati.assegnati)}.
        </p>
        <label style="display:flex;gap:8px;align-items:center;margin-bottom:12px">
          <input id="promoAttiva" type="checkbox" ${p.attiva ? 'checked' : ''}> Accesa
        </label>
        <label for="promoBonus">Bonus (€)</label>
        <input id="promoBonus" type="number" min="1" max="50" step="0.5" value="${(p.bonusCents / 100).toString()}" style="width:120px">
        <label for="promoInviti">Amici validi richiesti</label>
        <input id="promoInviti" type="number" min="1" max="50" step="1" value="${p.invitiRichiesti}" style="width:120px">
        <label for="promoMinimo">Premio minimo della missione (€)</label>
        <input id="promoMinimo" type="number" min="1" max="100" step="0.5" value="${(p.premioMinimoCents / 100).toString()}" style="width:120px">
        <label for="promoPosti">Posti: quanti bonus in tutto</label>
        <input id="promoPosti" type="number" min="1" max="100000" step="1" value="${p.posti}" style="width:120px">
        <div class="comandi">
          <button class="tasto tasto--nero" data-fai="salva">Salva la promozione</button>
          <button class="tasto" data-fai="ricontrolla">Ricontrolla adesso</button>
        </div>
        <p class="sotto-riga" style="margin-top:8px">“Ricontrolla” rifà subito il giro che il server fa ogni ora: decide gli inviti in sospeso e dà i bonus maturati, se la promozione è accesa.</p>
      </article>

      <article class="carta" style="margin-bottom:18px">
        <div class="occhiello" style="margin-bottom:10px">Chi invita di più</div>
        ${dati.classifica.length
          ? html`<div class="righe">
              ${dati.classifica.map(
                (c, i) => html`<div style="display:flex;justify-content:space-between;gap:14px">
                  <div><b>${i + 1}.</b> ${nome(c.uid, c.username)} <code>${c.codice}</code>
                    <span class="fioco">· ${numero(c.invitati)} iscritti${c.missione ? ' · missione fatta' : ''}${c.bonus ? ' · bonus dato' : ''}</span></div>
                  <b class="rosso nowrap">${numero(c.validi)} validi</b>
                </div>`
              )}
            </div>`
          : html`<p class="vuoto">Nessuno ha ancora invitato qualcuno.</p>`}
      </article>

      <article class="carta" style="margin-bottom:18px">
        <div class="occhiello" style="margin-bottom:10px">Bonus dati</div>
        ${dati.bonus.length
          ? html`<div class="righe">
              ${dati.bonus.map(
                (b) => html`<div style="display:flex;justify-content:space-between;gap:14px">
                  <div>${nome(b.uid, b.username)} <span class="fioco">· ${quando(b.il)} · <code>${b.transazione}</code>${b.missione ? ` · «${b.missione}»` : ''}</span></div>
                  <b class="rosso nowrap">${euro(b.cents)}</b>
                </div>`
              )}
            </div>`
          : html`<p class="vuoto">Nessun bonus, per ora.</p>`}
      </article>

      <article class="carta">
        <div class="occhiello" style="margin-bottom:10px">Tentativi respinti</div>
        ${dati.rifiutati.length
          ? html`<div class="righe">
              ${dati.rifiutati.map(
                (r) => html`<div style="display:flex;justify-content:space-between;gap:14px">
                  <div>${r.chi ? nome(r.chi, r.username) : 'qualcuno'} <code>${r.codice}</code> <span class="fioco">· ${quando(r.il)}</span></div>
                  <span class="nowrap">${MOTIVI[r.motivo] || r.motivo}</span>
                </div>`
              )}
            </div>`
          : html`<p class="vuoto">Nessun tentativo respinto.</p>`}
      </article>
    `
  );

  tasti(contenuto, {
    salva: async () => {
      const cents = (id) => Math.round(Number(document.getElementById(id).value) * 100);
      const attiva = document.getElementById('promoAttiva').checked;

      if (attiva && !p.attiva) {
        const si = await chiedi({
          titolo: 'Accendere la promozione?',
          testo: 'Da adesso chi completa le condizioni riceve il bonus, registrato come credito non prelevabile. Prima di accenderla vanno chiariti fisco e regole delle operazioni a premio.',
          tasto: 'Accendi',
        });

        if (!si) {
          return;
        }
      }

      await pannello('promozioneInviti', {
        attiva,
        bonusCents: cents('promoBonus'),
        invitiRichiesti: Number(document.getElementById('promoInviti').value),
        premioMinimoCents: cents('promoMinimo'),
        posti: Number(document.getElementById('promoPosti').value),
      });
      dillo(attiva ? 'Promozione accesa.' : 'Promozione salvata, spenta.');
      await mostraInviti(contenuto, parametri, ancoraQui);
    },
    ricontrolla: async () => {
      const esito = await pannello('ricontrollaInviti');

      dillo(`Inviti decisi: ${esito.decisi}. Bonus dati: ${esito.bonus}.`);
      await mostraInviti(contenuto, parametri, ancoraQui);
    },
  });
}
