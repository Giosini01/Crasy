import 'dart:math' as math;

import 'package:crasy/core/theme/seasons/season_skin.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

/// **Natale: l'app come un regalo. Un nastro rosso e un fiocco, e basta.**
///
/// ## Perche' cosi', e non con l'albero e le palline
///
/// La prima versione (dicembre 2026) metteva tutto: neve che cade, palline
/// appese dietro le pagine, un alberello o un regalo o un bastoncino accanto al
/// marchio, un fiocco di neve su un tasto ogni tre. Era tanta roba e non era
/// CRASY: sembrava un'app qualunque vestita a festa. E l'albero accanto al
/// marchio usciva dalla teca del trofeo.
///
/// Qui il Natale e' **un'idea sola**: il nastro di un pacco. Corre in cima alla
/// pagina appena sotto la barra di stato, chiude la barra delle schede in fondo
/// con un filetto, e si annoda in un fiocco dove serve: sopra le schede, sotto
/// la fiamma dell'apertura, alla base della teca. Il premio di una missione ha
/// il suo cartellino, come un regalo.
///
/// ## Il verde non entra
///
/// Il rosso di CRASY e' gia' il rosso di Natale. Un verde accanto a lui non
/// aggiungerebbe Natale: aggiungerebbe un secondo colore d'accento.
class ChristmasSkin extends SeasonSkin {
  const ChristmasSkin();

  /// Il rosso del marchio, quello dei premi: il nastro e' fatto di lui.
  static const Color _nastro = Color(0xFFFA0000);

  /// Quanto spazio serve in cima per nastro e fiocco, quando il telefono non
  /// ha una barra di stato (il sito, qualche Android): vedi [decora].
  static const double _spazioInCima = 28;

  /// **Il fiocco sotto la fiamma.** La fiamma resta davanti e intera: il
  /// fiocco le sta sotto, come se la fiamma fosse il regalo.
  @override
  Widget accompagnaApertura(
    Widget fiamma, {
    required double misura,
    required Color colore,
  }) {
    return Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.center,
      children: [
        fiamma,
        Transform.translate(
          offset: Offset(0, misura * 0.6),
          child: SizedBox(
            width: misura * 0.62,
            height: misura * 0.41,
            child: const CustomPaint(painter: _Fiocco()),
          ),
        ),
      ],
    );
  }

  /// Le cinque schede, e solo loro: e' li' che la pagina parte dal bordo alto
  /// dello schermo, con il marchio in cima.
  static const _schede = {
    '/challenges',
    '/amici/attivita',
    '/cerca',
    '/winners',
    '/profile',
  };

  /// **Il nastro in cima con il fiocco, solo sulle cinque schede, e dietro.**
  ///
  /// **Solo sulle schede.** La prima versione lo metteva su ogni pagina, e
  /// sulle pagine con la barra del titolo ("Crea missione", le impostazioni)
  /// la pagina non parte dal bordo dello schermo ma sotto quella barra: il
  /// nastro finiva in mezzo al contenuto e tagliava le scritte.
  ///
  /// **Dietro, non davanti.** Nastro e fiocco stanno sotto la pagina: se
  /// qualcosa ci passa sopra — un testo, una foto, un riquadro — copre il
  /// nastro, invece di essere tagliato da lui.
  ///
  /// Dove il telefono non ha una barra di stato (il sito sul computer, qualche
  /// Android) la pagina partirebbe dal bordo e il fiocco starebbe sulla riga
  /// del marchio: li' si lascia in cima lo spazio che serve, allargando il
  /// margine di sicurezza. Sui telefoni con la barra di stato non cambia
  /// niente.
  @override
  Widget decora(BuildContext context, Widget pagina) {
    var dove = '';

    try {
      dove = GoRouterState.of(context).matchedLocation;
    } on Object {
      dove = ModalRoute.of(context)?.settings.name ?? '';
    }

    if (!_schede.contains(dove)) {
      return pagina;
    }

    final media = MediaQuery.of(context);
    final sopra = math.max(media.padding.top, _spazioInCima);

    return Stack(
      children: [
        Positioned(
          left: 0,
          right: 0,
          top: sopra - 4,
          height: 4,
          child: const IgnorePointer(child: ColoredBox(color: _nastro)),
        ),
        Positioned(
          left: 0,
          right: 0,
          // Il nodo (a 18 su 42 del disegno) cade sul nastro.
          top: sopra - 17,
          height: 36,
          child: const IgnorePointer(
            child: Center(
              child: SizedBox(
                width: 55,
                height: 36,
                child: CustomPaint(painter: _Fiocco()),
              ),
            ),
          ),
        ),
        MediaQuery(
          data: media.copyWith(padding: media.padding.copyWith(top: sopra)),
          child: pagina,
        ),
      ],
    );
  }

  /// **Il premio sul cartellino di un regalo**: la cifra in bianco su un
  /// cartellino rosso, con la punta e il buco a sinistra.
  ///
  /// Piu' piccola del premio di sempre: il cartellino rosso pieno e' gia' la
  /// cosa che si vede per prima, e alla misura intera diventerebbe un blocco.
  /// Chi la mostra la stringe ancora se non ci sta (`FittedBox`).
  @override
  Widget vestiPremio(String premio, {required TextStyle? stile}) {
    final grande = (stile?.fontSize ?? 64) * 0.66;
    final spaziatura = (stile?.letterSpacing ?? 0) * 0.66;

    return CustomPaint(
      painter: const _Cartellino(),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          grande * 0.78,
          grande * 0.14,
          grande * 0.38,
          grande * 0.14,
        ),
        child: Text(
          premio,
          maxLines: 1,
          softWrap: false,
          style: stile?.copyWith(
            color: const Color(0xFFFFFFFF),
            fontSize: grande,
            letterSpacing: spaziatura,
            height: 1.1,
          ),
        ),
      ),
    );
  }

  /// **Il fiocco alla base della teca**, davanti, che non gira con lei: e'
  /// appoggiato sul ripiano. Il marchio dentro la teca resta pulito.
  @override
  Widget decoraTeca(
    Widget teca, {
    required double larghezza,
    required double altezza,
  }) {
    final fiocco = larghezza * 0.22;

    return Stack(
      clipBehavior: Clip.none,
      children: [
        teca,
        Positioned(
          left: (larghezza - fiocco) / 2,
          top: altezza * 0.885 - fiocco * 0.3,
          width: fiocco,
          height: fiocco * 0.66,
          child: const IgnorePointer(child: CustomPaint(painter: _Fiocco())),
        ),
      ],
    );
  }

  /// **Il filetto rosso sulla barra in fondo**: il nastro chiude il pacco
  /// anche sotto.
  @override
  Widget decoraBarra(Widget barra) {
    return Stack(
      children: [
        barra,
        const Positioned(
          left: 0,
          right: 0,
          top: 0,
          height: 2.5,
          child: IgnorePointer(child: ColoredBox(color: _nastro)),
        ),
      ],
    );
  }
}

