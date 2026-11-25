import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hibari_makmur/auth/demo_auth_service.dart';
import 'package:hibari_makmur/data/app_state.dart';
import 'package:hibari_makmur/main.dart';
import 'package:hibari_makmur/shell.dart';

import 'widget_test.dart' show PenggunaRepoTiruan, bukaApp;

List<String> _label(List<MenuEntry> m) => [for (final e in m) e.label];

void main() {
  group('menuUntuk', () {
    test('Tanpa pengaturan khusus memakai bawaan role', () {
      expect(_label(menuUntuk('Sales')), _label(menuUntuk('Sales', akses: null)));
      expect(menuUntuk('Owner').length, menus.length);
    });

    test('Akses khusus hanya menampilkan halaman yang dicentang, Home selalu ada', () {
      final m = _label(menuUntuk('Admin', akses: ['Penjualan', 'Laporan Penjualan']));
      expect(m, ['Home', 'Penjualan', 'Laporan Penjualan']);
      expect(_label(menuUntuk('Admin', akses: [])), ['Home']);
    });

    test('Owner bisa memberi Admin laporan Owner, tapi tidak menu Pengguna', () {
      final m = _label(menuUntuk('Admin', akses: ['Laba Kotor', 'Laporan Periodik', 'Pengguna']));
      expect(m, containsAll(['Laba Kotor', 'Laporan Periodik']));
      expect(m, isNot(contains('Pengguna')));
    });

    test('Sales tidak bisa diberi halaman di luar hak datanya', () {
      final m = _label(menuUntuk('Sales', akses: ['Pembelian', 'Data Barang', 'Laba Kotor', 'Penjualan']));
      expect(m, ['Home', 'Penjualan']);
    });

    test('Akses khusus Owner diabaikan: Owner selalu semua menu', () {
      expect(menuUntuk('Owner', akses: ['Home']).length, menus.length);
    });
  });

  testWidgets('Admin dengan akses khusus hanya melihat halaman yang dicentang', (tester) async {
    tester.view.physicalSize = const Size(1600, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final state = AppState();
    state.pengguna.firstWhere((p) => p.role == 'Admin').aksesMenu = ['Penjualan', 'Stok Barang'];
    final auth = DemoAuthService(state, jeda: Duration.zero);
    await auth.login('admin@sinarsehati.id', DemoAuthService.passwordDemo);
    await tester.pumpWidget(SinarSehatiApp(state: state, auth: auth));
    await tester.pumpAndSettle();

    final sidebar = find.byType(Sidebar);
    for (final ada in ['Home', 'Penjualan', 'Stok Barang']) {
      expect(find.descendant(of: sidebar, matching: find.text(ada)), findsOneWidget, reason: ada);
    }
    for (final tidak in ['Pembelian', 'Data Barang', 'Laporan Stok', 'Pengguna']) {
      expect(find.descendant(of: sidebar, matching: find.text(tidak)), findsNothing, reason: tidak);
    }
  });

  testWidgets('Owner mengatur halaman khusus untuk Admin di halaman Pengguna', (tester) async {
    final (state, _) = await bukaApp(tester);
    final repo = PenggunaRepoTiruan();
    repo.data[1]
      ..role = 'Admin'
      ..aktif = true;
    state.penggunaRepo = repo;
    await state.muatPenggunaDariSupabase();
    tester.widget<ShellNav>(find.byType(ShellNav)).buka('Pengguna');
    await tester.pumpAndSettle();

    // Daftar dikelompokkan per role: Owner di atas, Admin di bawahnya.
    final ubah = find.byTooltip('Ubah').last;
    await tester.ensureVisible(ubah);
    await tester.tap(ubah);
    await tester.pumpAndSettle();

    // Bawaan: centang terkunci sampai "atur khusus" dinyalakan.
    final pembelian = find.widgetWithText(CheckboxListTile, 'Pembelian');
    expect(tester.widget<CheckboxListTile>(pembelian).onChanged, isNull);
    await tester.tap(find.widgetWithText(SwitchListTile, 'Atur halaman khusus untuk orang ini'));
    await tester.pumpAndSettle();

    // Cabut Pembelian, beri Laba Kotor.
    await tester.ensureVisible(pembelian);
    await tester.tap(pembelian);
    await tester.pumpAndSettle();
    final laba = find.widgetWithText(CheckboxListTile, 'Laba Kotor');
    await tester.ensureVisible(laba);
    await tester.tap(laba);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Simpan'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    final akses = repo.data[1].aksesMenu!;
    expect(akses, contains('Laba Kotor'));
    expect(akses, isNot(contains('Pembelian')));
    expect(akses, contains('Penjualan'));
    expect(find.textContaining('Diatur khusus'), findsOneWidget);

    // Kembali ke bawaan role: tersimpan null.
    await tester.ensureVisible(ubah);
    await tester.tap(ubah);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(SwitchListTile, 'Atur halaman khusus untuk orang ini'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Simpan'));
    await tester.pumpAndSettle();
    expect(repo.data[1].aksesMenu, isNull);
  });
}
