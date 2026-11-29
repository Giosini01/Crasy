/// **Chi proporre quando si scrive `@`.**
///
/// Prima la tendina partiva dalla seconda lettera e cercava fra tutti gli
/// iscritti: chi scriveva `@` non vedeva niente, e doveva ricordarsi come si
/// scrive il nome di un amico per poterlo nominare. Ma chi si nomina sotto una
/// foto e' quasi sempre un amico, e gli amici l'app li ha gia' in mano.
///
/// Quindi: **con la sola chiocciola, tutti i tuoi amici**, in ordine
/// alfabetico. Ogni lettera in piu' stringe l'elenco, dall'inizio del nome. Le
/// altre persone arrivano solo dalla seconda lettera, sotto gli amici: quella
/// e' una lettura sul database a ogni tasto, e con una lettera sola i risultati
/// sarebbero comunque troppi per essere utili.
library;

/// Una persona da proporre: chi e', e se e' un amico.
class Menzionabile {
  const Menzionabile({
    required this.userId,
    required this.username,
    this.amico = false,
  });

  final String userId;
  final String username;
  final bool amico;

  @override
  bool operator ==(Object other) =>
      other is Menzionabile &&
      other.userId == userId &&
      other.username == username &&
      other.amico == amico;

  @override
  int get hashCode => Object.hash(userId, username, amico);
}

/// Da quante lettere si cerca anche fuori dagli amici.
const int lettereFuoriDagliAmici = 2;

/// Gli amici il cui nome comincia per [prefisso], in ordine alfabetico.
///
/// [prefisso] vuoto vuol dire "ho appena scritto la chiocciola": tutti. Fuori
/// chi sta scrivendo e chi ha bloccato, che non riceverebbe niente comunque.
List<Menzionabile> amiciDaProporre({
  required Iterable<({String userId, String username})> amici,
  required String prefisso,
  String? io,
  Set<String> bloccati = const {},
}) {
  final cerca = prefisso.trim().toLowerCase();
  final visti = <String>{};

  final trovati = [
    for (final amico in amici)
      if (amico.username.isNotEmpty &&
          amico.userId != io &&
          !bloccati.contains(amico.userId) &&
          amico.username.toLowerCase().startsWith(cerca) &&
          visti.add(amico.userId))
        Menzionabile(
          userId: amico.userId,
          username: amico.username,
          amico: true,
        ),
  ];

  trovati.sort(
    (a, b) => a.username.toLowerCase().compareTo(b.username.toLowerCase()),
  );

  return trovati;
}

/// Le altre persone trovate per nome, senza gli amici gia' proposti sopra.
List<Menzionabile> altriDaProporre({
  required Iterable<({String userId, String username})> trovati,
  required List<Menzionabile> amici,
  String? io,
  Set<String> bloccati = const {},
}) {
  final gia = {for (final amico in amici) amico.userId};

  return [
    for (final persona in trovati)
      if (persona.username.isNotEmpty &&
          persona.userId != io &&
          !bloccati.contains(persona.userId) &&
          gia.add(persona.userId))
        Menzionabile(userId: persona.userId, username: persona.username),
  ];
}
