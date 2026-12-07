import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;
import 'package:hibari_makmur/auth/auth_service.dart';
import 'package:hibari_makmur/auth/demo_auth_service.dart';
import 'package:hibari_makmur/data/app_state.dart';
import 'package:hibari_makmur/pages/transaksi_page.dart' show TransaksiFormDialog;
import 'package:hibari_makmur/data/pengguna_repo.dart';
import 'package:hibari_makmur/main.dart';
import 'package:hibari_makmur/models/models.dart';
import 'package:hibari_makmur/shell.dart';
import 'package:hibari_makmur/widgets/common.dart';
import 'package:hibari_makmur/utils/format.dart';

/// Tiruan tabel `pengguna` di Supabase untuk menguji halaman Pengguna.
class PenggunaRepoTiruan implements PenggunaRepo {
  final data = [
    Pengguna(
        id: '1', username: 'owner', email: 'owner@sinarsehati.id', nama: 'Pemilik', role: 'Owner',
        dibuatPada: DateTime(2026, 10, 1)),
    Pengguna(
        id: '2', username: 'fendy', email: 'fendy@x.id', nama: 'Fendy', role: 'Sales', aktif: false,
        dibuatPada: DateTime(2026, 10, 5)),
  ];
  String? tolak;

  @override
  Future<List<Pengguna>> semua() async => [for (final p in data) p];

  @override
  Future<void> ubah(String id,
      {required String nama, required String role, required bool aktif, List<String>? aksesMenu}) async {
    if (tolak != null) throw PostgrestException(message: tolak!);
    final p = data.firstWhere((e) => e.id == id);
    p
      ..nama = nama
      ..role = role
      ..aktif = aktif
      ..aksesMenu = aksesMenu;
  }

  @override
  Future<void> buat(
      {required String email,
      required String password,
      required String nama,
      required String role,
      List<String>? aksesMenu}) async {
    if (tolak != null) throw PostgrestException(message: tolak!);
    data.add(Pengguna(
        id: '${data.length + 1}', username: email.split('@').first, email: email, nama: nama, role: role,
        aksesMenu: aksesMenu, dibuatPada: DateTime(2026, 12, 7)));
  }

  final passwordBaru = <String, String>{};

  @override
  Future<void> gantiPassword(String id, String password) async {
    if (tolak != null) throw PostgrestException(message: tolak!);
    passwordBaru[id] = password;
  }
}

/// Menjalankan aplikasi (mode demo) dan login sebagai [email].
Future<(AppState, DemoAuthService)> bukaApp(WidgetTester tester,
    {String? email = DemoAuthService.emailDemo, Size size = const Size(1600, 1100)}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final state = AppState();
  final auth = DemoAuthService(state, jeda: Duration.zero);
  if (email != null) await auth.login(email, DemoAuthService.passwordDemo);
  await tester.pumpWidget(SinarSehatiApp(state: state, auth: auth));
  await tester.pumpAndSettle();
  return (state, auth);
}

