import 'package:flutter/material.dart';

import '../auth/auth_service.dart';
import '../data/app_state.dart';
import '../models/models.dart';
import '../shell.dart' show MenuEntry, menuBisaDiatur, menuUntuk, menuWajib;
import '../theme.dart';
import '../utils/format.dart';
import '../widgets/common.dart';

class PenggunaPage extends StatefulWidget {
  const PenggunaPage({super.key});

  @override
  State<PenggunaPage> createState() => _PenggunaPageState();
}

class _PenggunaPageState extends State<PenggunaPage> {
  /// Urutan role di daftar: Pemilik (Owner), Admin, lalu Sales.
  static const urutanRole = ['Owner', 'Admin', 'Sales'];
  static const semuaRole = 'Semua Role';
  String filterRole = semuaRole;

  static String _hakAkses(Pengguna p) {
    if (p.role == 'Owner') return 'Semua menu';
    final daftar = menuUntuk(p.role, akses: p.aksesMenu).map((m) => m.label).join(', ');
    return p.aksesMenu == null ? daftar : 'Diatur khusus: $daftar';
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    // Dengan Supabase, daftar ini adalah akun asli; tanpa itu (mode demo)
    // masih data contoh di memori.
    final db = s.penggunaRepo != null;
    final emailSaya = AuthScope.read(context).user?.email.toLowerCase();

    int posisi(String role) {
      final i = urutanRole.indexOf(role);
      return i < 0 ? urutanRole.length : i;
    }

    final daftar = [
      for (final p in s.pengguna)
        if (filterRole == semuaRole || p.role == filterRole) p,
    ];
    // Dikelompokkan per role (Owner, Admin, Sales); dalam satu role akun yang
    // belum aktif di atas, lalu yang terbaru.
    daftar.sort((a, b) {
      final r = posisi(a.role).compareTo(posisi(b.role));
      if (r != 0) return r;
      if (db && a.aktif != b.aktif) return a.aktif ? 1 : -1;
      if (db) return (b.dibuatPada ?? DateTime(2000)).compareTo(a.dibuatPada ?? DateTime(2000));
      return 0;
    });
    final jumlahRole = {for (final r in urutanRole) r: s.pengguna.where((p) => p.role == r).length};
    final belumAktif = daftar.where((p) => !p.aktif).length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeader(
          title: 'Pengguna',
          subtitle: db
              ? 'Buat akun Owner, Admin, dan Sales serta atur aksesnya'
              : 'Kelola akun yang dapat mengakses aplikasi',
          actions: [
            if (db)
              OutlinedButton.icon(
                onPressed: s.muatPenggunaDariSupabase,
                icon: const Icon(Icons.refresh, size: 18),
                label: const Text('Muat Ulang'),
              ),
            FilledButton.icon(
              onPressed: () => showDialog(context: context, builder: (_) => PenggunaFormDialog(database: db)),
              icon: const Icon(Icons.person_add_alt),
              label: const Text('Tambah Pengguna'),
            ),
          ],
        ),
        if (db && s.errorPengguna != null)
          _Banner(
            warna: AppColors.red,
            ikon: Icons.cloud_off_outlined,
            teks: s.errorPengguna!,
            aksi: TextButton(onPressed: s.muatPenggunaDariSupabase, child: const Text('Coba lagi')),
          ),
        if (db && belumAktif > 0)
          _Banner(
            warna: AppColors.orange,
            ikon: Icons.hourglass_top_rounded,
            teks: '$belumAktif akun belum aktif: akun baru yang menunggu persetujuan, atau akun yang '
                'dinonaktifkan. Klik ✏ lalu nyalakan "Akun aktif" supaya orangnya bisa login.',
          ),
        SectionCard(
          title: 'Daftar Pengguna (${daftar.length})',
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Wrap(spacing: 12, runSpacing: 12, crossAxisAlignment: WrapCrossAlignment.center, children: [
              FilterDropdown(
                width: 200,
                value: filterRole,
                items: const [semuaRole, ...urutanRole],
                onChanged: (v) => setState(() => filterRole = v),
              ),
              Text(
                [for (final r in urutanRole) '${r == 'Owner' ? 'Pemilik' : r}: ${jumlahRole[r]}'].join('  ·  '),
                style: const TextStyle(color: AppColors.muted),
              ),
            ]),
            const SizedBox(height: 12),
            SimpleTable(
            emptyText: db ? 'Belum ada pengguna.' : 'Belum ada data',
            columns: [
              kol('No'),
              if (!db) kol('Username'),
              kol('Email'),
              kol('Nama Lengkap'),
              kol('Role'),
              kol('Hak Akses'),
              if (db) kol('Terdaftar'),
              kol('Status'),
              kol('Aksi'),
            ],
            rows: [
              for (final (i, p) in daftar.indexed)
                DataRow(cells: [
                  sel('${i + 1}'),
                  if (!db) sel(p.username),
                  sel(p.email.isEmpty ? '-' : p.email),
                  sel(p.nama),
                  sel(p.role),
                  selPanjang(_hakAkses(p), lebar: 380),
                  if (db) sel(p.dibuatPada == null ? '-' : tgl(p.dibuatPada!)),
                  DataCell(StatusBadge(p.aktif ? 'Aktif' : 'Nonaktif')),
                  DataCell(Row(mainAxisSize: MainAxisSize.min, children: [
                    AksiButton(
                      icon: Icons.edit_outlined,
                      tooltip: 'Ubah',
                      color: AppColors.blue,
                      onPressed: () => showDialog(
                          context: context,
                          builder: (_) => PenggunaFormDialog(
                                pengguna: p,
                                database: db,
                                akunSaya: db && p.email.toLowerCase() == emailSaya,
                              )),
                    ),
                    // Akun asli di Supabase tidak dihapus dari aplikasi; cukup dinonaktifkan.
                    if (!db)
                      AksiButton(
                        icon: Icons.delete_outline,
                        tooltip: 'Hapus',
                        color: AppColors.red,
                        onPressed: () async {
                          if (p.role == 'Owner' && s.pengguna.where((e) => e.role == 'Owner').length == 1) {
                            toast(context, 'Minimal harus ada satu Owner.', error: true);
                            return;
                          }
                          if (p.email == AuthScope.read(context).user?.email) {
                            toast(context, 'Tidak bisa menghapus akun yang sedang dipakai.', error: true);
                            return;
                          }
                          if (!await konfirmasi(context, 'Hapus pengguna ${p.username}?')) return;
                          s.hapusPengguna(p.username);
                        },
                      ),
                  ])),
                ]),
            ],
          ),
          ]),
        ),
      ],
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({required this.warna, required this.ikon, required this.teks, this.aksi});

  final Color warna;
  final IconData ikon;
  final String teks;
  final Widget? aksi;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: warna.withValues(alpha: 0.08),
        border: Border.all(color: warna.withValues(alpha: 0.35)),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(children: [
        Icon(ikon, color: warna),
        const SizedBox(width: 10),
        Expanded(child: Text(teks)),
        ?aksi,
      ]),
    );
  }
}

