/// **Il trend del momento e le classifiche di un periodo, come le scrive il
/// server** in `classifiche/` (vedi `functions/classifiche.js`).
///
/// L'app li legge e basta: le regole non lasciano scrivere niente da qui, e
/// ogni numero arriva gia' deciso. E' il motivo per cui non si possono gonfiare
/// da un telefono.
library;

import 'package:cloud_firestore/cloud_firestore.dart' show Timestamp;

/// Quanto sta crescendo una gara aperta, e quante fiamme ha.
class PunteggioDiTendenza {
  const PunteggioDiTendenza({
    required this.punteggio,
    required this.fiamme,
    required this.persone,
  });

  factory PunteggioDiTendenza.fromMap(Map<String, dynamic> dati) {
    return PunteggioDiTendenza(
      punteggio: (dati['t'] as num?)?.toDouble() ?? 0,
      fiamme: (dati['f'] as num?)?.toInt() ?? 0,
      persone: (dati['p'] as num?)?.toInt() ?? 0,
    );
  }

  /// Il punteggio del trend: piu' alto, piu' sta crescendo adesso.
  final double punteggio;

  /// Le fiamme date alle sue foto, tolte quelle alla propria.
  final int fiamme;

  /// Quante persone diverse ci hanno fatto qualcosa nelle ultime ore.
  final int persone;
}

/// Il documento `classifiche/tendenza`: un punteggio per ogni gara aperta.
class Tendenza {
  const Tendenza({this.punteggi = const {}, this.aggiornataAlle});

  factory Tendenza.fromMap(Map<String, dynamic>? dati) {
    final grezzi = dati?['punteggi'];

    return Tendenza(
      punteggi: {
        if (grezzi is Map)
          for (final voce in grezzi.entries)
            if (voce.key is String && voce.value is Map)
              voce.key as String: PunteggioDiTendenza.fromMap(
                Map<String, dynamic>.from(voce.value as Map),
              ),
      },
      aggiornataAlle: _data(dati?['aggiornataAlle']),
    );
  }

  final Map<String, PunteggioDiTendenza> punteggi;
  final DateTime? aggiornataAlle;

  static const vuota = Tendenza();
}

/// Una persona in una classifica di un periodo.
class RigaDiClassifica {
  const RigaDiClassifica({
    required this.userId,
    required this.username,
    required this.cents,
    required this.count,
    this.partecipanti = 0,
  });

  factory RigaDiClassifica.fromMap(Map<String, dynamic> dati) {
    return RigaDiClassifica(
      userId: dati['userId'] as String? ?? '',
      username: dati['username'] as String? ?? '',
      cents: (dati['cents'] as num?)?.toInt() ?? 0,
      count: (dati['count'] as num?)?.toInt() ?? 0,
      partecipanti: (dati['partecipanti'] as num?)?.toInt() ?? 0,
    );
  }

  final String userId;
  final String username;
  final int cents;
  final int count;

  /// Solo per chi lancia: quante persone ha fatto giocare.
  final int partecipanti;
}

/// Una gara in una classifica di un periodo.
class MissioneInClassifica {
  const MissioneInClassifica({
    required this.challengeId,
    required this.titolo,
    required this.autore,
    required this.vincitore,
    required this.premio,
    required this.partecipanti,
    required this.fiamme,
  });

  factory MissioneInClassifica.fromMap(Map<String, dynamic> dati) {
    return MissioneInClassifica(
      challengeId: dati['challengeId'] as String? ?? '',
      titolo: dati['titolo'] as String? ?? '',
      autore: dati['autore'] as String? ?? '',
      vincitore: dati['vincitore'] as String? ?? '',
      premio: (dati['premio'] as num?)?.toInt() ?? 0,
      partecipanti: (dati['partecipanti'] as num?)?.toInt() ?? 0,
      fiamme: (dati['fiamme'] as num?)?.toInt() ?? 0,
    );
  }

  final String challengeId;
  final String titolo;

  /// Chi l'ha lanciata, vuoto per le anonime.
  final String autore;

  /// Chi l'ha vinta, vuoto finche' e' aperta.
  final String vincitore;
  final int premio;
  final int partecipanti;
  final int fiamme;
}

/// Le classifiche di un periodo: `classifiche/oggi` o `classifiche/settimana`.
class ClassificheDelPeriodo {
  const ClassificheDelPeriodo({
    this.periodo = '',
    this.vincitori = const [],
    this.vittorie = const [],
    this.creator = const [],
    this.partecipate = const [],
    this.popolari = const [],
    this.aggiornataAlle,
  });

  factory ClassificheDelPeriodo.fromMap(Map<String, dynamic>? dati) {
    List<RigaDiClassifica> persone(Object? grezze) => [
      if (grezze is List)
        for (final voce in grezze)
          if (voce is Map)
            RigaDiClassifica.fromMap(Map<String, dynamic>.from(voce)),
    ];
    List<MissioneInClassifica> missioni(Object? grezze) => [
      if (grezze is List)
        for (final voce in grezze)
          if (voce is Map)
            MissioneInClassifica.fromMap(Map<String, dynamic>.from(voce)),
    ];

    return ClassificheDelPeriodo(
      periodo: dati?['periodo'] as String? ?? '',
      vincitori: persone(dati?['vincitori']),
      vittorie: persone(dati?['vittorie']),
      creator: persone(dati?['creator']),
      partecipate: missioni(dati?['partecipate']),
      popolari: missioni(dati?['popolari']),
      aggiornataAlle: _data(dati?['aggiornataAlle']),
    );
  }

  final String periodo;
  final List<RigaDiClassifica> vincitori;
  final List<RigaDiClassifica> vittorie;
  final List<RigaDiClassifica> creator;
  final List<MissioneInClassifica> partecipate;
  final List<MissioneInClassifica> popolari;
  final DateTime? aggiornataAlle;

  static const vuote = ClassificheDelPeriodo();
}

DateTime? _data(Object? valore) => valore is Timestamp ? valore.toDate() : null;