/// **Il fiocco**: due anse, due code, il nodo. Disegnato su una griglia di
/// 64 per 42, e stirato sulla misura che gli si da'.
class _Fiocco extends CustomPainter {
  const _Fiocco();

  static const _rosso = Color(0xFFFA0000);
  static const _ombra = Color(0xFFE00000);
  static const _nodo = Color(0xFFC80000);

  @override
  void paint(Canvas canvas, Size size) {
    final sx = size.width / 64;
    final sy = size.height / 42;

    Offset p(double x, double y) => Offset(x * sx, y * sy);

    Path ansa(double verso) {
      double x(double v) => 32 + (v - 32) * verso;

      return Path()
        ..moveTo(p(32, 18).dx, p(32, 18).dy)
        ..cubicTo(
          p(x(24), 3).dx,
          p(x(24), 3).dy,
          p(x(7), 1).dx,
          p(x(7), 1).dy,
          p(x(5), 10).dx,
          p(x(5), 10).dy,
        )
        ..cubicTo(
          p(x(3), 19).dx,
          p(x(3), 19).dy,
          p(x(16), 25).dx,
          p(x(16), 25).dy,
          p(32, 18).dx,
          p(32, 18).dy,
        )
        ..close();
    }

    Path coda(double verso) {
      double x(double v) => 32 + (v - 32) * verso;

      return Path()
        ..moveTo(p(x(30), 20).dx, p(x(30), 20).dy)
        ..lineTo(p(x(19), 40).dx, p(x(19), 40).dy)
        ..lineTo(p(x(27), 40).dx, p(x(27), 40).dy)
        ..lineTo(p(32, 29).dx, p(32, 29).dy)
        ..close();
    }

    final piega = Paint()
      ..color = _ombra
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1, 1.6 * sx)
      ..strokeCap = StrokeCap.round;

    for (final verso in const [1.0, -1.0]) {
      canvas
        ..drawPath(coda(verso), Paint()..color = _ombra)
        ..drawPath(ansa(verso), Paint()..color = _rosso);

      // La piega dentro l'ansa: senza, il fiocco e' una sagoma piatta.
      double x(double v) => 32 + (v - 32) * verso;

      canvas.drawPath(
        Path()
          ..moveTo(p(31, 17).dx, p(31, 17).dy)
          ..quadraticBezierTo(
            p(x(20), 8).dx,
            p(x(20), 8).dy,
            p(x(11), 11).dx,
            p(x(11), 11).dy,
          ),
        piega,
      );
    }

    canvas.drawCircle(
      p(32, 18),
      5.5 * math.min(sx, sy),
      Paint()..color = _nodo,
    );
  }

  @override
  bool shouldRepaint(_Fiocco vecchio) => false;
}

/// **Il cartellino di un regalo**, grande quanto il premio che ci sta sopra:
/// rosso, la punta a sinistra, il buco bianco dove passerebbe lo spago, gli
/// angoli di destra appena arrotondati.
class _Cartellino extends CustomPainter {
  const _Cartellino();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final punta = h * 0.36;
    final raggio = h * 0.12;

    canvas
      ..drawPath(
        Path()
          ..moveTo(0, h / 2)
          ..lineTo(punta, 0)
          ..lineTo(w - raggio, 0)
          ..quadraticBezierTo(w, 0, w, raggio)
          ..lineTo(w, h - raggio)
          ..quadraticBezierTo(w, h, w - raggio, h)
          ..lineTo(punta, h)
          ..close(),
        Paint()..color = const Color(0xFFFA0000),
      )
      ..drawCircle(
        Offset(h * 0.42, h / 2),
        h * 0.075,
        Paint()..color = const Color(0xFFFFFFFF),
      );
  }

  @override
  bool shouldRepaint(_Cartellino vecchio) => false;
}
