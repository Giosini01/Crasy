/// I testi legali di CRASY e i consensi che si chiedono all'ingresso.
///
/// ## Cosa sono questi testi, detto chiaro
///
/// **Sono firmati da CRASY con la sua partita IVA, e un avvocato li deve
/// ancora rivedere.** Sono scritti sui dati che CRASY raccoglie davvero — non
/// copiati da un'altra app — e coprono la struttura giusta: finalita', basi
/// giuridiche, tempi di conservazione, destinatari, diritti.
///
/// Quando arriva la revisione dell'avvocato si alza la versione, e siccome
/// **cambiare versione fa richiedere di nuovo il consenso a tutti** (vedi
/// [LegalTexts.version]), nessuno resta legato a un testo che nel frattempo e'
/// stato sostituito.
library;

/// Le cose che si spuntano prima di entrare.
///
/// **Non e' un unico "accetto tutto", ed e' il punto.** Il GDPR non ammette il
/// consenso in blocco quando i trattamenti sono diversi: chi accetta le regole
/// del servizio non sta accettando la pubblicita' personalizzata, e mettere le
/// due cose sotto la stessa spunta rende **invalide tutte e due**.
///
/// Le prime quattro sono obbligatorie e non sono tutte "consenso" in senso
/// tecnico: termini ed eta' sono condizioni del contratto, l'informativa
/// privacy si **prende visione** (non si consente), e l'uso dei contenuti e' la
/// licenza che serve a far funzionare il servizio. L'ultima e' consenso vero,
/// quindi facoltativa e revocabile in qualunque momento.
///
/// **Non c'e' piu' "Contenuti su misura", e non deve tornare.** Prometteva di
/// analizzare il comportamento per mostrare missioni e pubblicita' "piu' vicine
/// ai gusti": CRASY non ha pubblicita', non profila nessuno, e nessuna riga di
/// codice usava quella scelta. Era una frase falsa, e leggendola Apple ha
/// concluso che l'app traccia le persone senza chiedere il permesso di iOS
/// (linea guida 5.1.2(i), novembre 2026). Se un giorno arrivasse davvero un SDK
/// che traccia, prima servira' App Tracking Transparency: vedi
/// `conformita_apple.md`.
enum LegalConsent {
  terms(
    label: 'Termini e Condizioni',
    required: true,
    explanation:
        'Regolano l\'uso dell\'app. Tolleranza zero per contenuti offensivi, '
        'illegali, sessualmente espliciti o violenti, e per molestie, minacce '
        'e abusi: chi li pubblica viene rimosso. Puoi segnalare i contenuti e '
        'bloccare le persone.',
  ),

  privacy(
    label: 'Informativa Privacy',
    required: true,
    explanation:
        'Dichiari di aver letto come trattiamo i tuoi dati ai sensi del '
        'Regolamento UE 2016/679: account, partecipazione alle missioni, '
        'sicurezza della piattaforma e pagamento dei premi.',
  ),

  content(
    label: 'Uso di foto, video e testi',
    required: true,
    explanation:
        'Autorizzi CRASY a ospitare e mostrare dentro l\'app i contenuti che '
        'carichi. Restano tuoi. Per il controllo automatico, foto e video '
        'passano dai sistemi di Google, e il testo delle missioni dal sistema '
        'di intelligenza artificiale di OpenAI.',
  ),

  age(
    label: 'Ho almeno 18 anni',
    required: true,
    explanation:
        'Qui girano soldi veri. Dichiari di essere maggiorenne e che i dati '
        'che ci dai sono veri.',
  ),

  /// **Facoltativo.** Deve poter essere rifiutato senza perdere niente: un
  /// consenso che se non lo dai non entri non e' libero, quindi non e' valido.
  marketing(
    label: 'Comunicazioni commerciali',
    required: false,
    explanation:
        'Ricevere da CRASY novita\' e offerte su CRASY. I tuoi dati non vanno '
        'ad altre aziende. Puoi toglierlo quando vuoi dal tuo profilo.',
  );

  const LegalConsent({
    required this.label,
    required this.required,
    required this.explanation,
  });

  final String label;

  /// Se senza questa spunta non si entra.
  final bool required;

  /// La riga sotto l'etichetta: cosa stai accettando, in parole tue.
  final String explanation;

  /// Il documento che questa spunta apre, quando ce n'e' uno.
  LegalDocument? get document => switch (this) {
    LegalConsent.terms => LegalTexts.terms,
    LegalConsent.privacy => LegalTexts.privacy,
    LegalConsent.content => LegalTexts.contentLicense,
    _ => null,
  };

  static List<LegalConsent> get mandatory =>
      values.where((consent) => consent.required).toList();

  static List<LegalConsent> get optional =>
      values.where((consent) => !consent.required).toList();
}

