import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'auth/auth_service.dart';
import 'auth/demo_auth_service.dart';
import 'auth/login_page.dart';
import 'auth/supabase_auth_service.dart';
import 'config.dart';
import 'data/app_state.dart';
import 'data/barang_repo.dart';
import 'data/kontak_repo.dart';
import 'data/pengaturan_repo.dart';
import 'data/pengguna_repo.dart';
import 'data/realtime.dart';
import 'data/sales_repo.dart';
import 'data/transaksi_repo.dart';
import 'shell.dart';
import 'utils/foto.dart';
import 'utils/lokasi.dart';
import 'widgets/common.dart' show GeserTarik;
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final state = AppState()
    ..ambilLokasi = ambilLokasiPerangkat
    ..ambilFoto = ambilFotoKamera;
  final AuthService auth;
  if (Config.pakaiSupabase) {
    await Supabase.initialize(url: Config.supabaseUrl, publishableKey: Config.supabaseKey);
    auth = SupabaseAuthService();
    final db = Supabase.instance.client;
    state
      ..repo = BarangRepo(db)
      ..pelangganRepo = KontakRepo(db, 'pelanggan')
      ..supplierRepo = KontakRepo(db, 'supplier')
      ..pengaturanRepo = PengaturanRepo(db)
      ..transaksiRepo = TransaksiRepo(db)
      ..penggunaRepo = SupabasePenggunaRepo(db)
      ..salesRepo = SalesRepo(db);
    // Pengguna, supplier, dan kunjungan/pesanan contoh hanya untuk mode demo.
    state.pengguna.clear();
    state.supplier.clear();
    state.kunjungan.clear();
    state.pesananSales.clear();
    state.salesman.clear();
    state.pesananPembelian.clear();
    // Tabel di Supabase hanya boleh dibaca pengguna yang sudah login (RLS),
    // jadi semua data diambil sekali setelah login.
    // Setelah login juga memantau perubahan (Realtime): pesanan, check-in,
    // dan tagihan dari HP sales langsung muncul tanpa refresh.
    final realtime = PemantauRealtime(db, state);
    db.auth.onAuthStateChange.listen((e) {
      if (e.session != null &&
          (e.event == AuthChangeEvent.signedIn || e.event == AuthChangeEvent.initialSession)) {
        state.muatDariSupabase();
        realtime.mulai();
      } else if (e.event == AuthChangeEvent.signedOut) {
        realtime.berhenti();
      }
    });
  } else {
    auth = DemoAuthService(state);
  }
  runApp(SinarSehatiApp(state: state, auth: auth));
}

class SinarSehatiApp extends StatelessWidget {
  const SinarSehatiApp({super.key, required this.state, required this.auth});

  final AppState state;
  final AuthService auth;

  @override
  Widget build(BuildContext context) {
    return AuthScope(
      auth: auth,
      child: AppScope(
        state: state,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          title: 'Sinar Sehati',
          theme: buildTheme(),
          // Tanpa scrollbar: gulir dengan menekan & menarik (mouse juga).
          scrollBehavior: const GeserTarik(),
          home: const AuthGate(),
        ),
      ),
    );
  }
}

class AuthGate extends StatelessWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context) {
    final auth = AuthScope.of(context);
    if (auth.menyiapkan) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final user = auth.user;
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 250),
      child: user == null
          ? const LoginPage(key: ValueKey('login'))
          : HomeShell(key: ValueKey(user.email), role: user.role, akses: user.aksesMenu),
    );
  }
}
