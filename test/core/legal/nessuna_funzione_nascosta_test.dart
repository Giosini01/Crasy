import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// **L'app si comporta allo stesso modo con qualunque account. Qui si controlla
/// che resti vero.**
///
/// Nel novembre 2026 Apple ha bocciato la 1.0.6 per la linea guida 2.5.19
/// ("hidden features", "account-based configuration capabilities"). Il motivo era
/// il campo `firmaAOgniAccesso`: acceso solo sull'account che Apple usa per la
/// revisione, gli faceva rivedere i Termini a ogni accesso. L'effetto era
/// innocuo, ma era codice che riconosce un account e cambia strada, cioe' il
/// segno con cui l'analisi del binario trova le app che nascondono qualcosa ai
/// revisori.
///
/// Quello che serve al revisore lo fa il server (`functions/revisore.js`), che
/// gli toglie la firma: l'app, uguale per tutti, chiede i Termini a chi non li
/// ha firmati. **Se questa prova fallisce, prima di toglierla si legge
/// `conformita_apple.md`.**
void main() {
  /// Il codice di `lib/`, senza i commenti: i commenti non finiscono nel
  /// binario, e possono raccontare la storia di questo campo.
  Map<String, String> codiceDellApp() {
    final file = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((file) => file.path.endsWith('.dart'));

    return {
      for (final file in file)
        file.path: file
            .readAsLinesSync()
            .where((riga) => !riga.trimLeft().startsWith('//'))
            .join('\n'),
    };
  }

  test("nessun codice che riconosce l'account della revisione", () {
    final codice = codiceDellApp();

    expect(codice, isNotEmpty, reason: 'i file si leggono');

    // Il segno sul profilo, l'ora dell'accesso che serviva a confrontarlo, il
    // nome dell'account di revisione e la marca che il server gli mette sopra.
    final vietati = RegExp(
      r'firmaAOgniAccesso|firmaValePerLAccesso|lastSignInTime|appreview|'
      r'getIdTokenResult|customClaims|\.claims\b',
      caseSensitive: false,
    );

    final trovati = [
      for (final MapEntry(key: percorso, value: testo) in codice.entries)
        for (final trovato in vietati.allMatches(testo))
          '$percorso: ${trovato.group(0)}',
    ];

    expect(trovati, isEmpty);
  });
}
