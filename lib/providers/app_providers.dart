import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../main.dart' show firebaseAvailable;
import '../models/customer.dart';
import '../models/plan.dart';
import '../models/app_settings.dart';
import '../services/vrp_solver.dart';
import '../services/firestore_service.dart';
import '../services/local_storage_service.dart';

final firestoreServiceProvider = Provider<FirestoreService>((ref) {
  return FirestoreService();
});

// ─── Settings ───
final settingsProvider = StateNotifierProvider<SettingsNotifier, AppSettings>((ref) {
  return SettingsNotifier(ref);
});

class SettingsNotifier extends StateNotifier<AppSettings> {
  final Ref _ref;

  SettingsNotifier(this._ref) : super(const AppSettings()) {
    _load();
  }

  Future<void> _load() async {
    // Lokal zuerst (schnell), dann Firestore (aktuell)
    try {
      final local = await LocalStorageService.loadSettings();
      if (local != null && mounted) state = local;
    } catch (_) {}

    if (firebaseAvailable) {
      try {
        final remote = await _ref.read(firestoreServiceProvider).getSettings();
        if (mounted) {
          state = remote;
          LocalStorageService.saveSettings(remote);
        }
      } catch (_) {}
    }
  }

  Future<void> update(AppSettings settings) async {
    final hadPlan = _ref.read(currentPlanProvider).value != null;
    state = settings;
    if (hadPlan) {
      _ref.read(needsReplanProvider.notifier).state = true;
    }
    // Parallel speichern: lokal + Firestore
    LocalStorageService.saveSettings(settings);
    if (firebaseAvailable) {
      try {
        await _ref.read(firestoreServiceProvider).saveSettings(settings);
      } catch (_) {}
    }
  }
}

// ─── Customers ───
final customersProvider = StateNotifierProvider<CustomersNotifier, AsyncValue<List<Customer>>>((ref) {
  return CustomersNotifier(ref);
});

class CustomersNotifier extends StateNotifier<AsyncValue<List<Customer>>> {
  final Ref _ref;
  List<Customer> _customers = [];

  CustomersNotifier(this._ref) : super(const AsyncValue.loading()) {
    _load();
  }

  Future<void> _load() async {
    // Lokal zuerst
    try {
      _customers = await LocalStorageService.loadCustomers();
      if (_customers.isNotEmpty && mounted) {
        state = AsyncValue.data(List.from(_customers));
      }
    } catch (_) {}

    // Dann Firestore
    if (firebaseAvailable) {
      try {
        final remote = await _ref.read(firestoreServiceProvider).getCustomers();
        _customers = remote;
        if (mounted) state = AsyncValue.data(List.from(_customers));
        LocalStorageService.saveCustomers(_customers);
      } catch (_) {
        // Firestore fehlgeschlagen — lokale Daten behalten
        if (mounted && state is AsyncLoading) {
          state = AsyncValue.data(List.from(_customers));
        }
      }
    } else {
      if (mounted && state is AsyncLoading) {
        state = AsyncValue.data(List.from(_customers));
      }
    }
  }

  void _markReplan() {
    if (_ref.read(currentPlanProvider).value != null) {
      _ref.read(needsReplanProvider.notifier).state = true;
    }
  }

  void _saveLocally() {
    LocalStorageService.saveCustomers(_customers);
  }

  Future<void> refresh() async {
    await _load();
  }

  Future<void> addCustomers(List<Customer> customers) async {
    _customers.addAll(customers);
    state = AsyncValue.data(List.from(_customers));
    _markReplan();
    _saveLocally();
    if (firebaseAvailable) {
      try {
        await _ref.read(firestoreServiceProvider).addCustomers(customers);
      } catch (_) {}
    }
  }

  Future<void> deleteCustomer(String id) async {
    _customers.removeWhere((c) => c.id == id);
    state = AsyncValue.data(List.from(_customers));
    _markReplan();
    _saveLocally();
    if (firebaseAvailable) {
      try {
        await _ref.read(firestoreServiceProvider).deleteCustomer(id);
      } catch (_) {}
    }
  }

  Future<void> deleteAll() async {
    _customers.clear();
    state = const AsyncValue.data([]);
    _markReplan();
    _saveLocally();
    if (firebaseAvailable) {
      try {
        await _ref.read(firestoreServiceProvider).deleteAllCustomers();
      } catch (_) {}
    }
  }

  Future<void> updateCustomer(Customer customer) async {
    final idx = _customers.indexWhere((c) => c.id == customer.id);
    if (idx >= 0) _customers[idx] = customer;
    state = AsyncValue.data(List.from(_customers));
    _markReplan();
    _saveLocally();
    if (firebaseAvailable) {
      try {
        await _ref.read(firestoreServiceProvider).updateCustomer(customer);
      } catch (_) {}
    }
  }
}

// ─── Current Plan ───
final currentPlanProvider = StateNotifierProvider<PlanNotifier, AsyncValue<Plan?>>((ref) {
  return PlanNotifier(ref);
});