/// Un documento da leggere per esteso.
class LegalDocument {
  const LegalDocument({required this.title, required this.body});

  final String title;

  /// Il testo, gia' a capo dove serve. Niente markup: si legge in un foglio
  /// che sale dal basso, non in una pagina web.
  final String body;
}

abstract final class LegalTexts {
  /// **La versione del pacchetto legale.**
  ///
  /// E' una stringa sola per tutti e tre i documenti, di proposito: se cambia
  /// anche solo una riga della privacy, cambia la versione, e l'app **richiede
  /// il consenso a tutti** prima di lasciarli rientrare. Tenere tre versioni
  /// separate sembra piu' preciso ma introduce il caso peggiore — qualcuno che
  /// resta legato a un testo che non esiste piu' perche' nessuno si e' ricordato
  /// di alzare il suo numero.
  ///
  /// **1.0: firmati e senza "bozza".** Passare da `0.2-bozza` a qui fa
  /// riaccettare i documenti a tutti al prossimo accesso: e' voluto, perche' da
  /// questa versione c'e' scritto chi e' il titolare.
  ///
  /// **1.1: i Termini dicono quello che il codice fa.** I rimborsi come li
  /// esegue il server, le contestazioni, il tetto di cento euro, le missioni
  /// pagate da CRASY, le mance e il segno Sostenitore, la revoca dall'app del
  /// permesso di usare il saldo, la sicurezza e la responsabilita'.
  ///
  /// **1.2: chi scrive una missione vietata non riavra' le spese.** Una
  /// missione tolta dopo una segnalazione rende il premio, ma le spese del
  /// pagamento restano a chi l'ha lanciata.
  ///
  /// **1.3: i costi detti chiaramente.** Un servizio fisso di cinque centesimi
  /// su ogni missione pagata con la carta, e un euro di spese a ogni prelievo.
  ///
  /// **1.4: le missioni si controllano prima di uscire.** Il testo passa da un
  /// elenco di parole vietate e da un sistema di intelligenza artificiale, e se
  /// serve da una persona. L'informativa dice chi fornisce quel sistema e cosa
  /// riceve, e i Termini non dicono piu' che le missioni non si guardano prima.
  ///
  /// **1.5: una missione da controllare si paga subito.** Resta in pausa finche' non la
  /// guarda una persona. Se non viene accettata, o se entro 48 ore non risponde nessuno,
  /// tornano i soldi tranne le commissioni di pagamento. E le commissioni non tornano
  /// nemmeno quando non partecipa nessuno.
  ///
  /// **1.6: tolleranza zero, e quello che CRASY non fa.** In testa ai Termini le
  /// regole della comunita'; al punto 9 come si segnala e si blocca, e l'impegno
  /// a guardare le segnalazioni entro 24 ore. Tolto il consenso sulla
  /// profilazione, che prometteva una cosa che non esiste. L'informativa dice che
  /// non si traccia nessuno, e nomina i dati che prima non nominava: telefono,
  /// rubrica, posizione, recapito delle notifiche, dati per i premi, segnalazioni
  /// e blocchi. **Da questa versione i Termini si accettano prima di creare
  /// l'account**, e chi ha gia' un account non entra senza: vedi `AuthPage` e
  /// `sessionLandingRouteProvider`.
  ///
  /// **1.7: le spese di prelievo le paga chi preleva, tutte.** Non piu' un euro
  /// fisso: i costi che Stripe chiede per il bonifico — una quota al primo
  /// prelievo del mese, e una piccola a ogni prelievo — mostrati nell'app prima
  /// di confermare. Le cifre non stanno nei Termini, che dicono la regola: stanno
  /// nell'app, e le manda il server (`functions/tariffe.js`).
  static const String version = '1.7';

  /// Chi risponde di questi dati. **Solo la partita IVA, senza ragione
  /// sociale**: e' cosi' che CRASY si firma ovunque, app e sito. Il contatto e'
  /// la casella che legge davvero qualcuno.
  static const String controller =
      'Titolare del trattamento: CRASY, P.IVA 03259440646\n'
      'Contatto per la privacy: info@crasyapp.com';

