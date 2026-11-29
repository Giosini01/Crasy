# CRASY — Analytics di prodotto (progetto, non ancora attivo)

Questo documento prepara la Fase 4: capire come si usa CRASY e cosa fa tornare la gente.
**Non c'e' ancora una riga di codice che raccolga dati nuovi**, ed e' voluto: va accesa
dopo che la 1.0.6 e' passata da Apple e dopo aver aggiornato informativa e dichiarazioni
privacy (vedi in fondo). Accenderla prima vorrebbe dire contraddire quello che abbiamo
appena dichiarato ad Apple in `conformita_apple.md`: nessun analytics.

---

## 1. Il principio: prima di tutto quello che il server sa gia'

Gran parte delle metriche chieste **non richiede nessun dato nuovo**: i fatti stanno gia'
nel database, scritti dal server o dalle regole. Contarli e' un lavoro di aggregazione,
non di raccolta.

| Metrica | Da dove viene, oggi | Serve un dato nuovo? |
|---|---|---|
| Registrazioni completate | Firebase Auth (`creationTime`) + `users/{uid}.onboardingCompleted` + `phoneVerified` | No |
| Onboarding completati | `users/{uid}.onboardingCompleted`, `createdAt` | No |
| Prima partecipazione | la prima `challenges/{id}/entries/{uid}` (e `gioco/{uid}/eventi`) | No |
| Challenge create | `challenges/{id}` (+ `autoriAnonimi`), `missioniProposte` | No |
| Challenge vinte | `winnerUserId`, `users/{uid}.totalWonCount` | No |
| Fiamme assegnate | `users/{uid}/votes/*`, `gioco/{uid}.contatori.fiammeDate` | No |
| Commenti pubblicati | `comments`, `gioco/{uid}.contatori.commenti` | No |
| Inviti generati | `codiciInvito/*`, `inviti/{uid}.invitati` | No |
| Inviti convertiti | `inviti/{uid}.valido`, `inviti/{uid}.validi` | No |
| **Prima challenge visualizzata** | nessuna traccia: aprire una schermata non scrive niente | **Si'** |
| **Ritorno dopo 1/7/30 giorni** | `lastSeenAt` c'e' ma e' un punto solo, sovrascritto | **Si'** |

Le gare si cancellano dopo 48 ore (`purgeOldChallenges`): per questo l'aggregazione va
fatta **ogni giorno**, prima che i dati spariscano, come gia' fa `classifiche.js` con le
classifiche della settimana.

## 2. I due dati nuovi, ridotti all'osso

### 2.1 Un giorno di attivita'

`attivita/{uid}/giorni/{AAAA-MM-GG}` — **un documento per persona per giorno in cui ha
aperto l'app**, senza niente dentro se non `{ il: serverTimestamp }`.

- Lo scrive il **server**, da una funzione chiamabile `sonoQui` che l'app chiama una volta
  al giorno all'apertura (o dal trigger di un fatto vero, se quel giorno ce n'e' uno).
- Il giorno lo decide il server, in Italia: l'orologio del telefono non conta.
- Nessun dispositivo, nessun indirizzo IP, nessuna posizione, nessun ID pubblicitario.

Da questo solo documento si calcolano DAU, WAU, MAU e la retention a 1, 7 e 30 giorni.

### 2.2 Il primo sguardo a una gara

`attivita/{uid}.primaGaraVistaIl` — un campo, scritto una volta sola dalla stessa
`sonoQui` quando l'app dice che la home ha mostrato almeno una gara. Serve all'imbuto
*registrazione → prima gara vista → prima partecipazione*. Niente elenco di cosa si e'
guardato.

## 3. L'aggregazione

Una funzione a orario, `contaLeMetriche`, ogni notte alle 03:00 (ora italiana), scrive
`metriche/{AAAA-MM-GG}` con **solo numeri**, nessun identificativo:

