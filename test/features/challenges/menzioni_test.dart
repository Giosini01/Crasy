import 'package:crasy/features/challenges/domain/menzioni.dart';
import 'package:flutter_test/flutter_test.dart';

/// **Chi proporre dopo la chiocciola.** Con la sola `@` tutti gli amici, ogni
/// lettera in piu' stringe dall'inizio del nome; fuori chi scrive e chi ha
/// bloccato.
void main() {
  final amici = [
    (userId: 'u3', username: 'zeno'),
    (userId: 'u1', username: 'Martina'),
    (userId: 'u2', username: 'marco'),
    (userId: 'io', username: 'mestesso'),
    (userId: 'u4', username: 'bloccato'),
    (userId: 'u1', username: 'Martina'),
  ];

  List<String> nomi(String prefisso) => [
    for (final m in amiciDaProporre(
      amici: amici,
      prefisso: prefisso,
      io: 'io',
      bloccati: {'u4'},
    ))
      m.username,
  ];

  test('con la sola chiocciola, tutti gli amici in ordine alfabetico', () {
    expect(nomi(''), ['marco', 'Martina', 'zeno']);
  });

  test('ogni lettera stringe, senza badare alle maiuscole', () {
    expect(nomi('mar'), ['marco', 'Martina']);
    expect(nomi('MART'), ['Martina']);
    expect(nomi('x'), isEmpty);
  });

  test('gli altri non ripetono chi e\' gia\' fra gli amici', () {
    final proposti = amiciDaProporre(amici: amici, prefisso: 'ma', io: 'io');
    final altri = altriDaProporre(
      trovati: [
        (userId: 'u2', username: 'marco'),
        (userId: 'u9', username: 'mattia'),
        (userId: 'io', username: 'mestesso'),
      ],
      amici: proposti,
      io: 'io',
    );

    expect([for (final m in altri) m.username], ['mattia']);
    expect(altri.single.amico, isFalse);
    expect(proposti.first.amico, isTrue);
  });
}