  static const terms = LegalDocument(
    title: 'Termini e Condizioni',
    body: '''
REGOLE DELLA COMUNITA': TOLLERANZA ZERO
Su CRASY non c'e' nessuna tolleranza per i contenuti offensivi, illegali,
sessualmente espliciti o violenti, ne' per chi molesta o abusa degli altri.
Accettando queste condizioni ti impegni a non pubblicare, in foto, video,
missioni, commenti, didascalie, nomi utente o descrizioni del profilo:
- contenuti offensivi, diffamatori, discriminatori o che incitano all'odio;
- contenuti illegali, o che mostrano o chiedono di commettere un reato;
- nudita' e contenuti sessualmente espliciti;
- violenza, crudelta' su persone o animali, autolesionismo;
- qualunque contenuto sessuale o di sfruttamento che riguardi dei minori.
E' vietato molestare, minacciare, discriminare, perseguitare, ricattare o
bullizzare gli altri utenti, e qualunque altro comportamento abusivo.
E' vietato l'uso improprio della piattaforma: spam, frodi e truffe, account falsi
o multipli, voti falsati o comprati, segnalazioni false o fatte in massa,
tentativi di aggirare i controlli o di accedere ai dati degli altri.
Chi viola queste regole si vede rimuovere i contenuti, anche subito e senza
preavviso, e il suo account puo' essere sospeso o eliminato, anche per sempre.
Ogni utente puo' segnalare i contenuti e bloccare le altre persone (punto 9), e le
segnalazioni le guarda una persona del team entro 24 ore.

1. COS'E' CRASY
CRASY e' un'applicazione in cui una persona lancia una missione mettendo in
palio del denaro e altre persone vi partecipano con una foto o un video. Alla
scadenza il premio va all'opera che ha ricevuto piu' apprezzamenti dagli altri
utenti. Non e' un gioco
di sorte e non e' una scommessa: l'esito dipende dal valore riconosciuto
all'opera, non dal caso, e non si paga nulla per partecipare.

2. CHI PUO' ISCRIVERSI
Solo chi ha compiuto 18 anni. Un account per persona, con dati veri. Un account
puo' essere sospeso o chiuso se i dati sono falsi, se si creano piu' account per
la stessa persona o se si violano queste regole.

3. PARTECIPARE
La partecipazione e' gratuita. Chi lancia una missione non puo' parteciparvi.
Ogni giorno si puo' partecipare a un numero limitato di missioni e si dispone
di un numero limitato di fiamme per missione: i limiti sono indicati nell'app e
possono cambiare. Le regole delle missioni sono riassunte nel Regolamento delle
missioni, che si legge nell'app.
E' vietato partecipare con contenuti non propri, con contenuti che ritraggono
altre persone senza il loro consenso, con contenuti illegali, violenti, sessuali,
diffamatori o che mettano in pericolo chi li realizza.

4. IL PREMIO
Chi lancia la missione mette in palio una somma e la paga tramite Stripe,
l'istituto di pagamento di cui CRASY si serve. Fino alla chiusura della
missione la somma resta sul conto di pagamento di CRASY presso Stripe. Alla
scadenza il premio va alla partecipazione che ha ricevuto piu' fiamme dagli
altri utenti; a parita' di fiamme vince chi ha inviato per primo. Il premio di
una missione va da 1 a 100 euro.

CRASY puo' lanciare missioni con un premio pagato da se': compaiono come
lanciate da @crasy, seguono le stesse regole delle altre, e non possono
parteciparvi le persone che le finanziano.

CRASY riceve il premio in nome e per conto di chi lo ha messo in palio, al
solo scopo di consegnarlo al vincitore. Quelle somme non sono ricavi di CRASY e
restano di chi le ha versate fino al momento in cui vengono trasferite al
vincitore. Il corrispettivo di CRASY e' unicamente la percentuale trattenuta
sul premio e un servizio fisso di 0,05 euro per ogni missione pagata con la
carta, indicati nell'app prima del pagamento; il resto va al vincitore. Chi
lancia la missione paga inoltre le spese del pagamento, indicate nello stesso
riepilogo.

Le somme ricevute dal vincitore sono corrispettivi per un'opera: possono avere
rilevanza fiscale per chi le riceve, ed e' responsabilita' del percettore
dichiararle secondo la normativa applicabile.

5. IL CONTO PER RICEVERE I PREMI
Per partecipare alle missioni con un premio in denaro serve un conto di
pagamento a proprio nome presso Stripe (servizio Stripe Connect). Si apre una
volta, fornendo i dati richiesti dalla legge per chi riceve denaro: identita',
IBAN e, quando Stripe lo richiede, un documento d'identita'. Il
conto e' intestato a chi lo apre ed e' regolato dalle condizioni di Stripe, che
si accettano aprendolo.

Di regola CRASY non custodisce le somme vinte. Alla chiusura della missione il
premio, al
netto della percentuale di CRASY, viene trasferito sul conto Stripe del
vincitore. Da li' il vincitore puo' trasferirlo sul proprio conto bancario a
partire dall'importo minimo indicato nell'app. Ogni prelievo ha delle spese,
che si trattengono dalla somma prelevata e sono indicate nell'app prima di
confermare la richiesta, insieme a quanto arriva in banca. Sono i costi che
Stripe addebita per mandare i soldi sul conto bancario, e li paga per intero chi
preleva: una quota fissa per ogni mese in cui si preleva, addebitata al primo
prelievo del mese, piu' una piccola quota fissa e una percentuale su ogni
prelievo. Le somme possono diventare disponibili alcuni giorni dopo
la vittoria, secondo i tempi di Stripe.

Se il trasferimento non e' possibile, per esempio perche' il conto non e'
ancora stato aperto, la somma resta presso CRASY alle condizioni del punto 4
finche' il trasferimento diventa possibile, oppure viene versata al vincitore
con bonifico sul conto bancario da lui indicato.

6. USARE I PREMI PER LANCIARE UNA MISSIONE
Chi ne da' espresso consenso nell'app autorizza CRASY ad addebitare sul proprio
conto Stripe l'importo del premio di una missione che sceglie di pagare con il
proprio saldo: solo nel momento in cui lo sceglie, e solo per quella missione.
Il consenso si puo' revocare in qualunque momento dal portafoglio dell'app o
scrivendo a info@crasyapp.com; la revoca vale da subito e non riguarda le
missioni gia' pagate.

7. QUANDO IL PREMIO TORNA INDIETRO
Torna a chi lo aveva messo quello che ha pagato, tranne le commissioni di
pagamento trattenute da Stripe, che non si recuperano, se alla missione non
partecipa nessuno o nessuna partecipazione e' valida, e se una sfida a una persona
viene rifiutata o non viene portata a termine. Se e' stata pagata con il saldo,
torna tutto sul saldo.

Torna il premio, senza le spese del pagamento gia' sostenute, se chi ha
lanciato la missione la cancella prima che qualcuno vi partecipi; se, dove le
regole glielo consentono, dichiara che la partecipazione non vale; e se CRASY
rimuove la missione perche' viola queste condizioni (punto 8). Una missione non
si puo' cancellare dal momento in cui qualcuno vi ha partecipato.

Una missione che deve guardare una persona del team (punto 9) si paga quando la si
lancia, e resta in pausa fino alla decisione. Se non viene accettata, o se entro 48
ore dal pagamento non riceve risposta, non viene pubblicata e a chi l'ha lanciata
torna quello che ha pagato, tranne le commissioni di pagamento trattenute da Stripe,
che non si recuperano. Se e' stata pagata con il saldo, torna tutto sul saldo.

I rimborsi vengono disposti subito ma l'accredito sulla carta dipende dalla
banca di chi lo riceve, e richiede di norma alcuni giorni lavorativi.

Se chi ha pagato un premio lo contesta presso la propria banca, il premio resta
sospeso e non viene consegnato finche' la contestazione non e' decisa. Se la
banca da' ragione a chi ha pagato, quel premio non puo' essere consegnato.

8. LE MISSIONI VIETATE E LA SICUREZZA
Non si possono lanciare ne' eseguire missioni che chiedano, anche in modo
indiretto, scherzoso o mascherato, di: farsi del male o mettere a rischio la
propria vita o salute (per esempio autolesionismo, digiuni, alcol o sostanze,
prove di resistenza, altezze, acqua, fuoco, veicoli, armi, binari o strade);
mettere in pericolo, danneggiare o molestare altre persone o animali;
commettere reati o violare norme di sicurezza; riprendere persone che non hanno
acconsentito o minori; produrre contenuti sessuali.
Nessuna missione obbliga a fare qualcosa. Se una missione sembra pericolosa non
va eseguita, e va segnalata dall'app. Nessun premio vale un rischio per la
salute. Una partecipazione che mostra un comportamento pericoloso viene rimossa
e non puo' vincere, anche se ha ricevuto piu' fiamme.
CRASY puo' rimuovere in qualunque momento una missione o una partecipazione
vietata, restituendo il premio a chi l'ha messo senza le spese del pagamento,
sospendere o chiudere l'account e, nei casi gravi, segnalare i fatti alle
autorita'.
Se tu o qualcun altro siete in pericolo, chiama il 112. Se stai pensando di
farti del male puoi parlarne con qualcuno: Telefono Amico, 02 2327 2327.

9. MODERAZIONE
CRASY puo' rimuovere contenuti e sospendere account che violano queste regole,
anche senza preavviso quando il contenuto e' gravemente lesivo. Le foto e i
video possono essere controllati anche in automatico, e le partecipazioni oltre
il limite giornaliero vengono escluse in automatico. Chi si vede togliere una
foto riceve un avviso con il motivo e con l'indicazione se la decisione e'
automatica, e dall'avviso puo' chiedere che la riguardi una persona del team.
Si puo' contestare qualunque rimozione anche scrivendo a info@crasyapp.com.
Ogni foto, video, commento, missione e profilo si puo' segnalare dal menu accanto
al contenuto, scegliendo un motivo. Le segnalazioni le guarda una persona del
team entro 24 ore: se il contenuto viola queste regole viene rimosso, e chi l'ha
pubblicato viene sospeso o espulso. Chi viene segnalato non sa mai chi lo ha
segnalato: il nome lo vedono solo le persone del team che moderano.
Ogni persona si puo' bloccare dal suo profilo o dal menu accanto ai suoi
contenuti. Da quel momento i suoi contenuti spariscono dalla vista di chi blocca,
e fra i due non sono piu' possibili commenti, fiamme, richieste di amicizia,
sfide e notifiche. Il blocco viene comunicato al team di CRASY, non alla persona
bloccata, e si toglie dalle impostazioni del profilo.
Il testo di ogni missione viene controllato prima di uscire, in automatico e
anche con un sistema di intelligenza artificiale. Una missione che contiene
parole vietate viene fermata subito, in automatico, e si puo' riscrivere. Se il
controllo automatico non basta la guarda una persona del team: finche' non ha
deciso, la missione non esce, per un massimo di 48 ore; se ha un premio si paga
quando la si lancia (punto 7). Il rifiuto dopo questo controllo lo decide sempre una
persona; chi ha proposto la missione riceve il motivo e puo' contestarlo scrivendo a
info@crasyapp.com. Se passano 48 ore senza risposta la missione non viene caricata.

10. RESPONSABILITA'
10.1 CRASY offre un servizio di memorizzazione e pubblicazione di contenuti
caricati dagli utenti (missioni, foto, video): non li crea e non li commissiona.
Il controllo delle missioni del punto 9 serve a fermare quello che e' vietato:
non garantisce che una missione sia sicura o lecita, e non la rende un'iniziativa
di CRASY. Foto e video non vengono guardati uno per uno da una persona prima della
pubblicazione. Ai sensi del Regolamento (UE) 2022/2065 (Digital Services Act),
CRASY non risponde di questi contenuti finche' non ne ha effettiva conoscenza, e
quando ne viene a conoscenza li rimuove senza ritardo.
10.2 Chi lancia una missione ne e' l'unico autore e l'unico responsabile, per il
contenuto e per le conseguenze. Garantisce che la missione e' lecita e
realizzabile senza rischi per la salute e la sicurezza di chiunque.
10.3 Chi partecipa sceglie liberamente se e come farlo, ed e' l'unico
responsabile di come realizza il proprio contenuto: luoghi, mezzi, persone
coinvolte e rischi che si assume. CRASY non e' presente quando un contenuto
viene realizzato, non da' istruzioni su come realizzarlo e non e' datore di
lavoro ne' committente di nessuno.
10.4 Chi lancia una missione vietata o partecipa violando queste condizioni si
impegna a tenere indenne CRASY da ogni richiesta, danno, sanzione o spesa,
comprese le spese legali, che derivi da quella violazione.
10.5 CRASY non risponde dei danni causati da condotte imprudenti, pericolose o
illecite degli utenti, ne' dei rapporti fra utenti.
10.6 Nulla in queste condizioni esclude o limita la responsabilita' di CRASY
per dolo o colpa grave, per morte o danni alla persona causati da un suo fatto
o da una sua omissione, ne' quella che la legge non consente di escludere verso
i consumatori.

11. LE MANCE
Dal sito di CRASY si puo' lasciare una mancia volontaria, da 1 a 500 euro, con
un pagamento singolo tramite Stripe. Da 10 euro in su, il nome utente indicato
riceve il segno "Sostenitore": un segno accanto al nome che ringrazia chi
sostiene CRASY, non indica alcuna verifica dell'identita' e non da' vantaggi
nelle missioni. Le mance non sono rimborsabili, salvo i casi previsti dalla
legge.

12. CHIUDERE L'ACCOUNT
Si puo' chiudere il proprio account in qualunque momento. Le somme gia'
maturate restano dovute: quelle sul conto Stripe restano del titolare del
conto, e vanno trasferite sul proprio conto bancario prima della chiusura. I
contenuti gia' pubblicati vengono rimossi secondo quanto indicato
nell'informativa privacy.

13. MODIFICHE
Queste condizioni possono cambiare. Le modifiche rilevanti vengono comunicate e
richiedono una nuova accettazione prima di continuare a usare l'app.

14. LEGGE E FORO
Si applica la legge italiana. Per i consumatori resta ferma la competenza del
giudice del luogo di residenza o domicilio.

15. CHI SIAMO
CRASY, P.IVA 03259440646. Per qualunque domanda: info@crasyapp.com.
''',
  );

