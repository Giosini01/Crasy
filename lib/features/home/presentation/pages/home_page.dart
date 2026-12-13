import 'package:crasy/core/constants/app_routes.dart';
import 'package:crasy/core/theme/app_palette.dart';
import 'package:crasy/core/theme/app_spacing.dart';
import 'package:crasy/core/theme/seasons/season_skin.dart';
import 'package:crasy/core/widgets/count_dot.dart';
import 'package:crasy/features/challenges/presentation/pages/challenges_page.dart';
import 'package:crasy/features/challenges/presentation/pages/winners_page.dart';
import 'package:crasy/features/challenges/presentation/providers/challenge_providers.dart';
import 'package:crasy/features/challenges/presentation/widgets/invii_in_corso.dart';
import 'package:crasy/features/friends/presentation/pages/friends_activity_page.dart';
import 'package:crasy/features/friends/presentation/providers/friends_providers.dart';
import 'package:crasy/features/profile/presentation/pages/profile_page.dart';
import 'package:crasy/features/search/presentation/pages/search_page.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// L'impalcatura con le schede.
///
/// Cinque, e ognuna risponde a una domanda diversa: **cosa c'e' in palio**,
/// **chi conosco**, **dov'e' quella cosa che cerco**, **chi ha vinto**, **come
/// stanno andando le mie**. Creare una challenge sta nell'intestazione della
/// home, perche' e' una cosa che si fa una volta ogni tanto.
///
/// Non c'e' un feed di tutti, e non e' una mancanza: le foto degli altri stanno
/// dentro la loro challenge, che e' il posto in cui hanno un senso — li' si
/// confrontano fra loro e li' si vota. Le proprie stanno nel profilo, e da li'
/// si torna alla gara con un tocco.
///
/// ## Si cambia scheda anche col dito
///
/// Le schede stanno **una accanto all'altra**, e si passa da una all'altra
/// scorrendo, non solo toccando l'icona in fondo. E' il gesto che tutti fanno
/// gia' su tutte le app che usano, e vale piu' di quanto sembri qui dentro:
/// con il telefono in una mano sola il pollice arriva al bordo dello schermo
/// molto meglio che a un'icona in fondo a sinistra.
///
/// L'indirizzo resta la verita': scorrendo si cambia la rotta, e toccando
/// l'icona la pagina scivola fino a li'. Chi arriva da un link atterra sulla
/// scheda giusta senza animazione, che e' quello che ci si aspetta da un
/// indirizzo aperto da fuori.
class HomePage extends StatefulWidget {
  const HomePage({required this.location, super.key});

  final String location;

  static const tabs = <HomeTab>[
    HomeTab(
      route: AppRoutes.challenges,
      label: 'Challenge',
      icon: Icons.local_fire_department_outlined,
      activeIcon: Icons.local_fire_department,
      page: ChallengesPage(),
    ),
    // **Party, non "amici".** Qui dietro non c'e' una rubrica — quella era gia'
    // stata in questa barra come elenco di nomi, e da li' era uscita: un
    // indirizzario non merita un quinto dello spazio che il pollice raggiunge.
    // Quello che c'e' adesso cambia ogni giorno — le sfide che ti hanno
    // lanciato, le missioni del gruppo, le foto con cui sono in gara — ed e'
    // una ragione per riaprire l'app.
    //
    // "Amici" prometteva l'elenco e faceva trovare altro. **Party dice cosa
    // succede li' dentro**, ed e' gia' la parola che l'app usa per le missioni
    // private: una parola sola per una cosa sola.
    HomeTab(
      route: AppRoutes.friendsActivity,
      label: 'Party',
      icon: Icons.people_outline_rounded,
      activeIcon: Icons.people_rounded,
      page: FriendsActivityPage(),
    ),
    // La lente sta in mezzo, dove sta su tutte le app che la gente usa gia': e'
    // il posto in cui il pollice la cerca senza guardare.
    HomeTab(
      route: AppRoutes.search,
      label: 'Cerca',
      icon: Icons.search_rounded,
      activeIcon: Icons.search_rounded,
      page: SearchPage(),
    ),
    HomeTab(
      route: AppRoutes.winners,
      // **Non piu' "Vincitori".** Li' dentro adesso ci sono tre cose e solo
      // una e' fatta di vincitori: chi sta vincendo, chi sta facendo giocare, e
      // cos'e' appena successo. "In tendenza" e' l'unica parola che le tiene
      // tutte e tre, e dice anche la cosa giusta — quella scheda racconta
      // **adesso**, non la storia dell'app.
      label: 'Tendenza',
      icon: Icons.emoji_events_outlined,
      activeIcon: Icons.emoji_events,
      page: WinnersPage(),
    ),
    HomeTab(
      route: AppRoutes.profile,
      label: 'Profilo',
      icon: Icons.person_outline_rounded,
      activeIcon: Icons.person_rounded,
      page: ProfilePage(),
    ),
  ];

