import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:crasy/features/inviti/domain/inviti.dart';

/// **Inviti e promozione, dal database e dal server.**
///
/// Legge `inviti/{uid}` (solo il proprio: le regole non lasciano leggere
/// altro) e `config/referral`. Le due cose che si chiedono al server — il
/// codice, e dire chi ci ha invitato — passano da funzioni chiamabili: nessuna
/// scrittura diretta, perche' le regole non ne permettono.
class InvitiRepository {
  InvitiRepository(this._firestore, this._functions);

  final FirebaseFirestore _firestore;
  final FirebaseFunctions _functions;

  Stream<StatoInviti> watchStato(String userId) {
    return _firestore
        .collection('inviti')
        .doc(userId)
        .snapshots()
        .map((snapshot) => StatoInviti.fromMap(snapshot.data()));
  }

  Stream<Promozione> watchPromozione() {
    return _firestore
        .collection('config')
        .doc('referral')
        .snapshots()
        .map((snapshot) => Promozione.fromMap(snapshot.data()));
  }

  /// Quanti bonus sono gia' stati dati: `config/referralPosti`, scritto solo
  /// dal server.
  Stream<int> watchAssegnati() {
    return _firestore
        .collection('config')
        .doc('referralPosti')
        .snapshots()
        .map(
          (snapshot) => (snapshot.data()?['assegnati'] as num?)?.toInt() ?? 0,
        );
  }

  /// Il proprio codice, creato dal server la prima volta che serve.
  Future<String> preparaCodice() async {
    final risposta = await _functions
        .httpsCallable('ilMioInvito')
        .call<Object?>();
    final dati = risposta.data;

    return dati is Map ? dati['codice'] as String? ?? '' : '';
  }

  /// **Chi ci ha invitato**, detto durante l'iscrizione. Torna il nome di chi ha
  /// invitato, oppure il motivo per cui il codice non vale.
  Future<({bool ok, String motivo, String invitante})> usaCodice(
    String codice,
  ) async {
    final risposta = await _functions
        .httpsCallable('usaCodiceInvito')
        .call<Object?>({'codice': codice});
    final dati = risposta.data;

    if (dati is! Map) {
      return (ok: false, motivo: '', invitante: '');
    }

    return (
      ok: dati['ok'] == true,
      motivo: dati['motivo'] as String? ?? '',
      invitante: dati['invitante'] as String? ?? '',
    );
  }
}
