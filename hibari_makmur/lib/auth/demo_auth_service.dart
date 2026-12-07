import '../data/app_state.dart';
import 'auth_service.dart';

/// Login tanpa backend. Profil (nama, role, aktif) diambil dari menu Pengguna
/// di [AppState]; password disimpan di memori dan hilang saat aplikasi ditutup.
///
/// Akun demo — semua memakai password `admin123`:
///   owner@sinarsehati.id (Owner)
///   admin@sinarsehati.id (Admin)
///   sales@sinarsehati.id (Sales)
class DemoAuthService extends AuthService {
  DemoAuthService(this.data, {this.jeda = const Duration(milliseconds: 400)}) {
    for (final p in data.pengguna) {
      if (p.email.isNotEmpty) _password[p.email.toLowerCase()] = passwordDemo;
    }
  }

  static const emailDemo = 'owner@sinarsehati.id';
  static const passwordDemo = 'admin123';

  final AppState data;

  /// Jeda buatan agar indikator loading terlihat seperti memanggil server.
  final Duration jeda;
  final _password = <String, String>{};
  AuthUser? _user;

  @override
  AuthUser? get user => _user;

  @override
  bool get isDemo => true;

  Future<void> _jeda() async {
    if (jeda > Duration.zero) await Future.delayed(jeda);
  }

  @override
  Future<void> login(String email, String password) async {
    await _jeda();
    final e = email.trim().toLowerCase();
    final p = data.penggunaDenganEmail(e);
    if (p == null || (_password[e] ?? passwordDemo) != password) {
      throw const AuthGagal('Email atau password salah.');
    }
    if (!p.aktif) throw const AuthGagal('Akun ini dinonaktifkan. Hubungi admin.');
    _user = AuthUser(email: e, nama: p.nama, role: p.role, aksesMenu: p.aksesMenu);
    notifyListeners();
  }

  @override
  Future<void> logout() async {
    _user = null;
    notifyListeners();
  }
}
