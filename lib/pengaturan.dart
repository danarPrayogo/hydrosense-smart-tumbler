import 'package:flutter/material.dart';

import 'db.dart';
import 'notif.dart';

class PengaturanPage extends StatefulWidget {
  final Pengaturan awal;
  const PengaturanPage({super.key, required this.awal});

  @override
  State<PengaturanPage> createState() => _PengaturanPageState();
}

class _PengaturanPageState extends State<PengaturanPage> {
  static const pilihan = [1, 5, 10, 15, 30, 45, 60, 90, 120];

  late bool aktif = widget.awal.aktif;
  late int interval = widget.awal.interval;
  late int mulai = widget.awal.mulai;
  late int selesai = widget.awal.selesai;

  String jam(int h) => '${h.toString().padLeft(2, '0')}.00';

  Future<void> simpan() async {
    await AppDb.simpanPengaturan(Pengaturan(aktif, interval, mulai, selesai));
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Pengaturan Pengingat')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SwitchListTile(
            title: const Text('Pengingat aktif'),
            value: aktif,
            onChanged: (v) => setState(() => aktif = v),
          ),
          ListTile(
            title: const Text('Ingatkan setiap'),
            trailing: DropdownButton<int>(
              value: interval,
              items: [
                for (final m in pilihan)
                  DropdownMenuItem(value: m, child: Text('$m menit')),
              ],
              onChanged: (v) => setState(() => interval = v!),
            ),
          ),
          ListTile(
            title: const Text('Jam aktif'),
            subtitle: Text('${jam(mulai)} - ${jam(selesai)}'),
          ),
          RangeSlider(
            min: 0,
            max: 24,
            divisions: 24,
            values: RangeValues(mulai.toDouble(), selesai.toDouble()),
            labels: RangeLabels(jam(mulai), jam(selesai)),
            onChanged: (v) {
              if (v.end - v.start < 1) return;
              setState(() {
                mulai = v.start.round();
                selesai = v.end.round();
              });
            },
          ),
          const SizedBox(height: 24),
          FilledButton(onPressed: simpan, child: const Text('Simpan')),
          const SizedBox(height: 8),
          const OutlinedButton(
            onPressed: Notif.tes,
            child: Text('Tes notifikasi sekarang'),
          ),
        ],
      ),
    );
  }
}