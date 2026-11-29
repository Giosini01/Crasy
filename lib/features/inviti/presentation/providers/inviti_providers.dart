import 'package:crasy/core/services/firebase/firebase_providers.dart';
import 'package:crasy/features/challenges/presentation/providers/challenge_providers.dart';
import 'package:crasy/features/inviti/data/inviti_repository.dart';
import 'package:crasy/features/inviti/domain/inviti.dart';
import 'package:crasy/services/firebase/firebase_bootstrap_result.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Nullo senza Firebase: gli inviti sono per definizione una cosa fra persone
/// diverse, e in memoria non c'e' nessuno da invitare.
final invitiRepositoryProvider = Provider<InvitiRepository?>((ref) {
  if (!ref.watch(firebaseBootstrapResultProvider).isConfigured) {
    return null;
  }

  return InvitiRepository(
    ref.watch(firebaseFirestoreProvider),
    ref.watch(firebaseFunctionsProvider),
  );
});

/// I propri inviti, mentre cambiano: il quinto amico che finisce l'iscrizione
/// si vede arrivare con la schermata aperta.
final statoInvitiProvider = StreamProvider<StatoInviti>((ref) {
  final repository = ref.watch(invitiRepositoryProvider);
  final userId = ref.watch(currentUserIdProvider);

  if (repository == null || userId == null) {
    return Stream.value(StatoInviti.vuoto);
  }

  return repository.watchStato(userId);
});

/// La promozione di adesso. Spenta finche' il pannello non l'accende.
final promozioneInvitiProvider = StreamProvider<Promozione>((ref) {
  final repository = ref.watch(invitiRepositoryProvider);

  if (repository == null) {
    return Stream.value(Promozione.spenta);
  }

  return repository.watchPromozione();
});

/// Quanti bonus sono gia' stati dati, per dire quanti posti restano.
final bonusAssegnatiProvider = StreamProvider<int>((ref) {
  final repository = ref.watch(invitiRepositoryProvider);

  if (repository == null) {
    return Stream.value(0);
  }

  return repository.watchAssegnati();
});

/// A che punto e' la promozione, dalle due letture qui sopra.
final avanzamentoInvitiProvider = Provider<Avanzamento?>((ref) {
  final stato = ref.watch(statoInvitiProvider).valueOrNull;
  final promozione = ref.watch(promozioneInvitiProvider).valueOrNull;

  if (stato == null || promozione == null) {
    return null;
  }

  return avanzamentoDi(stato, promozione);
});
