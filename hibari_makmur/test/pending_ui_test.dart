import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hibari_makmur/auth/demo_auth_service.dart';
import 'package:hibari_makmur/data/app_state.dart';
import 'package:hibari_makmur/main.dart';
import 'package:hibari_makmur/pages/pesanan_sales_page.dart';
import 'package:hibari_makmur/shell.dart';

void main() {
  testWidgets('Tombol Pending di dialog proses menunda pesanan dan muncul di daftar pending', (tester) async {
    tester.view.physicalSize = const Size(1800, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final state = AppState();
    final auth = DemoAuthService(state, jeda: Duration.zero);
    await auth.login(DemoAuthService.emailDemo, DemoAuthService.passwordDemo);
    await tester.pumpWidget(SinarSehatiApp(state: state, auth: auth));
    await tester.pumpAndSettle();

    tester.widget<ShellNav>(find.byType(ShellNav)).buka('Pesanan Sales');
    await tester.pumpAndSettle();
    final p = state.pesananSales.firstWhere((x) => x.baru);
    final ctx = tester.element(find.byType(PesananSalesPage));
    prosesPesananDialog(ctx, p);
    await tester.pumpAndSettle();
    expect(find.text('Proses ${p.kode}'), findsOneWidget);
    await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text('Pending')));
    await tester.pumpAndSettle();
    expect(find.text('Alasan pending'), findsWidgets);
    await tester.enterText(find.widgetWithText(TextField, 'Alasan pending'), 'Stok kosong');
    await tester.tap(find.widgetWithText(FilledButton, 'Simpan Pending'));
    await tester.pumpAndSettle();
    final q = state.pesananSales.firstWhere((x) => x.kode == p.kode);
    expect(q.status, 'Pending');
    expect(find.textContaining('Pesanan Pending (1)'), findsOneWidget);
  });

  testWidgets('Centang barang pending saat proses lalu muncul di menu Pesanan Pending', (tester) async {
    tester.view.physicalSize = const Size(1800, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final state = AppState();
    final auth = DemoAuthService(state, jeda: Duration.zero);
    await auth.login(DemoAuthService.emailDemo, DemoAuthService.passwordDemo);
    await tester.pumpWidget(SinarSehatiApp(state: state, auth: auth));
    await tester.pumpAndSettle();

    tester.widget<ShellNav>(find.byType(ShellNav)).buka('Pesanan Sales');
    await tester.pumpAndSettle();
    final p = state.pesananSales.firstWhere((x) => x.baru && x.items.length > 1);
    for (final i in p.items) {
      state.cariBarang(i.kodeBarang)!.stok = 100000;
    }
    final nama = p.items.last.namaBarang;
    final ctx = tester.element(find.byType(PesananSalesPage));
    prosesPesananDialog(ctx, p);
    await tester.pumpAndSettle();
    final dialog = find.byType(AlertDialog);
    await tester.tap(find.descendant(of: dialog, matching: find.byType(Checkbox)).last);
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Alasan pending'), 'Barang belum datang');
    await tester.tap(find.descendant(of: dialog, matching: find.text('Proses sisanya')));
    await tester.pumpAndSettle();
    expect(p.status, 'Diproses');
    final sisa = state.pesananSales.firstWhere((x) => x.kodePesananAsal == p.kode);
    expect(sisa.items.single.namaBarang, nama);
    expect(sisa.alasanPending, 'Barang belum datang');

    tester.widget<ShellNav>(find.byType(ShellNav)).buka('Pesanan Pending');
    await tester.pumpAndSettle();
    expect(find.textContaining('${sisa.kode} (dari ${p.kode})'), findsOneWidget);
    expect(find.textContaining('Barang belum datang'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
