import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:movilidad_uio/data/providers.dart';

void main() {
  const recreo = LatLng(-0.2526, -78.5222);
  const epn = LatLng(-0.2105, -78.4891); // ~5.9 km from El Recreo

  late FakeFirebaseFirestore db;
  late MockFirebaseAuth auth;
  late FirestoreReportsRepository repo;

  UserReport report(LatLng p, {ReportType type = ReportType.lleno}) =>
      UserReport(
        id: 'local',
        type: type,
        position: p,
        createdAt: DateTime.now(),
        lineId: 'metro_l1',
      );

  setUp(() {
    db = FakeFirebaseFirestore();
    auth = MockFirebaseAuth(); // signed out: repo must sign in anonymously
    repo = FirestoreReportsRepository(firestore: db, auth: auth);
  });

  test('submit stores an anonymous, expiring report', () async {
    await repo.submit(report(recreo));
    final docs = (await db.collection('reports').get()).docs;
    expect(docs, hasLength(1));
    final d = docs.single.data();
    expect(d['type'], 'lleno');
    expect(d['lineId'], 'metro_l1');
    expect(d['votes'], 0);
    expect(d['voters'], isEmpty);
    expect(d['authorUid'], auth.currentUser!.uid);
    final expires = (d['expiresAt'] as Timestamp).toDate();
    expect(
      expires.difference(DateTime.now()).inMinutes,
      inInclusiveRange(29, 30),
    );
    expect(d.keys, isNot(contains('comment')));
  });

  test('watchNearby filters by radius and hides expired reports', () async {
    await repo.submit(report(recreo));
    await repo.submit(report(epn, type: ReportType.demora));
    // An expired report written directly.
    await db.collection('reports').add({
      'type': 'desvio',
      'lat': recreo.latitude,
      'lng': recreo.longitude,
      'createdAt': Timestamp.fromDate(
        DateTime.now().subtract(const Duration(minutes: 40)),
      ),
      'expiresAt': Timestamp.fromDate(
        DateTime.now().subtract(const Duration(minutes: 10)),
      ),
      'votes': 0,
      'voters': <String, Object?>{},
      'authorUid': 'x',
    });

    final near = await repo.watchNearby(recreo, 2000).first;
    expect(near.map((r) => r.type), [ReportType.lleno]);

    final wide = await repo.watchNearby(recreo, 10000).first;
    expect(wide.map((r) => r.type).toSet(), {
      ReportType.lleno,
      ReportType.demora,
    });
  });

  test('votes: one per user, switchable and retractable', () async {
    await repo.submit(report(recreo));
    final id = (await db.collection('reports').get()).docs.single.id;
    Future<Map<String, Object?>> doc() async =>
        (await db.collection('reports').doc(id).get()).data()!;
    final uid = auth.currentUser!.uid;

    await repo.vote(id, 1);
    expect((await doc())['votes'], 1);
    await repo.vote(id, 1); // already +1: no double counting
    expect((await doc())['votes'], 1);
    await repo.vote(id, -2); // switch to -1
    expect((await doc())['votes'], -1);
    expect(((await doc())['voters'] as Map)[uid], -1);
    await repo.vote(id, 1); // retract
    expect((await doc())['votes'], 0);
  });

  test('reports refuted by the community (votes <= -3) are hidden', () async {
    await repo.submit(report(recreo));
    final id = (await db.collection('reports').get()).docs.single.id;
    await db.collection('reports').doc(id).update({'votes': -3});
    expect(await repo.watchNearby(recreo, 2000).first, isEmpty);
    await db.collection('reports').doc(id).update({'votes': -2});
    expect(await repo.watchNearby(recreo, 2000).first, hasLength(1));
  });

  test('fromDoc tolerates pending server timestamp', () async {
    final ref = await db.collection('reports').add({
      'type': 'paso_bus',
      'lat': recreo.latitude,
      'lng': recreo.longitude,
    });
    final r = FirestoreReportsRepository.fromDoc(await ref.get());
    expect(r, isNotNull);
    expect(r!.type, ReportType.pasoBus);
  });
}