  static const privacy = LegalDocument(
    title: 'Informativa Privacy',
    body:
        '''
TITOLARE DEL TRATTAMENTO
$controller

QUALI DATI TRATTIAMO
- Dati di account: indirizzo email, numero di telefono verificato, password
  (custodita in forma cifrata da Firebase Authentication), nome utente, data di
  nascita.
- Dati di profilo, se li inserisci: una riga di descrizione, la citta', la foto
  profilo.
- Contenuti che carichi: foto e video mandati alle missioni, con la loro data,
  commenti, didascalie e testi delle missioni.
- Attivita' nell'app: missioni lanciate o proposte, con l'esito del loro
  controllo, partecipazioni, fiamme date, amicizie, notifiche.
- Segnalazioni e blocchi: chi ha segnalato o bloccato chi, e per quale motivo.
- Posizione, solo se ci dai il permesso: una zona approssimata per proporti le
  missioni vicine, mai la posizione esatta e mai uno storico degli spostamenti.
- Rubrica, solo se ci dai il permesso: i numeri dei tuoi contatti arrivano al
  server solo per il tempo di cercare chi e' gia' iscritto, e non vengono
  conservati. Dei nomi non leggiamo niente.
- Dati di pagamento: gestiti dal fornitore del servizio di pagamento. CRASY non
  conserva i numeri delle carte.
- Dati per ricevere i premi, solo se li inserisci: nome, data di nascita, codice
  fiscale, IBAN.
- Dati tecnici: il recapito del dispositivo per mandarti le notifiche, i registri
  di accesso e di errore necessari a far funzionare e proteggere il servizio.
- Accettazione dei documenti: quale versione hai accettato, e quando.

Non chiediamo e non vogliamo categorie particolari di dati (articolo 9 GDPR):
salute, convinzioni religiose, opinioni politiche, orientamento sessuale, dati
biometrici. Non caricare contenuti che li rivelino.

PERCHE' LI TRATTIAMO, E CON QUALE BASE GIURIDICA
- Creare e gestire il tuo account, farti partecipare alle missioni, pagarti i
  premi: esecuzione del contratto (art. 6.1.b).
- Verificare che tu sia maggiorenne: obbligo di legge e tutela dei minori
  (art. 6.1.c e 6.1.f).
- Sicurezza, prevenzione di frodi e di account multipli, moderazione dei
  contenuti: legittimo interesse a un servizio onesto (art. 6.1.f).
- Obblighi fiscali e contabili sui pagamenti: obbligo di legge (art. 6.1.c).
- Comunicazioni commerciali di CRASY su CRASY: consenso (art. 6.1.a),
  facoltativo e revocabile in qualunque momento senza perdere l'accesso al
  servizio.

NESSUN TRACCIAMENTO E NESSUNA PUBBLICITA'
CRASY non mostra pubblicita', non contiene strumenti di pubblicita' o di
statistica di altre aziende e non legge l'identificativo pubblicitario del tuo
telefono. Non colleghiamo i tuoi dati a quelli di altre app o siti per mostrarti
pubblicita' o misurarla, e non li condividiamo con intermediari di dati (data
broker). Non costruiamo profili su di te. Stripe, per i pagamenti, usa alcuni dati
del dispositivo per prevenire le frodi e migliorare il proprio servizio, e dichiara
di non usarli per la pubblicita'.

CHI PUO' VEDERE COSA
Il tuo nome utente, la foto profilo, i contenuti che mandi alle missioni e i
premi che vinci sono visibili agli altri iscritti. L'indirizzo email e la data
di nascita non sono mai visibili ad altri utenti.
Chi segnala o blocca una persona non viene indicato a quella persona: lo sanno
solo le persone del team che moderano, che lo vedono per giudicare la segnalazione
e per riconoscere chi abusa delle segnalazioni.

A CHI COMUNICHIAMO I DATI
A fornitori che trattano i dati per nostro conto, nominati responsabili ai sensi
dell'art. 28 GDPR: Google (Firebase: autenticazione, database, archiviazione
file, hosting; Cloud Vision e Video Intelligence per il controllo automatico di
foto e video), Stripe, il fornitore dei pagamenti, e OpenAI (Stati Uniti), il
fornitore del sistema di intelligenza artificiale che valuta il testo delle
missioni prima che escano: riceve solo il testo della missione, senza il nome,
l'email o altri identificativi di chi l'ha scritta. Per le email di servizio ci
serviamo di un fornitore di posta elettronica. Alcuni di questi possono trattare
dati fuori dallo Spazio economico europeo: in quel caso il trasferimento avviene
sulla base delle clausole contrattuali tipo approvate dalla Commissione europea.
Non vendiamo i tuoi dati a nessuno.

PER QUANTO TEMPO LI TENIAMO
- Account e profilo: finche' l'account esiste.
- Foto e video delle missioni: le partecipazioni che non hanno vinto vengono
  cancellate poco dopo la chiusura della missione. La foto vincitrice resta come
  trofeo nel profilo di chi ha vinto e di chi ha commissionato la missione.
- Missioni proposte e l'esito del loro controllo: sei mesi.
- Segnalazioni, blocchi e provvedimenti: per il tempo necessario a gestire le
  contestazioni e a riconoscere gli abusi ripetuti.
- Registro delle accettazioni dei documenti: per il tempo necessario a dimostrarle.
- Dati di pagamento e documenti contabili: per il tempo imposto dalla legge
  fiscale.
- Registri tecnici di sicurezza: per il tempo necessario a individuare abusi.
Chiudendo l'account i dati vengono cancellati, salvo quelli che siamo obbligati
a conservare per legge.

I TUOI DIRITTI
Puoi chiedere in qualunque momento di accedere ai tuoi dati, correggerli,
cancellarli, limitarne il trattamento, riceverli in formato leggibile
(portabilita') e opporti a trattamenti fondati sul legittimo interesse. Puoi
revocare i consensi facoltativi dal tuo profilo, con la stessa facilita' con cui
li hai dati.
Se ritieni che i tuoi dati siano trattati in modo scorretto puoi rivolgerti al
Garante per la protezione dei dati personali (www.garanteprivacy.it) o
all'autorita' giudiziaria.

DECISIONI AUTOMATIZZATE
Il vincitore di una missione e' determinato dal conteggio delle preferenze
espresse dagli altri utenti, non da un programma che valuta i tuoi dati
personali. Non analizziamo il tuo comportamento per decidere l'esito di una
missione.
Le foto e i video che mandi, e la tua foto profilo, possono essere controllati in
automatico per trovare contenuti vietati. Se una tua foto viene tolta cosi',
l'avviso te lo dice, e puoi chiedere che la riguardi una persona del team. Anche
commenti, didascalie, nomi utente e descrizioni passano da un elenco di parole
vietate.
Il testo delle missioni viene controllato prima di uscire: da un elenco di parole
vietate e da un sistema di intelligenza artificiale, che gli assegna un voto di
sicurezza. Se il voto e' alto la missione esce da sola. Se non lo e' la guarda una
persona del team, ed e' lei a decidere: il sistema da solo non rifiuta nessuna
missione. Le parole vietate invece la fermano subito, in automatico: puoi
riscriverla, o chiedere che la riguardi una persona scrivendo a info@crasyapp.com.
''',
  );

