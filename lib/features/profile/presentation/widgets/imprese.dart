import 'package:crasy/core/services/share/share_entry.dart';
import 'package:crasy/core/theme/app_palette.dart';
import 'package:crasy/core/theme/app_radius.dart';
import 'package:crasy/core/theme/app_spacing.dart';
import 'package:crasy/core/utils/app_money.dart';
import 'package:crasy/core/widgets/media_frame.dart';
import 'package:crasy/features/challenges/domain/entities/challenge.dart';
import 'package:crasy/features/challenges/domain/entities/media_kind.dart';
import 'package:crasy/features/payments/domain/prize_ledger.dart';
import 'package:crasy/features/profile/presentation/widgets/trophy_card.dart';
import 'package:flutter/material.dart';

/// **Le imprese: le foto che hanno vinto, in cima al profilo.**
///
/// Le vittorie c'erano gia' — nella mensola FIGURINE, sotto i numeri, dopo il
/// portafoglio e il livello, dietro una linguetta da toccare. Chi apriva un
/// profilo vedeva prima tutto il resto, e la cosa di cui una persona va piu'
/// fiera su CRASY stava a meta' pagina.
///
/// Qui salgono: **una striscia che si scorre col dito**, la foto grande, il
/// premio in rosso sotto, e un tocco apre la figurina con tutta la storia.
/// Accanto al titolo quante e quanto, e — sul proprio profilo — il tasto per
/// mandare in giro l'ultima. Senza vittorie la striscia non c'e': un
/// riquadro vuoto in cima al profilo direbbe "non hai mai vinto" a chi si e'
/// appena iscritto.
///
/// **Le ultime cinque, e le altre a un tocco.** La striscia e' un assaggio:
/// "vedi tutte" apre un foglio che si scorre con tutte le figurine, ed e' il
/// posto dove sono finite quelle che prima stavano nella mensola FIGURINE.
class ImpreseStrip extends StatelessWidget {
  const ImpreseStrip({required this.vinte, required this.mie, super.key});

  /// Le gare vinte.
  final List<Challenge> vinte;

  /// Se e' il proprio profilo: cambia il titolo, e c'e' il tasto per
  /// condividere.
  final bool mie;

  /// Quante se ne vedono nella striscia.
  static const int quanteInStriscia = 5;

  static const double _largo = 132;