class PenggunaFormDialog extends StatefulWidget {
  const PenggunaFormDialog({super.key, this.pengguna, this.database = false, this.akunSaya = false});

  final Pengguna? pengguna;

  /// true: mengubah akun asli di Supabase (hanya nama, role, status).
  final bool database;

  /// true: ini akun yang sedang login; role dan status dikunci supaya Owner
  /// tidak mengunci dirinya sendiri.
  final bool akunSaya;

  @override
  State<PenggunaFormDialog> createState() => _PenggunaFormDialogState();
}

class _PenggunaFormDialogState extends State<PenggunaFormDialog> {
  final _form = GlobalKey<FormState>();
  late final username = TextEditingController(text: widget.pengguna?.username);
  late final nama = TextEditingController(text: widget.pengguna?.nama);
  late final email = TextEditingController(text: widget.pengguna?.email);
  final password = TextEditingController();
  final ulangPassword = TextEditingController();
  late String role = widget.pengguna?.role ?? 'Sales';
  late bool aktif = widget.pengguna?.aktif ?? true;

  /// Halaman yang dicentang Owner; null = ikut bawaan role.
  late List<String>? akses = widget.pengguna?.aksesMenu;
  bool menyimpan = false;

  void _gantiRole(String? v) {
    if (v == null || v == role) return;
    setState(() {
      role = v;
      // Pilihan halaman role lama belum tentu cocok untuk role baru.
      akses = null;
    });
  }