  static int indexOf(String location) {
    final index = tabs.indexWhere((tab) => tab.route == location);

    return index >= 0 ? index : 0;
  }

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  /// Quanto ci mette la pagina a scivolare quando si tocca un'icona.
  ///
  /// Poco: e' un cambio di vista, non l'apertura di una pagina nuova, e
  /// un'animazione lunga qui si fa notare venti volte al giorno.
  static const _slide = Duration(milliseconds: 220);

  late int _index = HomePage.indexOf(widget.location);
  late final PageController _controller = PageController(initialPage: _index);

  @override
  void didUpdateWidget(HomePage oldWidget) {
    super.didUpdateWidget(oldWidget);

    final next = HomePage.indexOf(widget.location);

    if (next == _index) {
      return;
    }

    setState(() => _index = next);

    // `hasClients` non e' una precauzione inutile: l'indirizzo puo' cambiare
    // prima che la pagina sia stata disegnata la prima volta — succede con i
    // link aperti da fuori — e in quel momento il controller non ha ancora
    // niente da muovere.
    if (_controller.hasClients) {
      _controller.animateToPage(next, duration: _slide, curve: Curves.easeOut);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onSwiped(int index) {
    if (index == _index) {
      return;
    }

    setState(() => _index = index);

    // L'indirizzo segue il dito: senza, il tasto indietro del browser e i link
    // condivisi racconterebbero una storia diversa da quella che si vede.
    context.go(HomePage.tabs[index].route);
  }

  void _onTapped(int index) {
    if (index == _index) {
      return;
    }

    // Si cambia solo l'indirizzo: a muovere la pagina ci pensa
    // `didUpdateWidget`, cosi' il tocco e lo scorrimento passano per la stessa
    // strada e non possono finire disallineati.
    context.go(HomePage.tabs[index].route);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: ScrollConfiguration(
        // Il dito e il trackpad ci arrivano da soli; il mouse no, e senza
        // questo sul computer le schede non si scorrono affatto. CRASY oggi si
        // guarda soprattutto dal browser, anche da quello di un portatile.
        behavior: ScrollConfiguration.of(context).copyWith(
          dragDevices: {
            PointerDeviceKind.touch,
            PointerDeviceKind.mouse,
            PointerDeviceKind.trackpad,
            PointerDeviceKind.stylus,
          },
        ),
        child: Stack(
          children: [
            PageView(
              controller: _controller,
              onPageChanged: _onSwiped,
              // Le schede si scorrono una alla volta, come le pagine di un
              // libro: un colpo di dito lungo che ne salta tre lascia in mano
              // il dubbio di dove si e' finiti.
              physics: const PageScrollPhysics(),
              children: [for (final tab in HomePage.tabs) tab.page],
            ),
            // Gli scatti che stanno partendo, sopra qualunque scheda: vedi
            // `InviiInCorso`.
            const Positioned(
              left: AppSpacing.page,
              right: AppSpacing.page,
              bottom: AppSpacing.md,
              child: Center(child: InviiInCorso()),
            ),
          ],
        ),
      ),
      bottomNavigationBar: context.stagione.decoraBarra(
        _NavBar(selected: _index, onTap: _onTapped),
      ),
    );
  }
}

/// La barra in fondo: un filetto sopra, icone piccole, la scheda attiva in
/// rosso.
///
/// Niente fondo colorato e niente pillola attorno all'icona scelta: e' una
/// barra di navigazione, non un elemento da guardare.
class _NavBar extends StatelessWidget {
  const _NavBar({required this.selected, required this.onTap});

  final int selected;
  final void Function(int index) onTap;