  static const contentLicense = LegalDocument(
    title: 'Uso di foto, video e testi',
    body: '''
I CONTENUTI RESTANO TUOI
Le foto, i video e i testi che carichi restano tuoi. Non ne acquistiamo la proprieta' e
non li vendiamo.

COSA CI AUTORIZZI A FARE
Ci autorizzi a conservarli, mostrarli e renderli visibili agli altri iscritti
dentro CRASY, per il tempo necessario a far funzionare la missione a cui li hai
mandati e le funzioni collegate — la classifica, il profilo, i trofei. E'
un'autorizzazione gratuita, non esclusiva e limitata a questo scopo.

CHI HA COMMISSIONATO LA MISSIONE
Se la tua opera vince, resta visibile anche nel profilo di chi ha lanciato la
missione, indicata come opera commissionata da lui e realizzata da te. E' la
sostanza di quello che e' successo: qualcuno ha chiesto un'opera, tu l'hai fatta
e sei stato pagato.

IL CONTROLLO AUTOMATICO
Per fermare i contenuti vietati, foto e video passano dai sistemi di Google (Cloud
Vision e Video Intelligence), e il testo delle missioni dal sistema di intelligenza
artificiale di OpenAI, che riceve solo quel testo, senza il tuo nome o altri
identificativi. Accettando ci autorizzi a mandarglieli per questo scopo e per
nessun altro. Trovi i dettagli nell'informativa privacy.

FUORI DA CRASY
Non usiamo i tuoi contenuti in pubblicita' o su altri canali senza chiedertelo
prima con un consenso specifico.

COSA GARANTISCI TU
Che il contenuto e' opera tua, che hai il diritto di caricarlo, e che le persone
eventualmente riconoscibili hanno acconsentito a comparirvi. Rispondi tu se non
e' cosi'.

QUANDO SPARISCONO
Puoi chiedere in qualunque momento la rimozione di un tuo contenuto. Le
partecipazioni che non hanno vinto vengono cancellate poco dopo la fine della
missione; la foto vincitrice resta come trofeo finche' non ne chiedi la
rimozione o chiudi l'account.
''',
  );