```
{
  giorno, registrazioni, onboardingFatti, telefoniVerificati,
  primeGareViste, primePartecipazioni,
  garaCreate, gareChiuse, vittorie, fiamme, commenti,
  invitiGenerati, invitiValidi,
  dau, wau, mau,
  coorte: { d1, d7, d30 }   // per la coorte iscritta 1, 7, 30 giorni prima
}
```

Le formule:

- **DAU** = documenti `attivita/*/giorni/{oggi}`; **WAU/MAU** = persone distinte con almeno
  un giorno negli ultimi 7/30 (una `collectionGroup('giorni')` per intervallo).
- **Retention Dn** = di chi si e' iscritto il giorno G, quanti hanno un giorno di attivita'
  in G+n. Si scrive nella riga del giorno G+n.
- **Conversione registrazione → partecipazione** = prime partecipazioni entro 7 giorni /
  registrazioni della coorte.
- **Viral coefficient (K)** = inviti validi nel periodo / persone attive nel periodo × tasso
  di conversione degli invitati in partecipanti. In pratica:
  `K = (invitiValidi / mau) × (invitati che partecipano entro 7 giorni / invitiValidi)`.
- **Conversione referral** = `invitiValidi / invitiAttribuiti` e, a valle,
  partecipazioni degli invitati / `invitiValidi`.

Il pannello mostra `metriche/*` in una sezione "Numeri", con grafici per giorno e per
settimana. Nessuna schermata dell'app legge queste raccolte; le regole le chiudono a
tutti i telefoni.

## 4. Privacy e conformita' — da fare prima di accendere

1. **Minimizzazione.** Solo i due dati del punto 2. Niente eventi di navigazione, niente
   tempi di permanenza, niente schermate viste oltre la prima gara.
2. **Conservazione.** `attivita/*/giorni/*` si cancella dopo **13 mesi** (una funzione di
   pulizia, come `purgeOldChallenges`); `metriche/*` resta, perche' non contiene persone.
   Alla cancellazione dell'account si cancella anche `attivita/{uid}`.
3. **Base giuridica.** Analisi interna di primo livello, senza terze parti: si puo'
   valutare il **legittimo interesse** (art. 6.1.f GDPR) con un bilanciamento scritto e il
   diritto di opposizione nelle impostazioni privacy. Va confermato con il legale; se si
   preferisce il consenso, la voce va nella schermata dei consensi **come facoltativa**.
4. **Informativa.** Una sezione nuova nella privacy (`legal_documents.dart`): cosa si
   conta, perche', per quanto, come opporsi. Cambia la versione dei testi, e quindi tutti
   riaccettano: va fatta insieme ad altre modifiche, non da sola.
5. **Apple — App Privacy.** Si aggiunge "Product Interaction" e "Other Usage Data",
   **collegati all'identita'**, finalita' *Analytics*, **non usati per tracking**. ATT non
   serve: nessun dato esce verso terzi. Aggiornare `conformita_apple.md` e il test
   `nessun_tracciamento_test.dart` (che oggi vieta i pacchetti di analytics: resta valido,
   perche' qui non si aggiunge nessun pacchetto).
6. **Google Play — Data safety.** Stessa dichiarazione: "App activity → App interactions",
   raccolta, non condivisa, finalita' Analytics.
7. **Nessun SDK nuovo.** Tutto sta su Firebase gia' in uso (Firestore e Cloud Functions);
   Google Analytics for Firebase **non** si usa, perche' porterebbe con se' identificativi
   e condivisioni che non servono.

## 5. Ordine dei lavori, quando sara' il momento

1. Testi legali e risposte App Privacy / Data safety pronti e approvati.
2. `sonoQui` + regole di `attivita` + pulizia a 13 mesi.
3. `contaLeMetriche` con le sue prove (`node --test`, come `classifiche_regole.js`).
4. La sezione "Numeri" nel pannello.
5. Pubblicazione insieme a una versione dell'app che chiama `sonoQui`.