class PlanNotifier extends StateNotifier<AsyncValue<Plan?>> {
  final Ref _ref;

  PlanNotifier(this._ref) : super(const AsyncValue.loading()) {
    _loadLatestPlan();
  }

  Future<void> _loadLatestPlan() async {
    // Lokal zuerst
    try {
      final local = await LocalStorageService.loadPlan();
      if (local != null && mounted) {
        state = AsyncValue.data(local);
      }
    } catch (_) {}

    // Dann Firestore
    if (firebaseAvailable) {
      try {
        final plans = await _ref.read(firestoreServiceProvider).getPlans();
        if (mounted) {
          final plan = plans.isNotEmpty ? plans.first : null;
          state = AsyncValue.data(plan);
          if (plan != null) LocalStorageService.savePlan(plan);
        }
      } catch (_) {
        if (mounted && state is AsyncLoading) {
          state = const AsyncValue.data(null);
        }
      }
    } else {
      if (mounted && state is AsyncLoading) {
        state = const AsyncValue.data(null);
      }
    }
  }

  Future<void> solve({
    required List<Customer> customers,
    required AppSettings settings,
    void Function(String)? onProgress,
  }) async {
    state = const AsyncValue.loading();
    try {
      final result = await VrpSolver.solve(
        customers: customers,
        settings: settings,
        onProgress: onProgress,
      );

      var plan = Plan(
        id: '',
        name: 'Plan ${DateTime.now().toString().substring(0, 16)}',
        createdAt: DateTime.now(),
        distanceMode: result.usedOSRM ? 'osrm' : 'haversine',
        totalDistKm: result.totalDistKm,
        totalLoadKg: result.totalLoadKg,
        truckCapacityKg: settings.truckCapacityKg,
        customerCount: customers.length,
        tourCount: result.tours.length,
        dayCount: result.dayCount,
        tours: result.tours,
      );

      // Firestore speichern
      if (firebaseAvailable) {
        try {
          final fs = _ref.read(firestoreServiceProvider);
          final planId = await fs.savePlan(plan);
          final saved = await fs.getPlan(planId);
          if (saved != null) plan = saved;
        } catch (_) {}
      }

      // Lokal speichern
      LocalStorageService.savePlan(plan);

      state = AsyncValue.data(plan);
    } catch (e, st) {
      state = AsyncValue.error(e, st);
    }
  }

  void updateStopChecked(String tourId, int stopIndex, bool checked) {
    final plan = state.value;
    if (plan == null) return;

    final tours = List<Tour>.from(plan.tours);
    final tourIdx = tours.indexWhere((t) => t.id == tourId);
    if (tourIdx < 0) return;

    final tour = tours[tourIdx];
    if (stopIndex < tour.stops.length) {
      tour.stops[stopIndex].checked = checked;
      tour.stops[stopIndex].checkedAt = checked ? DateTime.now() : null;
    }

    final updatedPlan = Plan(
      id: plan.id,
      name: plan.name,
      createdAt: plan.createdAt,
      status: plan.status,
      distanceMode: plan.distanceMode,
      totalDistKm: plan.totalDistKm,
      totalLoadKg: plan.totalLoadKg,
      truckCapacityKg: plan.truckCapacityKg,
      customerCount: plan.customerCount,
      tourCount: plan.tourCount,
      dayCount: plan.dayCount,
      tours: tours,
    );
    state = AsyncValue.data(updatedPlan);

    // Lokal speichern
    LocalStorageService.savePlan(updatedPlan);

    // Firestore speichern
    if (firebaseAvailable && plan.id.isNotEmpty) {
      try {
        _ref.read(firestoreServiceProvider).updateTourStop(plan.id, tourId, stopIndex, checked);
      } catch (_) {}
    }
  }

  void clear() {
    state = const AsyncValue.data(null);
    LocalStorageService.clearPlan();
  }
}

// ─── Plan History ───
final _isDesktop = defaultTargetPlatform == TargetPlatform.windows ||
    defaultTargetPlatform == TargetPlatform.linux ||
    defaultTargetPlatform == TargetPlatform.macOS;

final planHistoryProvider = StreamProvider<List<Plan>>((ref) {
  if (!firebaseAvailable) return Stream.value([]);
  final fs = ref.watch(firestoreServiceProvider);
  // Firestore snapshots crash on Desktop — use Future-based polling instead
  if (_isDesktop) {
    final controller = StreamController<List<Plan>>();
    () async {
      try {
        controller.add(await fs.getPlans());
      } catch (_) {
        controller.add([]);
      }
    }();
    ref.onDispose(controller.close);
    return controller.stream;
  }
  return fs.plansStream();
});

// ─── UI State ───
final selectedDayProvider = StateProvider<int?>((ref) => null);
final selectedTourProvider = StateProvider<String?>((ref) => null);
final optimizingStatusProvider = StateProvider<String?>((ref) => null);
final tabIndexProvider = StateProvider<int>((ref) => 0);
final needsReplanProvider = StateProvider<bool>((ref) => false);