  /// **Il regolamento delle missioni, da leggere dentro l'app.**
  ///
  /// Lo chiede Apple a chi fa gare con dei premi: le regole ufficiali devono
  /// stare nell'app e dire chiaramente che Apple non e' sponsor e non c'entra
  /// (linea guida 5.3.2). Google chiede lo stesso.
  ///
  /// **Non e' un documento in piu' da accettare.** Racconta in ordine le regole
  /// che l'app applica gia' — chi partecipa, come si vince, dove va il premio —
  /// e per tutto il resto rimanda ai Termini. Per questo non sta nel pacchetto
  /// di [version]: cambiarlo non chiede di nuovo il consenso a nessuno.
  /// Quello che dice deve restare vero rispetto al codice: chi cambia una
  /// regola delle gare cambia anche questa pagina.
  static const regolamento = LegalDocument(
    title: 'Regolamento delle missioni',
    body: '''
1. CHI ORGANIZZA
Le missioni si svolgono su CRASY, che ne stabilisce le regole, raccoglie le
partecipazioni, conta i voti e consegna i premi.
Organizzatore: CRASY, P.IVA 03259440646 — info@crasyapp.com.

2. APPLE E GOOGLE NON C'ENTRANO
Apple Inc. e Google LLC non sono sponsor delle missioni e non sono coinvolte in
alcun modo nella loro organizzazione, nella scelta dei vincitori o nella
consegna dei premi. Per qualunque domanda sulle missioni ci si rivolge a CRASY.

3. CHI PUO' PARTECIPARE
Chi ha compiuto 18 anni e ha un account CRASY. Partecipare e' gratuito: non si
paga nulla per entrare in una missione. Chi lancia una missione non puo'
parteciparvi. Ogni giorno si partecipa al massimo a 5 missioni (la sfida del
giorno e le sfide a una persona non contano): quelle in piu' vengono escluse in
automatico. A ogni missione si partecipa una volta sola.

4. COME SI PARTECIPA
Si manda una foto o un video entro la scadenza, seguendo la consegna della
missione. Il contenuto dev'essere proprio e rispettare i Termini e Condizioni
(punto 3). Finche' la missione e' aperta si puo' ritirare la propria
partecipazione.

5. COME SI VINCE
Per ogni missione ognuno ha un numero limitato di fiamme da dare alle foto
degli altri; alla propria non si puo' dare. Alla scadenza vince la
partecipazione con piu' fiamme; a parita' di fiamme vince chi l'ha inviata per
prima. Non c'e' nessuna estrazione e nessun elemento di sorte.
Casi particolari:
- se partecipa una sola persona, chi ha lanciato la missione ha 48 ore per dire
  se la foto vale; se non risponde, vince chi ha partecipato;
- nelle missioni fra amici il vincitore lo sceglie chi le ha lanciate, entro 48
  ore; se non sceglie, decidono le fiamme;
- nelle sfide a una persona, chi le ha lanciate ha 24 ore per dire se la foto
  vale; se non risponde e la sfida ha un premio, il premio va a chi l'ha
  portata a termine.
Una partecipazione tolta dalla moderazione non puo' vincere.

6. IL PREMIO
Il premio lo mette chi lancia la missione, e lo paga prima che la missione
parta; va da 1 a 100 euro. Alcune missioni le lancia CRASY con un premio pagato
da se': compaiono come lanciate da @crasy, seguono le stesse regole, e non
possono parteciparvi le persone che le finanziano. Al vincitore va il premio
meno la percentuale di CRASY, indicata nell'app prima del pagamento. Il premio arriva sul conto di pagamento a nome
del vincitore presso Stripe (Termini e Condizioni, punto 5); da li' si
trasferisce sul proprio conto bancario a partire dall'importo minimo indicato
nell'app. Le spese del prelievo sono i costi di Stripe, le paga chi preleva e
sono indicate nell'app prima di confermare. Se nessuno partecipa, a chi l'aveva messo torna quello che ha pagato, tranne le commissioni di pagamento;
per gli altri rimborsi e per le contestazioni valgono i Termini e Condizioni,
punto 7.

7. MODERAZIONE
Le foto possono essere controllate in automatico e segnalate dagli altri
utenti: le segnalazioni le guarda una persona del team entro 24 ore. Chi si vede
togliere una foto riceve un avviso con il motivo e puo' chiedere che la riguardi
una persona del team.
Il testo di ogni missione viene controllato prima di uscire, in automatico e con
un sistema di intelligenza artificiale. Se non basta la guarda una persona del
team: finche' non ha deciso la missione resta in pausa, per un massimo di 48 ore.
Se ha un premio si paga quando la si lancia; se non viene accettata, i soldi tornano
tranne le commissioni di pagamento (Termini e Condizioni, punto 7).

8. IL RESTO
Per tutto quello che non e' scritto qui valgono i Termini e Condizioni.
''',
  );
}