  /// Quanto spazio lasciare sotto le etichette.
  ///
  /// **La soglia e' quaranta punti.** Sotto quella misura cosa c'e' in fondo
  /// allo schermo e' una lineetta o una zona di gesto — l'iPhone sta a
  /// trentaquattro, Android a gesti sui ventiquattro — e li' si puo' disegnare:
  /// se ne tiene un terzo, quanto basta perche' il dito non prema l'etichetta
  /// proprio mentre sfiora la lineetta.
  ///
  /// Sopra, sono pulsanti veri: Android a tre tasti sta a quarantotto. Li' lo
  /// spazio si prende tutto, perche' quello che ci finisce sotto non e' solo
  /// brutto — e' inservibile.
  static double _sotto(BuildContext context) {
    final sistema = MediaQuery.paddingOf(context).bottom;

    return sistema >= 40 ? sistema : sistema * 0.34;
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: palette.background,
        border: Border(top: BorderSide(color: palette.line, width: 0.5)),
      ),
      // **La barra scende fino in fondo, ma solo dove c'e' una lineetta.**
      //
      // Il margine di sicurezza pieno — trentaquattro punti su un iPhone con la
      // lineetta — lasciava sotto le icone una fascia bianca alta quanto mezza
      // barra: uno scalino che faceva sembrare tutta l'app spinta in su di due
      // millimetri. Non era un errore di calcolo, era la regola applicata alla
      // lettera in un posto dove non serviva: sotto le etichette non c'e'
      // niente da toccare, e la lineetta di sistema puo' passarci sopra.
      //
      // **Su Android con i tre tasti, pero', sotto c'e' qualcosa da toccare.**
      // Quell'inset non e' una riga sottile: e' una barra alta quarantotto punti
      // con dentro indietro, home e app recenti. Tenendone un terzo, CHALLENGE e
      // PROFILO finivano **sotto i pulsanti di sistema** — illeggibili, e con il
      // dito che premeva "indietro" invece della scheda.
      //
      // Si distingue dalla misura, non dal sistema operativo: sopra i quaranta
      // punti e' una barra di pulsanti e si prende tutta, sotto e' una lineetta
      // o un gesto e se ne tiene un terzo. Cosi' vale anche per Android a gesti,
      // che sta sui ventiquattro, senza chiedere a nessuno su cosa sta girando.
      //
      // **E un margine ai lati, uguale dai due.** Sugli iPhone gli angoli
      // dello schermo sono curvi, e la prima e l'ultima scheda — CHALLENGE e
      // PROFILO — finivano dentro la curva, con l'etichetta tagliata dal
      // bordo. Le cinque restano larghe uguali, quindi la distanza fra l'una e
      // l'altra non cambia: si stringe solo la fila.
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          AppSpacing.md,
          0,
          AppSpacing.md,
          _sotto(context),
        ),
        child: SizedBox(
          height: 56,
          child: Row(
            children: [
              for (var index = 0; index < HomePage.tabs.length; index++)
                Expanded(
                  child: _NavItem(
                    tab: HomePage.tabs[index],
                    active: index == selected,
                    onTap: () => onTap(index),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavItem extends ConsumerWidget {
  const _NavItem({
    required this.tab,
    required this.active,
    required this.onTap,
  });

  final HomeTab tab;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final color = active ? palette.accent : palette.textFaint;

    // **Un numero solo in questa barra, e sta sul profilo.**
    //
    // Una richiesta di amicizia e' l'unica cosa dell'app che **aspetta una
    // risposta da te**: tutto il resto e' roba che e' successa e che si guarda
    // quando si vuole. Il conto dentro la pagina del profilo non bastava — per
    // vederlo bisogna essere gia' andati sul profilo, cioe' sapere di doverci
    // andare — e chi manda una richiesta aspetterebbe per sempre.
    //
    // Sta sul profilo e non sulla scheda degli amici perche' e' dal profilo che
    // si apre l'elenco: quella scheda mostra cosa stanno combinando, non chi ha
    // suonato al campanello.
    // Solo i follower **nuovi**: guardato l'elenco, il numero si spegne.
    final richieste = tab.route == AppRoutes.profile
        ? ref.watch(newFollowersCountProvider)
        : 0;

    // **Il pallino sui vincitori: una gara e' finita.**
    //
    // Una gara che si chiude e' l'unico momento in cui qualcosa **succede da
    // solo**, senza che nessuno lo faccia: se non lo dice niente, chi ha
    // partecipato torna a guardare a caso finche' non si stanca — e chi non
    // ha partecipato non scopre mai che qui si vince davvero.
    //
    // Si conta, e non e' un pallino generico: sono le gare finite di recente
    // di cui non si e' ancora visto il finale. Si spegne aprendo la scheda,
    // perche' aprirla e' averlo visto.
    final finite = tab.route == AppRoutes.winners
        ? ref.watch(freshWinnersProvider)
        : 0;

    return Semantics(
      selected: active,
      button: true,
      label: tab.label,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            // Il pallino esce dal quadrato dell'icona, come sulla campanella:
            // dentro non ci starebbe senza rimpicciolire il disegno.
            Stack(
              clipBehavior: Clip.none,
              children: [
                Icon(
                  active ? tab.activeIcon : tab.icon,
                  size: 22,
                  color: color,
                ),
                if (richieste > 0 || finite > 0)
                  Positioned(
                    top: -5,
                    right: -8,
                    child: CountDot(count: richieste + finite),
                  ),
              ],
            ),
            const SizedBox(height: AppSpacing.xxs),
            Text(
              tab.label.toUpperCase(),
              style: context.texts.labelSmall?.copyWith(
                color: color,
                fontSize: 9,
                letterSpacing: 0.8,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Una scheda: dove porta, come si chiama, che faccia ha.
class HomeTab {
  const HomeTab({
    required this.route,
    required this.label,
    required this.icon,
    required this.activeIcon,
    required this.page,
  });

  final String route;
  final String label;
  final IconData icon;
  final IconData activeIcon;
  final Widget page;
}