  /// Daftar yang disimpan: null kalau Owner (selalu semua menu).
  List<String>? get _aksesDisimpan => role == 'Owner' ? null : akses;
  String? error;

  @override
  void dispose() {
    username.dispose();
    nama.dispose();
    email.dispose();
    password.dispose();
    ulangPassword.dispose();
    super.dispose();
  }

  Future<void> _simpanDb(AppState s) async {
    if (!_form.currentState!.validate()) return;
    final p = widget.pengguna!;
    setState(() {
      menyimpan = true;
      error = null;
    });
    final pwBaru = password.text;
    final e = await s.ubahPenggunaDb(Pengguna(
      id: p.id,
      username: p.username,
      email: p.email,
      nama: nama.text.trim(),
      role: role,
      aktif: aktif,
      dibuatPada: p.dibuatPada,
      aksesMenu: _aksesDisimpan,
    ));
    // Password hanya diganti kalau kolom password baru diisi.
    final ePw = e != null || pwBaru.isEmpty ? null : await s.gantiPasswordDb(p.id!, pwBaru);
    if (!mounted) return;
    if (e != null || ePw != null) {
      setState(() {
        menyimpan = false;
        error = e ?? 'Data tersimpan, tapi password gagal diganti: $ePw';
      });
      return;
    }
    toast(context, pwBaru.isEmpty ? 'Perubahan ${p.email} tersimpan' : 'Perubahan & password baru ${p.email} tersimpan');
    Navigator.pop(context);
  }

