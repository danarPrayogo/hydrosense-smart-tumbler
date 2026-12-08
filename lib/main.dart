import 'dart:math';

import 'package:flutter/material.dart';

import 'ble.dart';
import 'db.dart';
import 'notif.dart';
import 'pengaturan.dart';

void main() => runApp(const MyApp());

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'HydroSense',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: Colors.blue),
      home: const HomePage(),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  static const int kapasitas = 600;

  Pengaturan atur = const Pengaturan();

  int sisa = kapasitas;
  int get baterai => Ble.baterai.value; // -1 = belum ada data
  List<Minum> riwayat = [];

  @override
  void initState() {
    super.initState();
    muatData();
    Ble.status.addListener(segarkan);
    Ble.baterai.addListener(segarkan);
    Ble.sisa.addListener(sisaBerubah);
    Ble.minumBaru.addListener(muatData);
  }

  @override
  void dispose() {
    Ble.status.removeListener(segarkan);
    Ble.baterai.removeListener(segarkan);
    Ble.sisa.removeListener(sisaBerubah);
    Ble.minumBaru.removeListener(muatData);
    super.dispose();
  }

  void segarkan() => setState(() {});

  void sisaBerubah() => setState(() => sisa = Ble.sisa.value ?? sisa);

  // Ambil sisa air dan riwayat (kemarin + hari ini) dari database.
  Future<void> muatData() async {
    final now = DateTime.now();
    final kemarin = DateTime(now.year, now.month, now.day - 1);
    final data = await AppDb.riwayatSejak(kemarin);
    final isi = await AppDb.sisa();
    final p = await AppDb.pengaturan();
    if (!mounted) return;
    setState(() {
      riwayat = data;
      sisa = isi;
      atur = p;
    });
    // Hitung ulang jadwal pengingat dari waktu minum terakhir.
    await Notif.jadwalkan(p, data.isEmpty ? null : data.last.waktu);
  }

  Future<void> bukaPengaturan() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => PengaturanPage(awal: atur)),
    );
    await muatData();
  }

  bool hariIni(DateTime t) => DateUtils.isSameDay(t, DateTime.now());

  // Total minum hari ini dibagi jumlah jam sejak bangun.
  double get rataRata {
    final total = riwayat
        .where((m) => hariIni(m.waktu))
        .fold<int>(0, (jumlah, m) => jumlah + m.ml);
    final now = DateTime.now();
    final jamBerjalan = now.hour + now.minute / 60 - atur.mulai;
    return total / max(1.0, jamBerjalan);
  }

  (String, Color) get status {
    if (rataRata > 100) return ('Sangat cukup minum', const Color(0xFFB2F2BB));
    if (rataRata > 70) return ('Cukup minum', const Color(0xFFFFEC99));
    return ('Harus minum', const Color(0xFFFFC9C9));
  }

  Future<void> simulasiMinum() async {
    final ml = min(100, sisa);
    if (ml == 0) return;
    await AppDb.catatMinum(Minum(DateTime.now(), ml), sisa - ml);
    await muatData();
  }

  Future<void> isiUlang() async {
    await AppDb.simpanSisa(kapasitas);
    await muatData();
  }

  Future<void> hapusData() async {
    await AppDb.reset();
    await muatData();
  }

  @override
  Widget build(BuildContext context) {
    final (teks, warna) = status;

    return Scaffold(
      appBar: AppBar(title: const Text('HydroSense'), centerTitle: true),
      drawer: Drawer(
        child: Builder(
          builder: (context) => ListView(
            children: [
              ListTile(
                leading: const Icon(Icons.bluetooth),
                title: const Text('Hubungkan ke tumbler'),
                onTap: () {
                  Navigator.pop(context);
                  Ble.sambung();
                },
              ),
              ListTile(
                leading: const Icon(Icons.notifications),
                title: const Text('Pengaturan pengingat'),
                onTap: () {
                  Navigator.pop(context);
                  bukaPengaturan();
                },
              ),
              ListTile(
                leading: const Icon(Icons.local_drink),
                title: const Text('Simulasi minum 100 ml'),
                onTap: () {
                  Navigator.pop(context);
                  simulasiMinum();
                },
              ),
              ListTile(
                leading: const Icon(Icons.refresh),
                title: const Text('Simulasi isi ulang'),
                onTap: () {
                  Navigator.pop(context);
                  isiUlang();
                },
              ),
              ListTile(
                leading: const Icon(Icons.delete),
                title: const Text('Hapus semua data'),
                onTap: () {
                  Navigator.pop(context);
                  hapusData();
                },
              ),
            ],
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Text('Alat: ${Ble.status.value}', textAlign: TextAlign.center),
          const SizedBox(height: 8),
          Text(
            'Rata-rata minum: ${rataRata.round()}ml/jam',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: warna,
              border: Border.all(),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              'Status: $teks',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 18, color: Colors.black),
            ),
          ),
          const SizedBox(height: 24),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              indikatorBaterai(),
              const SizedBox(width: 12),
              CustomPaint(
                size: const Size(110, 260),
                painter: BotolPainter(sisa / kapasitas),
              ),
              const SizedBox(width: 16),
              indikatorAir(),
            ],
          ),
          const SizedBox(height: 28),
          const Text('History Minum', style: TextStyle(fontSize: 18)),
          const SizedBox(height: 8),
          for (final m in riwayat) barisRiwayat(m),
        ],
      ),
    );
  }

  Widget indikatorBaterai() {
    return Column(
      children: [
        const Text('Baterai', style: TextStyle(fontSize: 12)),
        const SizedBox(height: 4),
        SizedBox(
          width: 60,
          child: LinearProgressIndicator(
            value: baterai < 0 ? 0 : baterai / 100,
            minHeight: 20,
            color: Colors.orange.shade200,
            borderRadius: BorderRadius.circular(6),
          ),
        ),
        Text(baterai < 0 ? '--' : '$baterai%', style: const TextStyle(fontSize: 12)),
      ],
    );
  }

  Widget indikatorAir() {
    const tinggi = 240.0;
    final isi = sisa / kapasitas;

    return SizedBox(
      width: 100,
      height: tinggi,
      child: Stack(
        children: [
          Container(
            width: 22,
            height: tinggi,
            alignment: Alignment.bottomCenter,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(8)),
            foregroundDecoration: BoxDecoration(
              border: Border.all(),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Container(
              height: tinggi * isi,
              color: const Color(0xFFA5D8FF),
            ),
          ),
          const Positioned(
            left: 28,
            top: 0,
            child: Text('Max ${kapasitas}ml', style: TextStyle(fontSize: 11)),
          ),
          Positioned(
            left: 28,
            bottom: (tinggi * isi - 8).clamp(0.0, tinggi - 34),
            child: Text('Sisa ${sisa}ml', style: const TextStyle(fontSize: 11)),
          ),
        ],
      ),
    );
  }

  Widget barisRiwayat(Minum m) {
    final jam = m.waktu.hour.toString().padLeft(2, '0');
    final menit = m.waktu.minute.toString().padLeft(2, '0');
    final hari = hariIni(m.waktu) ? 'Today' : 'Yesterday';

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          SizedBox(width: 100, child: Text(hari)),
          SizedBox(width: 70, child: Text('$jam.$menit')),
          Text('${m.ml}ml'),
        ],
      ),
    );
  }
}

