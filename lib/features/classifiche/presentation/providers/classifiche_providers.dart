import 'package:crasy/core/services/firebase/firebase_providers.dart';
import 'package:crasy/features/challenges/presentation/providers/challenge_providers.dart';
import 'package:crasy/features/classifiche/domain/classifiche.dart';
import 'package:crasy/services/firebase/firebase_bootstrap_result.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// **Il trend del momento**: un documento solo, `classifiche/tendenza`, letto
/// una volta e ascoltato. Senza Firebase, o prima che il server l'abbia scritto,
/// e' vuoto: la home ordina con le altre regole e non si rompe niente.
final tendenzaProvider = StreamProvider<Tendenza>((ref) {
  if (!ref.watch(firebaseBootstrapResultProvider).isConfigured ||
      ref.watch(currentUserIdProvider) == null) {
    return Stream.value(Tendenza.vuota);
  }

  return ref
      .watch(firebaseFirestoreProvider)
      .collection('classifiche')
      .doc('tendenza')
      .snapshots()
      .map((snapshot) => Tendenza.fromMap(snapshot.data()))
      .handleError((Object _) {});
});

/// Il periodo di una classifica. **"Oggi" non c'e' piu'**: tolto il 30 novembre
/// 2026, per scelta. Il server continua a scrivere `classifiche/oggi`, ma
/// nessuna schermata la legge.
enum PeriodoDiClassifica {
  settimana('SETTIMANA', 'settimana'),
  sempre('SEMPRE', '');

  const PeriodoDiClassifica(this.label, this.documento);

  final String label;

  /// Il documento in `classifiche/`; vuoto per "sempre", che sta sui profili.
  final String documento;
}

/// Le classifiche di oggi o della settimana, calcolate dal server.
final classificheDelPeriodoProvider = StreamProvider.autoDispose
    .family<ClassificheDelPeriodo, PeriodoDiClassifica>((ref, periodo) {
      if (periodo.documento.isEmpty ||
          !ref.watch(firebaseBootstrapResultProvider).isConfigured ||
          ref.watch(currentUserIdProvider) == null) {
        return Stream.value(ClassificheDelPeriodo.vuote);
      }

      return ref
          .watch(firebaseFirestoreProvider)
          .collection('classifiche')
          .doc(periodo.documento)
          .snapshots()
          .map((snapshot) => ClassificheDelPeriodo.fromMap(snapshot.data()));
    });