  Future<void> _tambahDb(AppState s) async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      menyimpan = true;
      error = null;
    });
    final login = emailDariLogin(email.text);
    final e = await s.tambahPenggunaDb(
      email: login,
      password: password.text,
      nama: nama.text.trim(),
      role: role,
      aksesMenu: _aksesDisimpan,
    );
    if (!mounted) return;
    if (e != null) {
      setState(() {
        menyimpan = false;
        error = e;
      });
      return;
    }
    toast(context, 'Akun $login berhasil dibuat');
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.read(context);
    if (widget.database && widget.pengguna == null) return _bangunTambahDb(s);
    if (widget.database) return _bangunDb(s);
    return FormDialog(
      title: widget.pengguna == null ? 'Tambah Pengguna' : 'Ubah Pengguna',
      maxWidth: 520,
      onSave: () {
        if (!_form.currentState!.validate()) return;
        s.simpanPengguna(
          Pengguna(
            username: username.text.trim().toLowerCase(),
            nama: nama.text.trim(),
            email: email.text.trim().toLowerCase(),
            role: role,
            aktif: aktif,
            aksesMenu: _aksesDisimpan,
          ),
          usernameLama: widget.pengguna?.username,
        );
        Navigator.pop(context);
      },
      child: Form(
        key: _form,
        child: Column(children: [
          TextFormField(
            controller: username,
            decoration: const InputDecoration(labelText: 'Username'),
            validator: (v) {
              final u = (v ?? '').trim().toLowerCase();
              if (u.isEmpty) return 'Wajib diisi';
              if (u.contains(' ')) return 'Tidak boleh mengandung spasi';
              if (u != widget.pengguna?.username && s.pengguna.any((e) => e.username == u)) {
                return 'Username sudah dipakai';
              }
              return null;
            },
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: nama,
            decoration: const InputDecoration(labelText: 'Nama Lengkap'),
            validator: (v) => (v ?? '').trim().isEmpty ? 'Wajib diisi' : null,
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: email,
            keyboardType: TextInputType.emailAddress,
            decoration: const InputDecoration(labelText: 'Email (untuk login)'),
            validator: (v) {
              final e = validasiEmail(v);
              if (e != null) return e;
              final lama = widget.pengguna?.email.toLowerCase();
              final baru = v!.trim().toLowerCase();
              if (baru != lama && s.penggunaDenganEmail(baru) != null) return 'Email sudah dipakai';
              return null;
            },
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: role,
            decoration: const InputDecoration(labelText: 'Role'),
            items: [for (final r in AppState.roleList) DropdownMenuItem(value: r, child: Text(r))],
            onChanged: _gantiRole,
          ),
          const SizedBox(height: 12),
          PilihAksesHalaman(role: role, akses: akses, onChanged: (v) => setState(() => akses = v)),
          const SizedBox(height: 4),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Akun aktif'),
            value: aktif,
            onChanged: (v) => setState(() => aktif = v),
          ),
        ]),
      ),
    );
  }

  /// Owner membuat akun login baru di Supabase; akun langsung aktif.
  Widget _bangunTambahDb(AppState s) {
    return FormDialog(
      title: 'Tambah Pengguna',
      maxWidth: 520,
      error: error,
      menyimpan: menyimpan,
      onSave: () => _tambahDb(s),
      child: Form(
        key: _form,
        child: Column(children: [
          TextFormField(
            controller: nama,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(labelText: 'Nama Lengkap'),
            validator: (v) => (v ?? '').trim().isEmpty ? 'Wajib diisi' : null,
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: email,
            keyboardType: TextInputType.emailAddress,
            decoration: const InputDecoration(
              labelText: 'Email atau ID untuk login',
              helperText: 'Contoh: admin@gmail.com, atau ID seperti SLS01',
            ),
            validator: (v) {
              final e = validasiEmailAtauId(v);
              if (e != null) return e;
              if (s.penggunaDenganEmail(emailDariLogin(v!)) != null) return 'Email / ID sudah dipakai';
              return null;
            },
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: password,
            obscureText: true,
            decoration: const InputDecoration(labelText: 'Password (min. 6 karakter)'),
            validator: validasiPassword,
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: ulangPassword,
            obscureText: true,
            decoration: const InputDecoration(labelText: 'Ulangi Password'),
            validator: (v) => v != password.text ? 'Password tidak sama' : null,
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: role,
            decoration: const InputDecoration(labelText: 'Role'),
            items: [for (final r in AppState.roleList) DropdownMenuItem(value: r, child: Text(r))],
            onChanged: _gantiRole,
          ),
          const SizedBox(height: 12),
          PilihAksesHalaman(role: role, akses: akses, onChanged: (v) => setState(() => akses = v)),
          const Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text(
                'Akun langsung aktif. Berikan email/ID dan password ini ke orangnya.',
                style: TextStyle(color: AppColors.muted, fontSize: 12.5),
              ),
            ),
          ),
        ]),
      ),
    );
  }

  /// Form untuk akun asli di Supabase: email tidak bisa diubah dari sini.
  Widget _bangunDb(AppState s) {
    final kunci = widget.akunSaya;
    return FormDialog(
      title: 'Ubah Pengguna',
      maxWidth: 520,
      error: error,
      menyimpan: menyimpan,
      onSave: () => _simpanDb(s),
      child: Form(
        key: _form,
        child: Column(children: [
          TextFormField(
            controller: email,
            enabled: false,
            decoration: const InputDecoration(labelText: 'Email (untuk login)'),
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: nama,
            decoration: const InputDecoration(labelText: 'Nama Lengkap'),
            validator: (v) => (v ?? '').trim().isEmpty ? 'Wajib diisi' : null,
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: role,
            decoration: const InputDecoration(labelText: 'Role'),
            items: [for (final r in AppState.roleList) DropdownMenuItem(value: r, child: Text(r))],
            onChanged: kunci ? null : _gantiRole,
          ),
          const SizedBox(height: 12),
          PilihAksesHalaman(
            role: role,
            akses: akses,
            onChanged: kunci ? null : (v) => setState(() => akses = v),
          ),
          const SizedBox(height: 4),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Akun aktif'),
            subtitle: const Text('Akun yang tidak aktif tidak bisa login'),
            value: aktif,
            onChanged: kunci ? null : (v) => setState(() => aktif = v),
          ),
          const SizedBox(height: 8),
          TextFormField(
            controller: password,
            obscureText: true,
            decoration: const InputDecoration(
              labelText: 'Password baru',
              helperText: 'Kosongkan kalau password tidak diganti',
            ),
            validator: (v) => (v ?? '').isEmpty ? null : validasiPassword(v),
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: ulangPassword,
            obscureText: true,
            decoration: const InputDecoration(labelText: 'Ulangi password baru'),
            validator: (v) => v != password.text ? 'Password tidak sama' : null,
          ),
          if (kunci)
            const Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'Ini akun Anda sendiri, jadi role dan status tidak bisa diubah di sini.',
                style: TextStyle(color: AppColors.muted, fontSize: 12.5),
              ),
            ),
          const Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text(
                'Perubahan role dan akses halaman berlaku saat orangnya login ulang atau memuat ulang halaman.',
                style: TextStyle(color: AppColors.muted, fontSize: 12.5),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

/// Daftar centang halaman yang boleh dibuka seorang pengguna. Owner selalu
/// membuka semua menu, jadi untuk Owner hanya tampil keterangan.
class PilihAksesHalaman extends StatelessWidget {
  const PilihAksesHalaman({super.key, required this.role, required this.akses, required this.onChanged});

  final String role;

  /// null = ikut bawaan role.
  final List<String>? akses;

  /// null = tidak bisa diubah (mis. akun sendiri).
  final ValueChanged<List<String>?>? onChanged;

  @override
  Widget build(BuildContext context) {
    final judul = Text('Akses Halaman', style: Theme.of(context).textTheme.titleSmall);
    if (role == 'Owner') {
      return Align(
        alignment: Alignment.centerLeft,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          judul,
          const SizedBox(height: 4),
          const Text('Owner selalu bisa membuka semua halaman.',
              style: TextStyle(color: AppColors.muted, fontSize: 12.5)),
        ]),
      );
    }

    final pilihan = menuBisaDiatur(role);
    final aktif = menuUntuk(role, akses: akses).map((m) => m.label).toSet();
    final khusus = akses != null;
    final ubah = onChanged;

    void centang(MenuEntry m, bool v) {
      final baru = {...aktif};
      v ? baru.add(m.label) : baru.remove(m.label);
      // Urutkan mengikuti urutan menu supaya tersimpan rapi.
      ubah!([for (final e in pilihan) if (baru.contains(e.label)) e.label]);
    }

    String? bagian;
    final isi = <Widget>[];
    for (final m in pilihan) {
      if (m.section != null) bagian = m.section;
      if (m.section != null || isi.isEmpty) {
        isi.add(Padding(
          padding: const EdgeInsets.only(top: 8, bottom: 2),
          child: Text(bagian ?? 'UMUM',
              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.muted)),
        ));
      }
      final wajib = m.label == menuWajib;
      isi.add(CheckboxListTile(
        dense: true,
        visualDensity: VisualDensity.compact,
        contentPadding: EdgeInsets.zero,
        controlAffinity: ListTileControlAffinity.leading,
        secondary: Icon(m.icon, size: 18, color: AppColors.muted),
        title: Text(m.label + (wajib ? ' (selalu tampil)' : '')),
        value: aktif.contains(m.label),
        onChanged: !khusus || wajib || ubah == null ? null : (v) => centang(m, v ?? false),
      ));
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      judul,
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Atur halaman khusus untuk orang ini'),
        subtitle: Text(khusus
            ? 'Hanya halaman yang dicentang yang tampil di menunya.'
            : 'Mati: memakai akses bawaan role $role.'),
        value: khusus,
        onChanged: ubah == null
            ? null
            : (v) => ubah(v ? [for (final m in menuUntuk(role)) m.label] : null),
      ),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          border: Border.all(color: AppColors.border),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [...isi, const SizedBox(height: 6)]),
      ),
    ]);
  }
}
