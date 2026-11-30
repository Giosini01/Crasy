import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:crasy/features/profile/data/mappers/user_profile_mapper.dart';
import 'package:crasy/features/profile/domain/entities/contact_settings.dart';
import 'package:crasy/features/profile/domain/entities/user_profile.dart';
import 'package:crasy/features/profile/domain/repositories/user_profile_repository.dart';
import 'package:firebase_storage/firebase_storage.dart';

class FirestoreUserProfileRepository implements UserProfileRepository {
  FirestoreUserProfileRepository(this._firestore, this._storage);

  final FirebaseFirestore _firestore;
  final FirebaseStorage _storage;

  CollectionReference<Map<String, dynamic>> get _users =>
      _firestore.collection('users');

  @override
  Future<void> uploadPhoto({
    required String userId,
    required Uint8List bytes,
    String? contentType,
  }) async {
    // Percorso fisso: la foto profilo e' una sola, e sovrascriverla evita di
    // accumulare tutti i ritratti passati a ogni cambio.
    final storagePath = 'profiles/$userId/photo.jpg';
    final reference = _storage.ref(storagePath);

    await reference.putData(
      bytes,
      SettableMetadata(contentType: contentType ?? 'image/jpeg'),
    );

    await _users.doc(userId).update({
      'photoUrl': await reference.getDownloadURL(),
      'photoStoragePath': storagePath,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  @override
  Future<void> createUserProfile(UserProfile profile) {
    return _users.doc(profile.id).set(UserProfileMapper.toCreateMap(profile));
  }

  @override
  Future<UserProfile?> getCurrentUserProfile(String userId) async {
    return _mapSnapshot(await _users.doc(userId).get());
  }

  @override
  Future<void> updateUserProfile(UserProfile profile) {
    return _users
        .doc(profile.id)
        .update(UserProfileMapper.toUpdateMap(profile));
  }

  @override
  Stream<UserProfile?> watchCurrentUserProfile(String userId) {
    return _users.doc(userId).snapshots().map(_mapSnapshot);
  }

  @override
  Future<Set<String>> takenUsernames(List<String> candidates) async {
    final cercati = candidates.take(30).toList();

    if (cercati.isEmpty) {
      return const {};
    }

    // `whereIn` accetta trenta valori per volta: qui ne arrivano cinque, e il
    // taglio sopra e' li' perche' un domani non ci arrivino trentuno senza che
    // nessuno se ne accorga.
    final trovati = await _users.where('username', whereIn: cercati).get();

    return {
      for (final documento in trovati.docs)
        (documento.data()['username'] as String? ?? '').toLowerCase(),
    };
  }

  @override
  Future<void> markTutorialSeen(String userId) {
    return _users.doc(userId).update({
      'tutorialSeen': true,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  @override
  Future<void> markPermissionsSeen(String userId) {
    return _users.doc(userId).update({
      'permissionsSeen': true,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  @override
  Future<void> markContactsPromptSeen(String userId) {
    return _users.doc(userId).update({
      'contactsPromptSeen': true,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  @override
  Future<void> savePhone({
    required String userId,
    required String phone,
  }) async {
    // **Il numero non sta nel profilo, e questa e' la riga che lo decide.**
    //
    // Il profilo lo puo' leggere chiunque abbia fatto l'accesso — deve, perche'
    // e' fatto per essere guardato. Dentro c'era anche il numero di telefono, e
    // questo voleva dire che chiunque avesse l'app poteva scaricarsi i numeri
    // di tutti gli iscritti: non un attacco, una lettura.
    //
    // Qui si scrivono due cose in posti diversi. Nel profilo resta **solo che
    // il numero e' stato verificato**, che e' quello che serve alle schermate
    // per sapere se lasciar passare. Il numero vero va nel sottodocumento
    // privato, dove arriva solo il proprietario e il server.
    // **Un numero vuoto non e' un numero verificato.**
    //
    // Prima il muro si apriva guardando se la stringa nel profilo era piena,
    // quindi una stringa vuota lo teneva chiuso da sola. Ora si apre con un
    // si' o no scritto qui: se questa riga non ci fosse, salvare il vuoto
    // scriverebbe `phoneVerified: true` e il muro si aprirebbe su un profilo
    // senza numero — lo stesso difetto di prima, girato al contrario.
    if (phone.isEmpty) {
      throw ArgumentError.value(phone, 'phone', 'Il numero manca');
    }

    final lotto = _firestore.batch();

    lotto.update(_users.doc(userId), {
      'phoneVerified': true,
      // Il campo vecchio si toglie mentre si scrive quello nuovo: finche'
      // resta li', tutto questo lavoro non serve a niente.
      'phone': FieldValue.delete(),
      'updatedAt': FieldValue.serverTimestamp(),
    });

    lotto.set(_contatto(userId), {
      'phone': phone,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    await lotto.commit();
  }

  @override
  Future<void> saveFindableByPhone({
    required String userId,
    required bool findable,
  }) {
    // Sta accanto al numero, non nel profilo: e' la preferenza **su quel
    // numero**, e il server che aggiorna l'indice deve poterli leggere insieme.
    // Scrivere questo documento fa scattare `aggiornaIndiceRubrica`, ed e' li'
    // che il numero entra nell'indice o ne esce.
    return _contatto(userId).set({
      'findableByPhone': findable,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  /// I dati di contatto: il numero, e se ci si vuole far trovare con quello.
  DocumentReference<Map<String, dynamic>> _contatto(String userId) =>
      _users.doc(userId).collection('private').doc('contatto');

  @override
  Stream<ContactSettings> watchContactSettings(String userId) {
    return _contatto(userId).snapshots().map((documento) {
      final dati = documento.data() ?? const <String, dynamic>{};

      return ContactSettings(
        phone: dati['phone'] as String? ?? '',
        findableByPhone: dati['findableByPhone'] as bool? ?? true,
      );
    });
  }

  @override
  Future<void> saveConsent({
    required String userId,
    required String version,
    required bool marketing,
    String origine = 'dentro-l-app',
  }) async {
    final user = _users.doc(userId);
    final letto = await user.get();
    final dati = letto.data();
    final scelta = marketing || (dati?['marketingConsent'] as bool? ?? false);

    // Documento nuovo a ogni volta, mai lo stesso riscritto: revocare un
    // consenso **non cancella** quello dato prima. Il registro deve poter
    // rispondere anche a "cosa aveva accettato in quel momento", non solo a
    // "cosa accetta adesso". L'ora la mette il server, e le regole non
    // accettano nient'altro: una firma con una data scelta da chi firma non
    // dimostra niente.
    final batch = _firestore.batch()
      ..set(user.collection('consents').doc(), {
        'kind': 'legale',
        'version': version,
        'marketing': scelta,
        'origine': origine,
        'at': FieldValue.serverTimestamp(),
      });

    // Le due scritture partono insieme: o si registrano tutte e due, o
    // nessuna. Un profilo che dice "accettato" senza la riga corrispondente nel
    // registro e' peggio di nessuna delle due — sembra a posto e non lo e'.
    //
    // **Chi si e' appena registrato un profilo non ce l'ha ancora**, e chi non
    // ha finito l'onboarding non passerebbe dalle regole: per loro c'e' solo la
    // riga, e la ricopia l'onboarding. Vedi [findLegalAcceptance].
    if (letto.exists && dati?['birthDate'] != null) {
      batch.update(user, {
        'legalVersion': version,
        'legalAcceptedAt': FieldValue.serverTimestamp(),
        'marketingConsent': scelta,
        // Il consenso alla profilazione non esiste piu', e nemmeno quello che
        // ne restava. Le righe vecchie del registro restano dove sono.
        'profilingConsent': FieldValue.delete(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    }

    await batch.commit();
  }

  @override
  Future<void> saveMarketingChoice({
    required String userId,
    required bool marketing,
  }) {
    final user = _users.doc(userId);

    return (_firestore.batch()
          ..update(user, {
            'marketingConsent': marketing,
            'updatedAt': FieldValue.serverTimestamp(),
          })
          ..set(user.collection('consents').doc(), {
            'kind': 'marketing',
            'marketing': marketing,
            'at': FieldValue.serverTimestamp(),
          }))
        .commit();
  }

  @override
  Future<({bool marketing})?> findLegalAcceptance({
    required String userId,
    required String version,
  }) async {
    final righe = await _users
        .doc(userId)
        .collection('consents')
        .where('kind', isEqualTo: 'legale')
        .where('version', isEqualTo: version)
        .limit(1)
        .get();

    if (righe.docs.isEmpty) {
      return null;
    }

    return (marketing: righe.docs.first.data()['marketing'] as bool? ?? false);
  }

  @override
  Future<void> eraseUserData(String userId) async {
    final user = _users.doc(userId);

    // **Ogni pezzo per conto suo, e un errore non ferma gli altri.**
    //
    // Una cancellazione a blocco unico che si interrompe a meta' lascia la
    // persona con meta' dei dati cancellati e l'account ancora in piedi: il
    // peggiore dei mondi. Qui ogni pezzo che riesce e' un pezzo in meno, e
    // quello che non riesce si riprova alla prossima.
    // **`private` c'e' dentro, e prima non c'era.** Li' stanno il numero di
    // telefono e i dati per il bonifico: cancellare l'account lasciandoli
    // indietro vuol dire promettere l'oblio e tenersi il codice fiscale.
    // **E i telefoni.** Senza, il recapito restava sotto un account che non
    // esiste piu', e le regole lasciano cancellarlo solo finche' si e' dentro:
    // questo e' l'ultimo momento in cui si puo'.
    for (final collezione in [
      'notifications',
      'votes',
      'friendRequests',
      'following',
      'private',
      'devices',
      // **E chi aveva bloccato.** Il segno del blocco non serve piu' a nessuno
      // quando chi l'ha messo se ne va.
      'blocked',
    ]) {
      await _eraseCollection(user.collection(collezione));
    }

    // Le amicizie vanno tolte **da tutte e due le parti**: sparire lasciando il
    // proprio nome nell'elenco degli altri non e' andarsene.
    final amici = await user.collection('friends').get();

    for (final amico in amici.docs) {
      await _tryDelete(_users.doc(amico.id).collection('friends').doc(userId));
      await _tryDelete(amico.reference);
    }

    // Le partecipazioni: si prova a cancellarle tutte, e le regole lasciano
    // passare solo quelle delle gare gia' finite. Non e' una svista — e'
    // scritto li' apposta, ed e' il motivo per cui qui non si controlla niente:
    // il controllo che conta sta dalla parte del database, non di questo ciclo.
    final partecipazioni = await _firestore
        .collectionGroup('entries')
        .where('userId', isEqualTo: userId)
        .limit(200)
        .get();

    for (final partecipazione in partecipazioni.docs) {
      await _tryDelete(partecipazione.reference);
    }

    try {
      await _storage.ref('profiles/$userId/photo.jpg').delete();
    } on Object {
      // Chi non ha mai messo una foto profilo non ha niente da cancellare, e
      // non e' un errore: e' il caso normale.
    }

    // **Il portafoglio, prima del profilo.** Le regole lo lasciano cancellare
    // solo vuoto, e il profilo solo a portafoglio vuoto o gia' cancellato: con
    // dei soldi dentro restano tutti e due dove sono.
    await _tryDelete(_firestore.collection('portafogli').doc(userId));

    await _tryDelete(user);
  }

  Future<void> _eraseCollection(
    CollectionReference<Map<String, dynamic>> collezione,
  ) async {
    final documenti = await collezione.limit(300).get();

    for (final documento in documenti.docs) {
      await _tryDelete(documento.reference);
    }
  }

  Future<void> _tryDelete(DocumentReference<Map<String, dynamic>> riferimento) {
    return riferimento.delete().catchError((Object _) {});
  }

  UserProfile? _mapSnapshot(DocumentSnapshot<Map<String, dynamic>> snapshot) {
    final data = snapshot.data();

    if (!snapshot.exists || data == null) {
      return null;
    }

    return UserProfileMapper.fromFirestore(snapshot.id, data);
  }
}
