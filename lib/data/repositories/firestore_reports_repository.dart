import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:latlong2/latlong.dart';

import '../../core/geo/geo_utils.dart';
import '../models/models.dart';
import 'reports_repository.dart';

/// [ReportsRepository] backed by Cloud Firestore (collection `reports`).
///
/// * Riders are anonymous: each install signs in with Firebase Anonymous
///   Auth and only its opaque `uid` is stored (LOPDP: no personal data).
/// * A report lives [ttl] (30 min): `expiresAt` is written on creation, the
///   query only returns non-expired documents and the stream re-filters
///   every 30 s so markers disappear on time.
/// * Votes: one per rider and report, kept in the `voters` map
///   (`uid → -1|0|1`) and summed into `votes` inside a transaction. The
///   security rules in `firestore.rules` enforce the same invariants.
class FirestoreReportsRepository implements ReportsRepository {
  /// Creates the repository.
  FirestoreReportsRepository({
    required FirebaseFirestore firestore,
    required FirebaseAuth auth,
    this.ttl = const Duration(minutes: 30),
    this.maxDocs = 300,
    DateTime Function()? clock,
  }) : _db = firestore,
       _auth = auth, // ignore: prefer_initializing_formals
       _clock = clock ?? DateTime.now;

  /// Firestore collection name.
  static const String collection = 'reports';

  /// Time to live of a report.
  final Duration ttl;

  /// Upper bound of documents read per snapshot (cost guard).
  final int maxDocs;

  final FirebaseFirestore _db;
  final FirebaseAuth _auth;
  final DateTime Function() _clock;

  CollectionReference<Map<String, Object?>> get _col =>
      _db.collection(collection);

  /// Signs in anonymously if needed and returns the rider uid.
  Future<String> _uid() async {
    final current = _auth.currentUser;
    if (current != null) return current.uid;
    final cred = await _auth.signInAnonymously();
    return cred.user!.uid;
  }

  /// Converts a Firestore document to a [UserReport] (null when invalid).
  static UserReport? fromDoc(DocumentSnapshot<Map<String, Object?>> doc) {
    final d = doc.data();
    if (d == null) return null;
    final lat = (d['lat'] as num?)?.toDouble();
    final lng = (d['lng'] as num?)?.toDouble();
    // createdAt is a server timestamp: null in the local echo of a pending
    // write, so fall back to "now" until the server value arrives.
    final created = (d['createdAt'] as Timestamp?)?.toDate() ?? DateTime.now();
    if (lat == null || lng == null) return null;
    return UserReport(
      id: doc.id,
      type: ReportType.fromJson(d['type']),
      lineId: d['lineId'] as String?,
      stopId: d['stopId'] as String?,
      position: LatLng(lat, lng),
      createdAt: created,
      votes: (d['votes'] as num?)?.toInt() ?? 0,
    );
  }

  /// The published security rules do not know [ReportType.noPasa].
  @override
  bool accepts(ReportType type) => type != ReportType.noPasa;

  @override
  bool get canVote => true;

  @override
  Stream<List<UserReport>> watchNearby(LatLng center, double radiusM) {
    late StreamController<List<UserReport>> controller;
    StreamSubscription<QuerySnapshot<Map<String, Object?>>>? sub;
    Timer? ticker;
    var latest = const <UserReport>[];

    void emit() {
      if (controller.isClosed) return;
      final now = _clock();
      controller.add(
        [
          for (final r in latest)
            if (now.difference(r.createdAt) < ttl &&
                r.votes > kHideReportAtVotes &&
                GeoUtils.haversine(center, r.position) <= radiusM)
              r,
        ]..sort((a, b) => b.createdAt.compareTo(a.createdAt)),
      );
    }

    controller = StreamController<List<UserReport>>(
      onListen: () async {
        try {
          await _uid();
        } on Object catch (e, st) {
          controller.addError(e, st);
          return;
        }
        sub = _col
            .where('expiresAt', isGreaterThan: Timestamp.fromDate(_clock()))
            .orderBy('expiresAt', descending: true)
            .limit(maxDocs)
            .snapshots()
            .listen((snap) {
              latest = [for (final doc in snap.docs) ?fromDoc(doc)];
              emit();
            }, onError: controller.addError);
        ticker = Timer.periodic(const Duration(seconds: 30), (_) => emit());
      },
      onCancel: () async {
        ticker?.cancel();
        await sub?.cancel();
      },
    );
    return controller.stream;
  }

  @override
  Future<void> submit(UserReport report) async {
    final uid = await _uid();
    final now = _clock();
    await _col.add({
      'type': report.type.key,
      if (report.lineId != null) 'lineId': report.lineId,
      if (report.stopId != null) 'stopId': report.stopId,
      'lat': report.position.latitude,
      'lng': report.position.longitude,
      'createdAt': FieldValue.serverTimestamp(),
      'expiresAt': Timestamp.fromDate(now.add(ttl)),
      'votes': 0,
      'voters': <String, Object?>{},
      'authorUid': uid,
    });
  }

  @override
  Future<void> vote(String id, int delta) async {
    final uid = await _uid();
    final ref = _col.doc(id);
    await _db.runTransaction((tx) async {
      final snap = await tx.get(ref);
      final data = snap.data();
      if (data == null) return;
      final voters = Map<String, Object?>.from(
        (data['voters'] as Map?)?.cast<String, Object?>() ?? const {},
      );
      final old = (voters[uid] as num?)?.toInt() ?? 0;
      final next = (old + delta).clamp(-1, 1);
      if (next == old) return;
      tx.update(ref, {
        'votes': FieldValue.increment(next - old),
        'voters.$uid': next,
      });
    });
  }
}