void main() {
  for (final size in const [Size(1600, 1100), Size(800, 1000)]) {
    testWidgets('Semua halaman tampil tanpa error (${size.width.toInt()}px)', (tester) async {
      await bukaApp(tester, size: size);
      expect(find.text('Grafik Penjualan & Pembelian'), findsOneWidget);
      final nav = tester.widget<ShellNav>(find.byType(ShellNav));
      for (final m in menus) {
        nav.buka(m.label);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: m.label);
      }
    });
  }

  testWidgets('Dialog transaksi & form terbuka', (tester) async {
    await bukaApp(tester);
    final nav = tester.widget<ShellNav>(find.byType(ShellNav));
    for (final (menu, tombol) in [
      ('Penjualan', 'Transaksi Baru'),
      ('Pembelian', 'Transaksi Baru'),
      ('Data Barang', 'Tambah Barang'),
      ('Data Supplier', 'Tambah Supplier'),
      ('Pengguna', 'Tambah Pengguna'),
    ]) {
      nav.buka(menu);
      await tester.pumpAndSettle();
      await tester.tap(find.text(tombol));
      await tester.pumpAndSettle();
      // Form transaksi punya dua tombol: Simpan dan Simpan & Cetak; form
      // barang: Simpan dan Simpan & Tambah Lagi.
      final transaksi = menu == 'Penjualan' || menu == 'Pembelian';
      final duaTombol = transaksi || menu == 'Data Barang';
      expect(find.textContaining('Simpan'), duaTombol ? findsNWidgets(2) : findsOneWidget, reason: menu);
      if (transaksi) expect(find.text('Simpan & Cetak'), findsOneWidget, reason: menu);
      if (menu == 'Data Barang') expect(find.text('Simpan & Tambah Lagi'), findsOneWidget);
      expect(tester.takeException(), isNull, reason: menu);
      await tester.tap(find.text('Batal'));
      await tester.pumpAndSettle();
    }
  });

  testWidgets('Login lewat form (layar lebar & HP)', (tester) async {
    for (final size in const [Size(1400, 900), Size(400, 800)]) {
      await bukaApp(tester, email: null, size: size);
      expect(find.text('Selamat Datang di'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Password salah
      await tester.enterText(find.byType(TextFormField).at(0), DemoAuthService.emailDemo);
      await tester.enterText(find.byType(TextFormField).at(1), 'salah123');
      await tester.tap(find.text('Login'));
      await tester.pumpAndSettle();
      expect(find.text('Email atau password salah.'), findsOneWidget);

      // Password benar
      await tester.enterText(find.byType(TextFormField).at(1), DemoAuthService.passwordDemo);
      await tester.tap(find.text('Login'));
      await tester.pumpAndSettle();
      expect(find.text('Total Penjualan'), findsOneWidget);
    }
  });

  testWidgets('Halaman login tanpa Lupa password', (tester) async {
    await bukaApp(tester, email: null);
    expect(find.text('Lupa password?'), findsNothing);
    expect(find.textContaining('lupa password? Hubungi Owner'), findsOneWidget);
  });

  testWidgets('Halaman login tidak punya pendaftaran; akun dibuat Owner', (tester) async {
    final (state, auth) = await bukaApp(tester, email: null);
    expect(find.text('Daftar sekarang'), findsNothing);
    expect(find.textContaining('Hubungi Owner'), findsOneWidget);
    state.simpanPengguna(Pengguna(username: 'siti', nama: 'Siti Aminah', role: 'Sales', email: 'siti@contoh.id'));

    await auth.login('siti@contoh.id', DemoAuthService.passwordDemo);
    await tester.pumpAndSettle();
    // Sales tidak melihat menu khusus Owner/Admin
    Finder diSidebar(String t) => find.descendant(of: find.byType(Sidebar), matching: find.text(t));
    // Use case Salesman: kunjungan & pesanan, bukan transaksi penjualan.
    expect(diSidebar('Penjualan'), findsNothing);
    expect(diSidebar('Pesanan Sales'), findsOneWidget);
    expect(diSidebar('Pembelian'), findsNothing);
    expect(diSidebar('Retur'), findsNothing);
    expect(diSidebar('Pengaturan'), findsNothing);
    expect(diSidebar('Pengguna'), findsNothing);
    expect(diSidebar('Laba Kotor'), findsNothing);

    // Admin (use case): transaksi harian; data barang, pemasok, laporan,
    // pengaturan & pengguna khusus Pemilik.
    await auth.login('admin@sinarsehati.id', DemoAuthService.passwordDemo);
    await tester.pumpAndSettle();
    expect(diSidebar('Pembelian'), findsOneWidget);
    expect(diSidebar('Penjualan'), findsOneWidget);
    expect(diSidebar('Retur'), findsOneWidget);
    expect(diSidebar('Data Pelanggan'), findsOneWidget);
    for (final m in ['Data Barang', 'Data Supplier', 'Pengaturan', 'Laba Kotor', 'Laporan Penjualan', 'Pengguna']) {
      expect(diSidebar(m), findsNothing, reason: m);
    }
  });

  testWidgets('Akun nonaktif tidak bisa login', (tester) async {
    final s = AppState();
    final auth = DemoAuthService(s, jeda: Duration.zero);
    expect(() => auth.login('dewi@sinarsehati.id', DemoAuthService.passwordDemo), throwsA(anything));
  });

  testWidgets('Pembelian banyak supplier: supplier per barang, disimpan per supplier', (tester) async {
    final (state, _) = await bukaApp(tester);
    state.supplier
      ..add(Kontak(kode: 'SUP98', nama: 'PT UJI SATU', daerah: 'Medan'))
      ..add(Kontak(kode: 'SUP99', nama: 'PT UJI DUA', daerah: 'Binjai'));
    final b1 = state.barang[0]..kodeSupplier = 'SUP98';
    final b2 = state.barang[1]..kodeSupplier = 'SUP99';
    final nav = tester.widget<ShellNav>(find.byType(ShellNav));
    nav.buka('Pembelian');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Transaksi Baru'));
    await tester.pumpAndSettle();

    Future<void> pilih(String label, Barang b) async {
      await tester.enterText(find.widgetWithText(TextField, label), b.kode);
      await tester.pumpAndSettle();
      await tester.tap(find.text('${b.kode} — ${b.nama}').last);
      await tester.pumpAndSettle();
    }

    await pilih('Barang 1', b1);
    await pilih('Barang 2', b2);
    final sup = find.widgetWithText(TextField, 'Supplier');
    expect(tester.widget<TextField>(sup.at(0)).controller!.text, 'PT UJI SATU');
    expect(tester.widget<TextField>(sup.at(1)).controller!.text, 'PT UJI DUA');
    expect(find.textContaining('Disimpan jadi 2 pembelian'), findsOneWidget);

    await tester.tap(find.text('Simpan'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(state.pembelian, hasLength(2));
    final perSupplier = {for (final t in state.pembelian) t.pihak: t};
    expect(perSupplier['PT UJI SATU']!.items.single.kodeBarang, b1.kode);
    expect(perSupplier['PT UJI DUA']!.items.single.kodeBarang, b2.kode);
    expect(perSupplier['PT UJI DUA']!.daerah, 'Binjai');
  });

  testWidgets('Laporan Penjualan: cari pelanggan / barang menyaring daftar', (tester) async {
    final (state, _) = await bukaApp(tester);
    final b1 = state.barang.firstWhere((e) => e.stok > 5);
    final b2 = state.barang.lastWhere((e) => e.stok > 5 && e.kode != b1.kode);
    Transaksi jual(String pihak, Barang b) => Transaksi(
          kode: state.kodePenjualanBaru,
          tanggal: DateTime.now(),
          pihak: pihak,
          items: [ItemTransaksi(kodeBarang: b.kode, namaBarang: b.nama, satuan: b.satuan, qty: 1, harga: b.hargaJual)],
          status: 'Lunas',
        );
    expect(await state.tambahPenjualan(jual('TOKO MAJU', b1)), isNull);
    expect(await state.tambahPenjualan(jual('UMUM', b2)), isNull);
    final nav = tester.widget<ShellNav>(find.byType(ShellNav));
    nav.buka('Laporan Penjualan');
    await tester.pumpAndSettle();
    expect(find.text('PJ00001'), findsOneWidget);
    expect(find.text('PJ00002'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextField, 'Cari kode / pelanggan / sales / barang'), b2.nama);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(find.text('PJ00001'), findsNothing);
    expect(find.text('PJ00002'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Form penjualan: pelanggan bisa diketik, baris barang bertambah otomatis', (tester) async {
    final (state, _) = await bukaApp(tester);
    final nav = tester.widget<ShellNav>(find.byType(ShellNav));
    nav.buka('Penjualan');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Transaksi Baru'));
    await tester.pumpAndSettle();
    expect(find.text('Tambah Barang'), findsNothing);

    // Nama pelanggan lengkap → daerahnya terisi otomatis.
    TextField daerahField() => tester.widget<TextField>(find.widgetWithText(TextField, 'Daerah'));
    await tester.enterText(find.widgetWithText(TextField, 'Pelanggan'), 'toko maju');
    await tester.pumpAndSettle();
    expect(daerahField().controller!.text, 'Banda Aceh');

    // Ketik sebagian nama pelanggan lalu pilih dari daftar; daerah diganti manual.
    await tester.enterText(find.widgetWithText(TextField, 'Pelanggan'), 'umu');
    await tester.pumpAndSettle();
    await tester.tap(find.text('UMUM').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Daerah'), ' medan');
    await tester.pumpAndSettle();
    await tester.tapAt(Offset.zero); // tutup daftar saran
    await tester.pumpAndSettle();

    // Pilih barang di baris 1 → baris 2 muncul sendiri.
    final b = state.barang.firstWhere((e) => e.stok > 5);
    expect(find.widgetWithText(TextField, 'Barang 2'), findsNothing);
    await tester.enterText(find.widgetWithText(TextField, 'Barang 1'), b.nama);
    await tester.pumpAndSettle();
    await tester.tap(find.text('${b.kode} — ${b.nama}').last);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, 'Barang 2'), findsOneWidget);

    // Dialog cetak sistem tidak ada di tes, jadi cetak gagal; transaksi harus tetap tersimpan.
    await tester.tap(find.text('Simpan & Cetak'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.textContaining('tersimpan'), findsOneWidget);
    expect(state.penjualan, hasLength(1));
    expect(state.penjualan.single.pihak, 'UMUM');
    expect(state.penjualan.single.daerah, 'Medan');
    expect(state.penjualan.single.items.single.kodeBarang, b.kode);
  });

  testWidgets('Pelanggan baru dengan daerah, lalu laba kotor per daerah', (tester) async {
    final (state, _) = await bukaApp(tester);
    final nav = tester.widget<ShellNav>(find.byType(ShellNav));
    nav.buka('Data Pelanggan');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tambah Pelanggan'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'Nama Pelanggan'), 'TOKO SEJAHTERA');
    await tester.enterText(find.widgetWithText(TextFormField, 'Daerah / Kota'), '  medan ');
    await tester.pumpAndSettle();
    expect(find.text('Medan'), findsWidgets); // saran daerah muncul
    await tester.tap(find.text('Simpan'));
    await tester.pumpAndSettle();
    expect(state.cariKontak(false, 'TOKO SEJAHTERA')?.daerah, 'Medan');
    expect(state.daerahPihak(false, 'UMUM'), AppState.tanpaDaerah);

    nav.buka('Laba Kotor');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Per Daerah'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('Pengguna (database): Owner menyetujui akun & mengubah role', (tester) async {
    final (state, _) = await bukaApp(tester); // login sebagai owner@sinarsehati.id
    final repo = PenggunaRepoTiruan();
    state.penggunaRepo = repo;
    await state.muatPenggunaDariSupabase();
    final nav = tester.widget<ShellNav>(find.byType(ShellNav));
    nav.buka('Pengguna');
    await tester.pumpAndSettle();

    // Tabel lebar bisa digeser; geser dulu ke tombol yang dituju.
    Future<void> ketuk(Finder f) async {
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    expect(find.text('Tambah Pengguna'), findsOneWidget);
    expect(find.textContaining('1 akun belum aktif'), findsOneWidget);
    expect(find.text('fendy@x.id'), findsOneWidget);

    // Daftar dikelompokkan per role (Owner, Admin, Sales): Fendy (Sales) di bawah.
    // Setujui & jadikan Admin.
    await ketuk(find.byTooltip('Ubah').last);
    await tester.tap(find.byType(DropdownButtonFormField<String>).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Admin').last);
    await tester.pumpAndSettle();
    await ketuk(find.widgetWithText(SwitchListTile, 'Akun aktif'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Simpan'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(repo.data[1].role, 'Admin');
    expect(repo.data[1].aktif, isTrue);
    expect(state.pengguna.firstWhere((p) => p.id == '2').role, 'Admin');
    expect(find.textContaining('akun belum aktif'), findsNothing);

    // Akun sendiri (Owner, paling atas): role & status terkunci.
    await ketuk(find.byTooltip('Ubah').first);
    expect(find.textContaining('akun Anda sendiri'), findsOneWidget);
    expect(tester.widget<Switch>(find.byType(Switch)).onChanged, isNull);
    await tester.tap(find.text('Batal'));
    await tester.pumpAndSettle();

    // Penolakan dari database ditampilkan, perubahan tidak diterapkan.
    repo.tolak = 'Minimal harus ada satu Owner yang aktif.';
    await ketuk(find.byTooltip('Ubah').last);
    await ketuk(find.widgetWithText(SwitchListTile, 'Akun aktif'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Simpan'));
    await tester.pumpAndSettle();
    expect(find.text('Minimal harus ada satu Owner yang aktif.'), findsOneWidget);
    expect(repo.data[1].aktif, isTrue);    await tester.tap(find.text('Batal'));
    await tester.pumpAndSettle();
    repo.tolak = null;

    // Owner membuat akun Admin baru dengan ID (menjadi email @sinarsehati.id).
    await ketuk(find.text('Tambah Pengguna'));
    final f = find.descendant(of: find.byType(Dialog), matching: find.byType(TextFormField));
    await tester.enterText(f.at(0), 'Budi Admin');
    await tester.enterText(f.at(1), 'ADM01');
    await tester.enterText(f.at(2), 'rahasia1');
    await tester.enterText(f.at(3), 'rahasia1');
    await tester.tap(find.descendant(of: find.byType(Dialog), matching: find.byType(DropdownButtonFormField<String>)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Admin').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Simpan'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final baru = repo.data.last;
    expect(baru.email, 'adm01@sinarsehati.id');
    expect(baru.role, 'Admin');
    expect(state.penggunaDenganEmail('adm01@sinarsehati.id')?.nama, 'Budi Admin');

    // Owner mengganti password Budi (Admin terbaru, baris kedua) dari dialog Ubah.
    await ketuk(find.byTooltip('Ubah').at(1));
    await tester.enterText(find.widgetWithText(TextFormField, 'Password baru'), 'baru123');
    await tester.enterText(find.widgetWithText(TextFormField, 'Ulangi password baru'), 'baru123');
    await tester.tap(find.text('Simpan'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(repo.passwordBaru, {baru.id: 'baru123'});
  });

  testWidgets('Tambah penjualan mengurangi stok', (tester) async {
    final s = AppState();
    final b = s.barang.firstWhere((e) => e.stok > 10);
    final awal = b.stok;
    final err = await s.tambahPenjualan(Transaksi(
      kode: s.kodePenjualanBaru,
      tanggal: DateTime.now(),
      pihak: 'UMUM',
      items: [ItemTransaksi(kodeBarang: b.kode, namaBarang: b.nama, satuan: b.satuan, qty: 3, harga: b.hargaJual)],
      status: 'Lunas',
    ));
    expect(err, isNull);
    expect(b.stok, awal - 3);
    expect(
        await s.tambahPenjualan(Transaksi(
          kode: s.kodePenjualanBaru,
          tanggal: DateTime.now(),
          pihak: 'UMUM',
          items: [ItemTransaksi(kodeBarang: b.kode, namaBarang: b.nama, satuan: b.satuan, qty: 99999, harga: 1)],
          status: 'Lunas',
        )),
        isNotNull);
  });

  test('Supplier yang sudah dipakai pembelian tidak bisa dihapus', () async {
    final s = AppState();
    final dipakai = s.supplier.firstWhere((k) => s.pembelian.any((t) => t.pihak == k.nama),
        orElse: () => s.supplier.first);
    if (s.pembelian.any((t) => t.pihak == dipakai.nama)) {
      expect(await s.hapusKontak(true, dipakai.kode), contains('tidak bisa dihapus'));
      expect(s.supplier.any((k) => k.kode == dipakai.kode), isTrue);
    }
    // Supplier baru tanpa transaksi bisa dihapus; barangnya jadi tanpa supplier utama.
    final baru = Kontak(kode: 'SUP999', nama: 'SUPPLIER BARU');
    s.simpanKontak(true, baru);
    s.barang.first.kodeSupplier = 'SUP999';
    expect(await s.hapusKontak(true, 'SUP999'), isNull);
    expect(s.supplier.any((k) => k.kode == 'SUP999'), isFalse);
    expect(s.barang.first.kodeSupplier, isNull);
  });

  testWidgets('Tambah banyak barang dengan Simpan & Tambah Lagi', (tester) async {
    final (state, _) = await bukaApp(tester);
    final awal = state.barang.length;
    tester.widget<ShellNav>(find.byType(ShellNav)).buka('Data Barang');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tambah Barang').first);
    await tester.pumpAndSettle();

    for (final (i, nama) in ['BAUT UJI A', 'BAUT UJI B'].indexed) {
      await tester.enterText(find.widgetWithText(TextFormField, 'Nama Barang'), nama);
      await tester.enterText(find.widgetWithText(TextFormField, 'Harga Jual per ${AppState.satuanList.first}'), '${5000 + i}');
      await tester.tap(find.text('Simpan & Tambah Lagi'));
      await tester.pumpAndSettle();
      // Form tetap terbuka dan kosong untuk barang berikutnya.
      expect(find.text('Tambah Barang (${i + 1} sudah disimpan)'), findsOneWidget);
      expect(find.text(nama), findsNothing);
    }
    // Barang terakhir: Simpan biasa menutup form.
    await tester.enterText(find.widgetWithText(TextFormField, 'Nama Barang'), 'BAUT UJI C');
    await tester.enterText(find.widgetWithText(TextFormField, 'Harga Jual per ${AppState.satuanList.first}'), '5100');
    await tester.tap(find.text('Simpan'));
    await tester.pumpAndSettle();
    expect(find.textContaining('sudah disimpan'), findsNothing);

    expect(state.barang.length, awal + 3);
    final kode = [for (final n in ['BAUT UJI A', 'BAUT UJI B', 'BAUT UJI C']) state.barang.firstWhere((b) => b.nama == n).kode];
    expect(kode.toSet(), hasLength(3));
    expect(tester.takeException(), isNull);
  });

  test('Login boleh memakai ID sales: SLS01 menjadi sls01@sinarsehati.id', () {
    expect(emailDariLogin(' SLS01 '), 'sls01@sinarsehati.id');
    expect(emailDariLogin('Owner@SinarSehati.id'), 'owner@sinarsehati.id');
    expect(validasiEmailAtauId('SLS01'), isNull);
    expect(validasiEmailAtauId('owner@sinarsehati.id'), isNull);
    expect(validasiEmailAtauId('SL'), isNotNull);
    expect(validasiEmailAtauId(''), isNotNull);
  });

  testWidgets('Penjualan: tombol Simpan (tanpa cetak) menutup form', (tester) async {
    final (state, _) = await bukaApp(tester);
    tester.widget<ShellNav>(find.byType(ShellNav)).buka('Penjualan');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Transaksi Baru'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Pelanggan'), 'UMUM');
    await tester.pumpAndSettle();
    await tester.tapAt(Offset.zero);
    await tester.pumpAndSettle();
    final b = state.barang.firstWhere((e) => e.stok > 5);
    await tester.enterText(find.widgetWithText(TextField, 'Barang 1'), b.nama);
    await tester.pumpAndSettle();
    await tester.tap(find.text('${b.kode} — ${b.nama}').last);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(OutlinedButton, 'Simpan'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(state.penjualan, hasLength(1));
    expect(find.byType(TransaksiFormDialog), findsNothing);
    expect(find.textContaining('tersimpan'), findsOneWidget);
  });

  test('Kolom uang otomatis diberi titik ribuan', () {
    final f = RibuanFormatter();
    TextEditingValue ketik(String t) =>
        f.formatEditUpdate(TextEditingValue.empty, TextEditingValue(text: t, selection: TextSelection.collapsed(offset: t.length)));
    expect(ketik('3000').text, '3.000');
    expect(ketik('1250000').text, '1.250.000');
    expect(ketik('007500').text, '7.500');
    expect(ketik('').text, '');
    expect(parseAngka(ketik('48500').text), 48500);
    expect(teksRibuan(50900), '50.900');
  });

  testWidgets('Penerimaan barang: barang yang tidak datang tidak dicatat', (tester) async {
    final (state, _) = await bukaApp(tester);
    final a = state.barang[0], b = state.barang[1];
    final stokA = a.stok, stokB = b.stok;
    final sup = state.supplier.first.nama;
    ItemTransaksi item(Barang x) =>
        ItemTransaksi(kodeBarang: x.kode, namaBarang: x.nama, satuan: x.satuan, qty: 2, harga: 1000);
    expect(
        await state.simpanPesananPembelian(
            PesananPembelian(kode: 'PP00099', tanggal: DateTime.now(), supplier: sup, items: [item(a), item(b)])),
        isNull);
    final pp = state.pesananPembelian.last;
    tester.widget<ShellNav>(find.byType(ShellNav)).buka('Pesanan Pembelian');
    await tester.pumpAndSettle();
    final ctx = tester.element(find.byType(ShellNav));
    showDialog(context: ctx, builder: (_) => TransaksiFormDialog(penjualan: false, dariPesanan: pp));
    await tester.pumpAndSettle();

    // Barang kedua tidak datang: tekan ✕ (baris tetap terlihat, ditandai).
    final tombol = find.byTooltip('Barang tidak datang');
    expect(tombol, findsNWidgets(2));
    await tester.tap(tombol.last);
    await tester.pumpAndSettle();
    expect(find.textContaining('Barang tidak datang:'), findsOneWidget);
    expect(find.byTooltip('Batal (barang datang)'), findsOneWidget);
    await tester.tap(find.widgetWithText(OutlinedButton, 'Simpan'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    final t = state.pembelian.last;
    expect(t.items.map((i) => i.kodeBarang), [a.kode]);
    expect(state.cariBarang(a.kode)!.stok, stokA + 2);
    expect(state.cariBarang(b.kode)!.stok, stokB);
  });
}
