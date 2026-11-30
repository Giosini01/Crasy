/*
 * **I soldi di CRASY**: il conto del periodo, i bonifici da fare a mano, le mance.
 *
 * Su Stripe arriva tutto insieme: premi di altri, spese e la parte di CRASY. Il conto li
 * divide (vedi `conto.js`): entrate tue, spese voce per voce — Stripe, AI convertita in
 * euro, Firebase, spese fisse — e quanto resta. E' lo stesso numero della panoramica e di
 * Spese.
 */
import {
  caricaIn,
  chiama,
  chiedi,
  dillo,
  dollari,
  euro,
  html,
  metti,
  nome,
  numero,
  pannello,
  quando,
  quanti,
  tasti,
  testata,
} from './base.js';
import { estratto } from './conto.js';

const PERIODI = [7, 30, 90, 365];

function nomePeriodo(giorni) {
  return giorni === 365 ? 'Un anno' : `${giorni} giorni`;
}

/**
 * **Il conto del periodo, per filo e per segno.** Lo stesso della panoramica e di Spese:
 * vedi `conto.js`.
 */
async function caricaGuadagni(dove, giorni) {
  await caricaIn(dove, async () => {
    metti(dove, estratto(await pannello('conto', { giorni })));
  });
}

async function caricaPrelievi(dove) {
  await caricaIn(dove, async () => {
    const { richieste } = await chiama('adminListPayouts');

    metti(
      dove,
      richieste.length
        ? html`<div class="carte">
            ${richieste.map(
              (r) => html`<article class="carta">
                <div class="premio">${euro(r.amountCents)}</div>
                <p style="margin:12px 0 0">
                  <b>${`${r.firstName} ${r.lastName}`.trim() || '—'}</b>
                  ${nome(r.userId, r.username)}
                </p>
                <p style="margin:8px 0 0"><code>${r.iban}</code></p>
                ${r.fiscalCode ? html`<p class="sotto-riga" style="margin:6px 0 0">${r.fiscalCode}</p>` : ''}
                <p class="sotto-riga" style="margin:6px 0 0">Chiesto ${quando(r.createdAt)}</p>
                <div class="comandi">
                  <button class="tasto tasto--nero" data-fai="pagato" data-id="${r.id}" data-quanto="${euro(r.amountCents)}">Bonifico fatto</button>
                  <button class="tasto" data-fai="nonRiuscito" data-id="${r.id}">Non riuscito</button>
                </div>
              </article>`
            )}
          </div>`
        : html`<p class="vuoto">Nessuno aspetta dei soldi.</p>`
    );
  });
}

export async function caricaSpeseAI(dove) {
  await caricaIn(dove, async () => {
    const a = await pannello('speseAI');
    const perMille = a.allaMissione === null ? null : a.allaMissione * 1000;

    metti(
      dove,
      html`
        <div class="numeri">
          <div class="numero"><div class="occhiello">Oggi</div><div class="numero__cifra">${dollari(a.oggi.dollari)}</div><div class="numero__nota">${numero(a.oggi.giudizi)} giudizi</div></div>
          <div class="numero"><div class="occhiello">7 giorni</div><div class="numero__cifra">${dollari(a.settimana.dollari)}</div><div class="numero__nota">${numero(a.settimana.giudizi)} giudizi</div></div>
          <div class="numero"><div class="occhiello">30 giorni</div><div class="numero__cifra">${dollari(a.mese.dollari)}</div><div class="numero__nota">${numero(a.mese.giudizi)} giudizi</div></div>
          <div class="numero"><div class="occhiello">Da sempre</div><div class="numero__cifra">${dollari(a.sempre.dollari)}</div><div class="numero__nota">${numero(a.sempre.riusati)} riusati gratis</div></div>
          <div class="numero"><div class="occhiello">Mille missioni</div><div class="numero__cifra">${dollari(perMille)}</div><div class="numero__nota">al costo medio di quelle giudicate</div></div>
        </div>
        <p class="sotto-riga" style="margin:10px 0 14px">
          Modello ${a.modello}: $${a.prezzi.entrata} per milione di gettoni in entrata, $${a.prezzi.uscita} in uscita.
          È il conto sui gettoni dichiarati da OpenAI: la fattura vera sta su platform.openai.com.
        </p>
        ${a.giorni.length
          ? html`<div class="tabella-giro"><table>
              <thead><tr><th>Giorno</th><th class="num">Giudizi pagati</th><th class="num">Di cui prove</th><th class="num">Riusati</th><th class="num">Spesa</th></tr></thead>
              <tbody>
                ${a.giorni.map(
                  (g) => html`<tr>
                    <td class="nowrap">${g.giorno}</td>
                    <td class="num">${numero(g.giudizi)}</td>
                    <td class="num">${numero(g.prove)}</td>
                    <td class="num">${numero(g.riusati)}</td>
                    <td class="num">${dollari(g.dollari)}</td>
                  </tr>`
                )}
              </tbody>
            </table></div>`
          : html`<p class="vuoto">Nessun giudizio ancora.</p>`}
      `
    );
  });
}

