import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../models/customer.dart';
import '../models/plan.dart';
import '../models/app_settings.dart';

class FirestoreService {
  final FirebaseFirestore _db = FirebaseFirestore.instance;

  String? get _uid => FirebaseAuth.instance.currentUser?.uid;
  DocumentReference get _userDoc => _db.collection('users').doc(_uid);
  CollectionReference get _customersCol => _userDoc.collection('customers');
  CollectionReference get _plansCol => _userDoc.collection('plans');
  DocumentReference get _settingsDoc => _userDoc.collection('settings').doc('config');

  // ─── Settings ───

  Future<AppSettings> getSettings() async {
    final doc = await _settingsDoc.get();
    if (!doc.exists) return const AppSettings();
    return AppSettings.fromFirestore(doc);
  }

  Stream<AppSettings> settingsStream() {
    return _settingsDoc.snapshots().map((doc) {
      if (!doc.exists) return const AppSettings();
      return AppSettings.fromFirestore(doc);
    });
  }

  Future<void> saveSettings(AppSettings settings) async {
    await _settingsDoc.set(settings.toFirestore());
  }

  // ─── Customers ───

  Stream<List<Customer>> customersStream() {
    return _customersCol
        .where('active', isEqualTo: true)
        .orderBy('name')
        .snapshots()
        .map((snap) => snap.docs.map((d) => Customer.fromFirestore(d)).toList());
  }

  Future<List<Customer>> getCustomers() async {
    final snap = await _customersCol.where('active', isEqualTo: true).orderBy('name').get();
    return snap.docs.map((d) => Customer.fromFirestore(d)).toList();
  }

  Future<void> addCustomer(Customer customer) async {
    await _customersCol.doc(customer.id).set(customer.toFirestore());
  }

  Future<void> addCustomers(List<Customer> customers) async {
    final batch = _db.batch();
    for (final c in customers) {
      batch.set(_customersCol.doc(c.id), c.toFirestore());
    }
    await batch.commit();
  }

  Future<void> updateCustomer(Customer customer) async {
    await _customersCol.doc(customer.id).update(customer.toFirestore());
  }

  Future<void> deleteCustomer(String id) async {
    await _customersCol.doc(id).update({'active': false});
  }

  Future<void> deleteAllCustomers() async {
    final snap = await _customersCol.get();
    final batch = _db.batch();
    for (final doc in snap.docs) {
      batch.delete(doc.reference);
    }
    await batch.commit();
  }

  Future<int> customerCount() async {
    final snap = await _customersCol.where('active', isEqualTo: true).count().get();
    return snap.count ?? 0;
  }

  // ─── Plans ───

  Future<String> savePlan(Plan plan) async {
    final planRef = _plansCol.doc();
    await planRef.set(plan.toFirestore());

    // Save tours as subcollection
    final batch = _db.batch();
    for (final tour in plan.tours) {
      final tourRef = planRef.collection('tours').doc(tour.id);
      batch.set(tourRef, tour.toFirestore());
    }
    await batch.commit();

    return planRef.id;
  }

  Future<void> updateTourStop(String planId, String tourId, int stopIndex, bool checked) async {
    final tourRef = _plansCol.doc(planId).collection('tours').doc(tourId);
    final doc = await tourRef.get();
    if (!doc.exists) return;

    final data = doc.data() as Map<String, dynamic>;
    final stops = List<Map<String, dynamic>>.from(data['stops'] ?? []);
    if (stopIndex < stops.length) {
      stops[stopIndex]['checked'] = checked;
      stops[stopIndex]['checkedAt'] = checked ? Timestamp.now() : null;
      await tourRef.update({'stops': stops});
    }
  }

  Stream<List<Plan>> plansStream() {
    return _plansCol
        .orderBy('createdAt', descending: true)
        .snapshots()
        .asyncMap((snap) async {
      final plans = <Plan>[];
      for (final doc in snap.docs) {
        final toursSnap = await doc.reference.collection('tours').get();
        final tours = toursSnap.docs.map((t) => Tour.fromFirestore(t)).toList();
        plans.add(Plan.fromFirestore(doc, tours));
      }
      return plans;
    });
  }

  Future<Plan?> getPlan(String planId) async {
    final doc = await _plansCol.doc(planId).get();
    if (!doc.exists) return null;
    final toursSnap = await doc.reference.collection('tours').get();
    final tours = toursSnap.docs.map((t) => Tour.fromFirestore(t)).toList();
    return Plan.fromFirestore(doc, tours);
  }

  Future<List<Plan>> getPlans() async {
    final snap = await _plansCol.orderBy('createdAt', descending: true).get();
    final plans = <Plan>[];
    for (final doc in snap.docs) {
      final toursSnap = await doc.reference.collection('tours').get();
      final tours = toursSnap.docs.map((t) => Tour.fromFirestore(t)).toList();
      plans.add(Plan.fromFirestore(doc, tours));
    }
    return plans;
  }

  Future<void> deletePlan(String planId) async {
    final toursSnap = await _plansCol.doc(planId).collection('tours').get();
    final batch = _db.batch();
    for (final doc in toursSnap.docs) {
      batch.delete(doc.reference);
    }
    batch.delete(_plansCol.doc(planId));
    await batch.commit();
  }
}
