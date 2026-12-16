import 'package:flutter/material.dart';

/// **Il premio sul cartellino**: la cifra in bianco su un cartellino rosso,
/// con la punta e il buco a sinistra.
///
/// Nato per Natale (il cartellino di un regalo), dal 16 dicembre 2026 e' il
/// premio di sempre, in ogni stagione: piaceva troppo per toglierlo a gennaio.
///
/// Piu' piccolo della cifra di prima: il cartellino rosso pieno e' gia' la cosa
/// che si vede per prima, e alla misura intera diventerebbe un blocco. Chi lo
/// mostra lo stringe ancora se non ci sta (`FittedBox`).
Widget cartellinoPremio(String premio, {required TextStyle? stile}) {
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

/// **Il cartellino**, grande quanto il premio che ci sta sopra: rosso, la
/// punta a sinistra, il buco bianco dove passerebbe lo spago, gli angoli di
/// destra appena arrotondati.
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