async function caricaMance(dove) {
  await caricaIn(dove, async () => {
    const { mance, totaleCents } = await chiama('adminListMance');

    metti(
      dove,
      html`
        <p>In tutto <b class="rosso">${euro(totaleCents)}</b> da ${quanti(mance.length, 'mancia', 'mance')}.</p>
        ${mance.length
          ? html`<div class="righe">
              ${mance.map(
                (m) => html`<div style="display:flex;justify-content:space-between;gap:14px">
                  <div>
                    da ${nome(m.userId, m.username)}
                    ${m.beneficiarioUsername ? html` per @${m.beneficiarioUsername}` : ''}
                    ${m.verificato ? html` <span class="pastiglia pastiglia--rossa">sostenitore</span>` : ''}
                    <div class="sotto-riga">${quando(m.createdAt)}</div>
                  </div>
                  <b class="rosso nowrap">${euro(m.amountCents)}</b>
                </div>`
              )}
            </div>`
          : ''}
      `
    );
  });
}

export async function mostraSoldi(contenuto) {
  let giorni = 30;

  metti(
    contenuto,
    html`
      ${testata('Soldi')}

      <div>
        <h2>Il conto</h2>
        <div class="schede" id="periodi">
          ${PERIODI.map(
            (g) => html`<button class="scheda ${g === giorni ? 'scelta' : ''}" data-fai="periodo" data-giorni="${g}">${nomePeriodo(g)}</button>`
          )}
        </div>
        <div id="guadagni"></div>
      </div>

      <div class="sezione">
        <h2>Prelievi da pagare</h2>
        <div id="prelievi"></div>
      </div>

      <div class="sezione">
        <h2>Mance</h2>
        <div id="mance"></div>
      </div>
    `
  );

  const guadagni = contenuto.querySelector('#guadagni');
  const prelievi = contenuto.querySelector('#prelievi');

  tasti(contenuto.querySelector('#periodi'), {
    periodo: async ({ giorni: scelti }) => {
      giorni = Number(scelti);
      contenuto.querySelectorAll('#periodi .scheda').forEach((tasto) => {
        tasto.classList.toggle('scelta', Number(tasto.dataset.giorni) === giorni);
      });
      await caricaGuadagni(guadagni, giorni);
    },
  });

  tasti(prelievi, {
    pagato: async ({ id, quanto }) => {
      // Nessuna macchina puo' sapere se quel bonifico e' stato fatto davvero: lo dice chi
      // l'ha fatto, e resta scritto.
      const risposta = await chiedi({
        titolo: 'Il bonifico è partito?',
        testo: `Confermi di aver mandato ${quanto}.`,
        tasto: 'Sì, è partito',
      });

      if (risposta) {
        await chiama('adminMarkPayoutPaid', { id });
        dillo('Segnato.');
        window.dispatchEvent(new Event('pannello:cambiato'));
        await caricaPrelievi(prelievi);
      }
    },
    nonRiuscito: async ({ id }) => {
      const risposta = await chiedi({
        titolo: 'Bonifico non riuscito?',
        testo: 'I soldi tornano nel portafoglio di chi li ha chiesti.',
        tasto: 'Rimetti i soldi',
        pericolo: true,
      });

      if (risposta) {
        await chiama('adminMarkPayoutPaid', { id, rimborsa: true });
        dillo('Soldi rimessi.');
        window.dispatchEvent(new Event('pannello:cambiato'));
        await caricaPrelievi(prelievi);
      }
    },
  });

  // Ognuno per conto suo: Stripe puo' metterci qualche secondo, e non deve tenere
  // ferma la lista dei bonifici.
  caricaPrelievi(prelievi);
  caricaGuadagni(guadagni, giorni);
  caricaMance(contenuto.querySelector('#mance'));
}