// Gambar botol, tinggi air mengikuti sisa isi.
class BotolPainter extends CustomPainter {
  final double isi; // 0.0 sampai 1.0
  BotolPainter(this.isi);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    final tutup = RRect.fromLTRBR(
        w * 0.28, 0, w * 0.72, h * 0.09, const Radius.circular(5));
    canvas.drawRRect(tutup, Paint()..color = Colors.grey.shade700);

    final badan = Path()
      ..moveTo(w * 0.33, h * 0.09)
      ..lineTo(w * 0.33, h * 0.17)
      ..quadraticBezierTo(0, h * 0.24, 0, h * 0.36)
      ..lineTo(0, h * 0.94)
      ..quadraticBezierTo(0, h, w * 0.15, h)
      ..lineTo(w * 0.85, h)
      ..quadraticBezierTo(w, h, w, h * 0.94)
      ..lineTo(w, h * 0.36)
      ..quadraticBezierTo(w, h * 0.24, w * 0.67, h * 0.17)
      ..lineTo(w * 0.67, h * 0.09)
      ..close();

    canvas.drawPath(badan, Paint()..color = const Color(0xFFFFD6D6));

    canvas.save();
    canvas.clipPath(badan);
    final atasAir = h - (h * 0.83 * isi);
    canvas.drawRect(
      Rect.fromLTRB(0, atasAir, w, h),
      Paint()..color = const Color(0xFFF08080),
    );
    canvas.restore();

    canvas.drawPath(
      badan,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = const Color(0xFFC0504D),
    );
  }

  @override
  bool shouldRepaint(BotolPainter oldDelegate) => oldDelegate.isi != isi;
}