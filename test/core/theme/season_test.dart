import 'package:crasy/core/theme/app_palette.dart';
import 'package:crasy/core/theme/app_theme.dart';
import 'package:crasy/core/theme/seasons/season.dart';
import 'package:crasy/core/theme/seasons/season_skin.dart';
import 'package:crasy/core/widgets/app_background.dart';
import 'package:crasy/core/widgets/brand_mark.dart';
import 'package:crasy/core/widgets/crasy_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// **Le stagioni: il calendario, e la promessa che fuori stagione non c'e' nulla.**
///
/// La prova che conta davvero e' la seconda. Un livello che si accende da solo a
/// una data si controlla una volta e funziona; quello che si rompe in silenzio e'
/// l'altra meta' — che il 3 novembre l'app torni **esattamente** quella di prima.
/// Se una ragnatela resta attaccata a una pagina, nessuno se ne accorge subito:
/// si trova a febbraio, e a quel punto non si sa piu' da dove viene.
void main() {
  group('il calendario', () {
    test('le ragnatele ci sono da tutto ottobre, non da settembre', () {
      expect(Season.of(DateTime(2026, 9, 30)), Season.base);
      expect(Season.of(DateTime(2026, 10)), Season.halloween);
      expect(Season.of(DateTime(2026, 10, 4)), Season.halloween);
      expect(Season.of(DateTime(2026, 10, 31)), Season.halloween);
    });

    test('il 31 ottobre e la fine, il 1° novembre e CRASY di sempre', () {
      expect(Season.of(DateTime(2026, 10, 31, 23, 59)), Season.halloween);
      expect(Season.of(DateTime(2026, 11)), Season.base);
      expect(Season.of(DateTime(2026, 11, 2)), Season.base);
    });

    test('il natale scavalca il capodanno', () {
      expect(Season.of(DateTime(2026, 12, 9)), Season.base);
      expect(Season.of(DateTime(2026, 12, 10)), Season.natale);
      expect(Season.of(DateTime(2026, 12, 25)), Season.natale);
      expect(Season.of(DateTime(2027, 1, 6)), Season.natale);
      expect(Season.of(DateTime(2027, 1, 7)), Season.base);
    });

    test('novembre e marzo non hanno niente addosso', () {
      expect(Season.of(DateTime(2026, 11, 15)), Season.base);
      expect(Season.of(DateTime(2027, 3, 1)), Season.base);
    });
  });

  group('fuori stagione non resta niente', () {
    test('la pelle spenta torna indietro quello che le si da', () {
      const pelle = SeasonSkin.nessuna;
      const segno = Icon(Icons.local_fire_department);
      const tasto = Text('PARTECIPA');

      // `same` e non `equals`: fuori stagione non deve tornare un oggetto
      // uguale, deve tornare **quello**. Un involucro identico a vedersi
      // lascerebbe comunque un livello in piu' sotto ogni schermata dell'anno.
      expect(
        pelle.accompagnaApertura(segno, misura: 100, colore: Colors.red),
        same(segno),
      );
      expect(
        pelle.accompagnaAttesa(segno, misura: 30, colore: Colors.red),
        same(segno),
      );
      expect(pelle.decoraTasto(tasto, seme: 'gara-1'), same(tasto));
      expect(
        pelle.giostraDAttesa(giro: 0.5, palette: AppPalette.light),
        isNull,
      );
    });

    testWidgets('il fondo pagina torna il figlio identico', (tester) async {
      const dentro = Text('la pagina');

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: const AppBackground(child: dentro),
        ),
      );

      // **Lo stesso widget, non uno uguale.** Fuori stagione [decora] deve
      // restituire quello che gli e' arrivato: un `Stack` con dentro la pagina
      // renderebbe la prova verde e lascerebbe comunque un livello in piu' sotto
      // ogni schermata dell'anno.
      final fondo = tester.widget<ColoredBox>(
        find
            .ancestor(
              of: find.byWidget(dentro),
              matching: find.byType(ColoredBox),
            )
            .first,
      );

      // Basta `same`: se il figlio e' lo stesso oggetto, fra il fondo e la
      // pagina non c'e' potuto entrare niente. Cercare "nessun CustomPaint" in
      // tutto l'albero non direbbe questo — ne trova comunque, perche' le
      // cornici di Material ne hanno di loro.
      expect(fondo.child, same(dentro));
    });
  });

  group('di stagione', () {
    test('a ottobre l apertura ha i pipistrelli dietro la fiamma', () {
      const fiamma = Icon(Icons.local_fire_department_rounded);

      // I pipistrelli si aggiungono attorno: la fiamma resta, e la prova qui
      // sotto controlla che sia ancora lei.
      expect(
        SeasonSkin.perStagione(
          Season.halloween,
        ).accompagnaApertura(fiamma, misura: 100, colore: Colors.red),
        isNot(same(fiamma)),
      );
    });

    testWidgets('**la fiamma non sparisce**: la stagione le sta attorno', (
      tester,
    ) async {
      const fiamma = Icon(Icons.local_fire_department_rounded);

      for (final stagione in [Season.halloween, Season.natale]) {
        final pelle = SeasonSkin.perStagione(stagione);
        final attorno = pelle.accompagnaApertura(
          fiamma,
          misura: 100,
          colore: Colors.red,
        );

        // Qualcosa si aggiunge...
        expect(attorno, isNot(same(fiamma)), reason: '$stagione');

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Center(child: attorno),
          ),
        );

        // ...ma la fiamma e' ancora **quella**, dentro. E' il marchio: il primo
        // giro di questo livello la scambiava con una ragnatela, e per un mese
        // l'app si sarebbe aperta su un segno che non e' il suo — proprio il
        // mese in cui esce.
        expect(find.byWidget(fiamma), findsOneWidget, reason: '$stagione');
      }
    });

    test('ottobre ha una tela da far girare nell attesa', () {
      final pelle = SeasonSkin.perStagione(Season.halloween);

      expect(
        pelle.giostraDAttesa(giro: 0.5, palette: AppPalette.light),
        isNotNull,
      );
    });

    test('a ottobre i PARTECIPA non sono tutti uguali', () {
      // **Alcuni hanno un segno, altri no.** La stessa decorazione su ogni
      // tasto diventa una cornice e smette di farsi notare.
      final pelle = SeasonSkin.perStagione(Season.halloween);
      const tasto = Text('PARTECIPA');
      final decorati = [
        for (var i = 0; i < 60; i++)
          !identical(pelle.decoraTasto(tasto, seme: 'gara-$i'), tasto),
      ];

      expect(decorati, contains(true));
      expect(decorati, contains(false));
    });

    test('a ottobre le missioni hanno segni diversi, o nessuno', () {
      final pelle = SeasonSkin.perStagione(Season.halloween);
      const premio = Text('5 EUR');
      final decorate = [
        for (var i = 0; i < 60; i++)
          !identical(pelle.decoraMissione(premio, seme: 'gara-$i'), premio),
      ];

      expect(decorate, contains(true));
      expect(decorate, contains(false));
    });

    test('dove c e ARCHIVIO la missione resta pulita', () {
      // Un disegno sopra un'etichetta la sporca: l'angolo occupato si salta.
      final pelle = SeasonSkin.perStagione(Season.halloween);
      const premio = Text('5 EUR');

      for (var i = 0; i < 60; i++) {
        expect(
          pelle.decoraMissione(premio, seme: 'gara-$i', angoloLibero: false),
          same(premio),
        );
      }
    });

    test('il segno di una missione e sempre lo stesso', () {
      // Lo decide l'identificativo, non il caso: scheda e pagina della
      // missione mostrano la stessa zucca, e scorrendo non cambia.
      final pelle = SeasonSkin.perStagione(Season.halloween);
      const premio = Text('5 EUR');

      for (var i = 0; i < 20; i++) {
        final uno = pelle.decoraMissione(premio, seme: 'gara-$i');
        final due = pelle.decoraMissione(premio, seme: 'gara-$i');

        expect(identical(uno, premio), identical(due, premio));
      }
    });

    testWidgets('il tasto decorato resta un tasto che si preme', (
      tester,
    ) async {
      Season.fissata = Season.halloween;
      addTearDown(() => Season.fissata = Season.base);

      final pelle = SeasonSkin.perStagione(Season.halloween);
      const tasto = Text('PARTECIPA');

      // Il primo seme che prende un segno: su quello si prova che il disegno non
      // si mette in mezzo.
      final seme = [
        for (var i = 0; i < 60; i++) 'gara-$i',
      ].firstWhere((s) => pelle.decoraTasto(tasto, seme: s) != tasto);

      var premuto = false;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: Center(
              child: pelle.decoraTasto(
                CrasyButton(
                  label: 'Partecipa',
                  onPressed: () => premuto = true,
                ),
                seme: seme,
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('PARTECIPA'));

      expect(premuto, isTrue);
    });

    testWidgets('a Natale la scritta CRASY resta pulita, anche nel trofeo', (
      tester,
    ) async {
      Season.fissata = Season.natale;
      addTearDown(() => Season.fissata = Season.base);

      // La scritta da sola e' quella della teca del trofeo e delle figurine:
      // misurata per starci dentro. L'albero accanto la allargava e usciva dal
      // vetro mentre la coppa girava.
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: const Center(child: CrasyWordmark(size: 30)),
        ),
      );

      expect(
        find.descendant(
          of: find.byType(Center),
          matching: find.byType(CustomPaint),
        ),
        findsNothing,
      );
    });

    testWidgets('il premio sta sul cartellino in ogni stagione', (
      tester,
    ) async {
      const stile = TextStyle(fontSize: 64);

      // Dal 16 dicembre 2026 il cartellino e' di tutto l'anno, non solo di
      // Natale.
      for (final pelle in [
        SeasonSkin.nessuna,
        SeasonSkin.perStagione(Season.natale),
      ]) {
        final vestito = pelle.vestiPremio('5 EUR', stile: stile);

        expect(vestito, isNotNull);

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Center(child: vestito),
          ),
        );

        // La cifra c'e' ancora, scritta per intero: il cartellino la porta.
        expect(find.text('5 EUR'), findsOneWidget);
      }
    });

    testWidgets('a Natale il nastro sulla barra in fondo non ferma i tocchi', (
      tester,
    ) async {
      var toccato = false;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            bottomNavigationBar: SeasonSkin.perStagione(Season.natale)
                .decoraBarra(
                  SizedBox(
                    key: const Key('barra'),
                    height: 56,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => toccato = true,
                      child: const Center(child: Text('scheda')),
                    ),
                  ),
                ),
          ),
        ),
      );

      // Il filetto sta sopra la barra: se fermasse i tocchi, il bordo alto
      // delle cinque schede sarebbe morto per tutto il mese.
      await tester.tapAt(
        tester.getTopLeft(find.byKey(const Key('barra'))) + const Offset(40, 1),
      );

      expect(toccato, isTrue);
    });

    testWidgets('la ragnatela non si mangia i tocchi', (tester) async {
      Season.fissata = Season.halloween;
      addTearDown(() => Season.fissata = Season.base);

      var toccato = false;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: AppBackground(
            child: Center(
              child: GestureDetector(
                onTap: () => toccato = true,
                child: const Text('tocca qui'),
              ),
            ),
          ),
        ),
      );

      // Il velo copre tutta la schermata. Fermasse un tocco, per due settimane
      // ogni bottone di CRASY sarebbe morto — e il modo in cui lo si scoprirebbe
      // e' qualcuno che scrive "non funziona niente".
      await tester.tap(find.text('tocca qui'));

      expect(toccato, isTrue);
    });

    testWidgets('e il velo c\'e\' davvero', (tester) async {
      Season.fissata = Season.halloween;
      addTearDown(() => Season.fissata = Season.base);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: const AppBackground(child: Text('la pagina')),
        ),
      );

      expect(find.byType(CustomPaint), findsWidgets);
    });
  });
}
