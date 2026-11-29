import 'package:crasy/core/constants/app_routes.dart';
import 'package:crasy/core/theme/app_palette.dart';
import 'package:crasy/core/theme/app_spacing.dart';
import 'package:crasy/core/widgets/modal_sheet.dart';
import 'package:crasy/features/auth/presentation/controllers/auth_action_controller.dart';
import 'package:crasy/features/legal/presentation/widgets/privacy_settings.dart';
import 'package:crasy/features/moderation/presentation/widgets/blocked_people.dart';
import 'package:crasy/features/notifications/presentation/widgets/notifications_setting.dart';
import 'package:crasy/features/profile/presentation/widgets/delete_account.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// Le impostazioni del profilo: l'ingranaggio in alto a destra.
///
/// **Raccoglie le due voci che non si guardano mai e che devono restare
/// trovabili.** Privacy e cancellazione dell'account stavano in fondo alla
/// schermata, sotto le proprie foto: piccole, grigie, dopo una griglia che
/// cresce a ogni gara. Una porta che si allontana ogni volta che si vince non
/// e' una porta trovabile — ed e' un problema, perche' il GDPR chiede che
/// revocare un consenso sia facile quanto darlo, e cancellare l'account e' un
/// diritto che non deve costare una caccia al tesoro.
///
/// In alto a destra invece **stanno sempre nello stesso punto**, alla stessa
/// distanza dal pollice il primo giorno e dopo cento gare. Un tocco per aprire,
/// un tocco per scegliere: due, come prima, ma nessuno dei due e' uno scorrere
/// alla cieca fino in fondo.
///
/// **E ci sta anche "Esci"**, l'ultima voce normale prima di "Cancella
/// account". Stava in fondo al profilo, sotto tutte le foto: chi lo cercava
/// doveva scorrere fino alla fine, e chi scorreva le foto ci finiva sopra.
Future<void> showProfileSettings(BuildContext context) async {
  final scelta = await ModalSheet.show<_SettingsChoice>(
    context: context,
    builder: (sheetContext) => ModalSheet(
      title: 'IMPOSTAZIONI',
      confirmLabel: 'Chiudi',
      onConfirm: () => Navigator.of(sheetContext).pop(),
      child: _ProfileSettings(
        onPick: (voce) => Navigator.of(sheetContext).pop(voce),
      ),
    ),
  );

  // Il secondo foglio si apre **dopo** che il primo si e' chiuso, non sopra di
  // esso: due fogli impilati vogliono dire due tocchi su "Chiudi" per tornare
  // al profilo, e il secondo di quei tocchi nessuno se lo aspetta.
  if (scelta == null) {
    return;
  }

  // Fra l'apertura del primo foglio e la scelta puo' essere passato di tutto:
  // una disconnessione che riporta all'accesso, l'app chiusa e riaperta. Il
  // controllo va fatto **dopo** l'attesa, o si finisce a spingere una schermata
  // su un albero che non c'e' piu'.
  if (!context.mounted) {
    return;
  }

  await switch (scelta) {
    _SettingsChoice.inviti => context.push<void>(AppRoutes.invita),
    _SettingsChoice.notifiche => showNotificationsSetting(context),
    _SettingsChoice.privacy => showPrivacySettings(context),
    _SettingsChoice.blocked => showBlockedPeople(context),
    _SettingsChoice.deleteAccount => showDeleteAccount(context),
    _SettingsChoice.esci => ProviderScope.containerOf(
      context,
      listen: false,
    ).read(authActionControllerProvider.notifier).signOut(),
  };
}

enum _SettingsChoice {
  inviti,
  notifiche,
  privacy,
  blocked,
  esci,
  deleteAccount,
}

class _ProfileSettings extends StatelessWidget {
  const _ProfileSettings({required this.onPick});

  final void Function(_SettingsChoice scelta) onPick;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        // **Gli inviti stanno in cima.** Sono l'unica voce che si apre per
        // fare qualcosa invece che per sistemarla: il codice da mandare, e a
        // che punto e' la promozione, se ce n'e' una.
        _SettingsRow(
          label: 'Invita amici',
          note: 'Il tuo codice personale, da mandare a chi vuoi.',
          onTap: () => onPick(_SettingsChoice.inviti),
        ),
        Divider(color: palette.line, height: 1),
        // **Subito dopo, e non e' una questione di ordine alfabetico.**
        //
        // E' l'unica voce di questo foglio che ripara qualcosa di rotto: chi ha
        // le notifiche spente non lo sa — la campanella dentro l'app si riempie
        // lo stesso — e non ha nessun altro posto da cui accorgersene. Le altre
        // tre si cercano quando servono; questa deve farsi trovare.
        _SettingsRow(
          label: 'Notifiche',
          note:
              'Scegli cosa ti arriva sul telefono. E se non ti arriva niente, '
              'da qui si riaccendono.',
          onTap: () => onPick(_SettingsChoice.notifiche),
        ),
        Divider(color: palette.line, height: 1),
        _SettingsRow(
          label: 'Privacy e consensi',
          note:
              'Cosa hai accettato, cosa puoi togliere, e i documenti da '
              'rileggere.',
          onTap: () => onPick(_SettingsChoice.privacy),
        ),
        Divider(color: palette.line, height: 1),
        // **Il blocco si disfa da qui.** Se bloccare fosse definitivo la gente
        // non bloccherebbe: si tratterebbe come una denuncia invece che come
        // "adesso basta". Sapere che si torna indietro e' quello che rende il
        // comando usabile.
        _SettingsRow(
          label: 'Persone bloccate',
          note: 'Chi non vedi più. Da qui li puoi sbloccare.',
          onTap: () => onPick(_SettingsChoice.blocked),
        ),
        Divider(color: palette.line, height: 1),
        _SettingsRow(
          label: 'Esci',
          note: 'Torni all\'ingresso. Foto, soldi e livello restano dove sono.',
          onTap: () => onPick(_SettingsChoice.esci),
        ),
        Divider(color: palette.line, height: 1),
        // Staccata e rossa. **E' l'unica voce che non si disfa**, e deve
        // sembrarlo: in fila con le altre, prima o poi qualcuno la tocca al
        // posto di quella sopra.
        const SizedBox(height: AppSpacing.lg),
        _SettingsRow(
          label: 'Cancella account',
          note: 'Per sempre. Dentro c\'è scritto cosa sparisce e cosa resta.',
          danger: true,
          onTap: () => onPick(_SettingsChoice.deleteAccount),
        ),
      ],
    );
  }
}

class _SettingsRow extends StatelessWidget {
  const _SettingsRow({
    required this.label,
    required this.note,
    required this.onTap,
    this.danger = false,
  });

  final String label;

  /// La riga sotto: dice cosa si trova dall'altra parte.
  ///
  /// Serve perche' queste due porte si aprono una volta nella vita, e "privacy"
  /// da solo non dice se dentro c'e' un documento da leggere o un interruttore
  /// da spegnere.
  final String note;

  final VoidCallback onTap;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final texts = context.texts;
    final colore = danger ? palette.accent : palette.textPrimary;

    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: texts.titleMedium?.copyWith(color: colore),
                  ),
                  const SizedBox(height: AppSpacing.xxs),
                  Text(
                    note,
                    style: texts.bodySmall?.copyWith(
                      color: palette.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Icon(
              Icons.chevron_right_rounded,
              size: 20,
              color: palette.textFaint,
            ),
          ],
        ),
      ),
    );
  }
}