  @override
  Widget build(BuildContext context) {
    final recenti = dallaPiuRecente(vinte);
    final conFoto = [
      for (final gara in recenti)
        if (gara.winnerMediaUrl.isNotEmpty) gara,
    ].take(quanteInStriscia).toList();

    if (conFoto.isEmpty) {
      return const SizedBox.shrink();
    }

    final palette = context.palette;
    final texts = context.texts;
    final incassati = vinte.fold<int>(
      0,
      (somma, gara) => somma + PrizeLedger.payoutCents(gara.prizeCents),
    );
    final ultima = conFoto.first;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.page),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      mie ? 'LE TUE IMPRESE' : 'LE SUE IMPRESE',
                      style: texts.labelSmall?.copyWith(
                        color: palette.accent,
                        letterSpacing: 1.2,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [
                        vinte.length == 1
                            ? '1 vittoria'
                            : '${vinte.length} vittorie',
                        if (incassati > 0)
                          '${AppMoney.format(incassati)} vinti',
                      ].join(' · '),
                      style: texts.bodySmall?.copyWith(
                        color: palette.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              if (mie && (ultima.winnerEntryId ?? '').isNotEmpty)
                IconButton(
                  tooltip: 'Condividi l’ultima vittoria',
                  icon: Icon(
                    Icons.ios_share_rounded,
                    size: 20,
                    color: palette.textPrimary,
                  ),
                  onPressed: () => ShareEntry.send(
                    context,
                    challengeId: ultima.id,
                    entryId: ultima.winnerEntryId!,
                    challengeTitle: ultima.title,
                    authorName: ultima.winnerUsername,
                    ended: true,
                  ),
                ),
              TextButton(
                onPressed: () =>
                    mostraTutteLeVittorie(context, vinte: vinte, mie: mie),
                child: Text(
                  'VEDI TUTTE',
                  style: texts.labelSmall?.copyWith(
                    color: palette.textPrimary,
                    letterSpacing: 1.1,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        SizedBox(
          height: _largo * 5 / 4 + 44,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.page),
            itemCount: conFoto.length,
            separatorBuilder: (_, _) => const SizedBox(width: AppSpacing.sm),
            itemBuilder: (context, indice) {
              final gara = conFoto[indice];

              return GestureDetector(
                onTap: () =>
                    showTrophy(context, challenge: gara, kind: TrophyKind.won),
                behavior: HitTestBehavior.opaque,
                child: SizedBox(
                  width: _largo,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Stack(
                        children: [
                          MediaFrame(
                            url: gara.winnerMediaUrl,
                            video: gara.winnerMediaKind == MediaKind.video,
                            muted: true,
                            radius: AppRadius.lg,
                          ),
                          Positioned(
                            top: 6,
                            left: 6,
                            child: Container(
                              padding: const EdgeInsets.all(5),
                              decoration: BoxDecoration(
                                color: palette.background,
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                Icons.emoji_events_rounded,
                                size: 14,
                                color: palette.accent,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        gara.prizeCents > 0
                            ? AppMoney.format(
                                PrizeLedger.payoutCents(gara.prizeCents),
                              )
                            : 'Vinta',
                        style: texts.titleSmall?.copyWith(
                          color: palette.accent,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      Text(
                        gara.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: texts.labelSmall?.copyWith(
                          color: palette.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// Le gare vinte dalla piu' recente: e' l'ordine in cui si raccontano.
List<Challenge> dallaPiuRecente(List<Challenge> vinte) =>
    [...vinte]..sort((a, b) => b.endsAt.compareTo(a.endsAt));

/// **Tutte le vittorie, in una finestra grande quasi quanto lo schermo.** Si
/// apre da "vedi tutte" e dal numero VINTE, e dentro le figurine si scorrono
/// col dito. Si chiude con la X o toccando fuori. Ogni figurina si apre con un
/// tocco, come sempre.
///
/// **Era un quadrato, e non bastava**: largo quanto lo schermo e alto
/// altrettanto, su un telefono ci stavano due figurine e un terzo delle due
/// dopo. Una finestra che si apre per mostrare "tutte" e ne mostra due e' un
/// buco della serratura. Adesso prende tutta l'altezza, meno un margine per
/// capire che e' una finestra e si puo' chiudere toccando fuori.
Future<void> mostraTutteLeVittorie(
  BuildContext context, {
  required List<Challenge> vinte,
  required bool mie,
}) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black54,
    builder: (finestra) => _TutteLeVittorie(vinte: vinte, mie: mie),
  );
}

class _TutteLeVittorie extends StatelessWidget {
  const _TutteLeVittorie({required this.vinte, required this.mie});

  final List<Challenge> vinte;
  final bool mie;

  /// La misura su cui sono disegnate le figurine, come in `TrophyGrid`: si
  /// costruiscono a questa larghezza e poi si riducono intere.
  static const double _misuraDiDisegno = 168;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final texts = context.texts;
    final schermo = MediaQuery.sizeOf(context);
    final ordinate = dallaPiuRecente(vinte);
    final incassati = vinte.fold<int>(
      0,
      (somma, gara) => somma + PrizeLedger.payoutCents(gara.prizeCents),
    );

    // **Larga quanto lo schermo, alta quanto lo schermo**, con un margine
    // attorno e fuori dalle zone di sistema (tacca, barra in basso). Su un
    // tablet la larghezza si ferma a 560 punti: oltre, due colonne di figurine
    // diventano due poster.
    final bordi = MediaQuery.paddingOf(context);
    final larghezza = [
      schermo.width - AppSpacing.md * 2,
      560.0,
    ].reduce((a, b) => a < b ? a : b);
    final altezza =
        schermo.height - bordi.top - bordi.bottom - AppSpacing.lg * 2;

    return Center(
      child: Material(
        color: palette.background,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        clipBehavior: Clip.antiAlias,
        child: SizedBox(
          width: larghezza,
          height: altezza,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.md,
                  AppSpacing.sm,
                  AppSpacing.xs,
                  AppSpacing.xs,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            mie ? 'LE TUE VITTORIE' : 'LE SUE VITTORIE',
                            style: texts.labelSmall?.copyWith(
                              color: palette.accent,
                              letterSpacing: 1.2,
                            ),
                          ),
                          Text(
                            [
                              vinte.length == 1
                                  ? '1 vittoria'
                                  : '${vinte.length} vittorie',
                              if (incassati > 0)
                                '${AppMoney.format(incassati)} vinti',
                            ].join(' · '),
                            style: texts.titleSmall,
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Chiudi',
                      onPressed: () => Navigator.of(context).pop(),
                      icon: Icon(
                        Icons.close_rounded,
                        color: palette.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
              Divider(color: palette.line, height: 1),
              Expanded(
                child: ordinate.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(AppSpacing.lg),
                          child: Text(
                            mie
                                ? 'Qui finiscono le missioni che vinci: la '
                                      'foto resta, con quanto ti ha fatto '
                                      'incassare.'
                                : 'Non ha ancora vinto niente.',
                            textAlign: TextAlign.center,
                            style: texts.bodyMedium?.copyWith(
                              color: palette.textSecondary,
                            ),
                          ),
                        ),
                      )
                    : GridView.builder(
                        padding: const EdgeInsets.all(AppSpacing.sm),
                        gridDelegate:
                            const SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 2,
                              crossAxisSpacing: AppSpacing.sm,
                              mainAxisSpacing: AppSpacing.sm,
                              childAspectRatio: TrophyFront.ratio,
                            ),
                        itemCount: ordinate.length,
                        itemBuilder: (context, indice) {
                          final gara = ordinate[indice];

                          return GestureDetector(
                            onTap: () => showTrophy(
                              context,
                              challenge: gara,
                              kind: TrophyKind.won,
                            ),
                            behavior: HitTestBehavior.opaque,
                            child: FittedBox(
                              fit: BoxFit.contain,
                              child: SizedBox(
                                width: _misuraDiDisegno,
                                child: TrophyFront(
                                  challenge: gara,
                                  kind: TrophyKind.won,
                                ),
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
