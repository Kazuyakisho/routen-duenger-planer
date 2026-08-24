import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'firebase_options.dart';
import 'theme/app_theme.dart';
import 'screens/home_screen.dart';
import 'screens/auth_screen.dart';

/// true = Firebase ist verfuegbar, false = Offline-Modus
bool firebaseAvailable = false;

bool get _isDesktop =>
    defaultTargetPlatform == TargetPlatform.windows ||
    defaultTargetPlatform == TargetPlatform.linux ||
    defaultTargetPlatform == TargetPlatform.macOS;

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Firestore-Plugin crasht auf Desktop (non-platform-thread channel messages)
  // → Desktop laeuft komplett im Offline-Modus mit lokaler Persistenz
  if (!_isDesktop) {
    try {
      await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform,
      );
      firebaseAvailable = true;
    } catch (e) {
      debugPrint('Firebase init fehlgeschlagen — Offline-Modus: $e');
    }
  } else {
    debugPrint('Desktop erkannt — Offline-Modus (Firestore nicht unterstuetzt)');
  }

  runApp(const ProviderScope(child: DuengerPlanerApp()));
}

class DuengerPlanerApp extends StatelessWidget {
  const DuengerPlanerApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Duenger-Lieferplaner',
      theme: AppTheme.darkTheme,
      debugShowCheckedModeBanner: false,
      home: const _AuthGate(),
    );
  }
}

class _AuthGate extends StatelessWidget {
  const _AuthGate();

  @override
  Widget build(BuildContext context) {
    // Kein Firebase → direkt zur App (Offline-Modus)
    if (!firebaseAvailable) {
      return const HomeScreen();
    }

    return StreamBuilder<User?>(
      stream: FirebaseAuth.instance.authStateChanges(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Scaffold(
            backgroundColor: AppColors.background,
            body: Center(child: CircularProgressIndicator(color: AppColors.primary)),
          );
        }
        if (snapshot.hasData) {
          return const HomeScreen();
        }
        return const AuthScreen();
      },
    );
  }
}
