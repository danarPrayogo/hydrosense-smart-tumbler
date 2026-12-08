import 'dart:async';
import 'dart:convert';

import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:flutter/material.dart';

import 'db.dart';

class Ble {
  // UUID harus sama dengan yang ada di firmware.
  static final _service = Guid('6e400001-b5a3-f393-e0a9-e50e24dcca9e');
  static final _status = Guid('6e400002-b5a3-f393-e0a9-e50e24dcca9e');
  static final _log = Guid('6e400003-b5a3-f393-e0a9-e50e24dcca9e');
  static final _control = Guid('6e400004-b5a3-f393-e0a9-e50e24dcca9e');

  static final status = ValueNotifier<String>('Belum terhubung');
  static final baterai = ValueNotifier<int>(-1);
  static final sisa = ValueNotifier<int?>(null);
  static final minumBaru = ValueNotifier<int>(0);

  static BluetoothDevice? _alat;
  static StreamSubscription? _subKoneksi;
  static final List<StreamSubscription> _subData = [];
  static Timer? _tunda;
  static Future<void> _antrean = Future.value();
  static bool _sibuk = false;

  static Future<void> sambung() async {
    if (_sibuk) return;
    _sibuk = true;
    try {
      await FlutterBluePlus.adapterState
          .where((s) => s != BluetoothAdapterState.unknown)
          .first;
      if (FlutterBluePlus.adapterStateNow != BluetoothAdapterState.on) {
        await FlutterBluePlus.turnOn();
      }

      status.value = 'Mencari tumbler...';
      await _subKoneksi?.cancel();
      await _alat?.disconnect();

      BluetoothDevice? alat;
      
      // Pantau hasil scan secara real-time
      final subscription = FlutterBluePlus.scanResults.listen((results) {
        for (ScanResult r in results) {
          final nama = r.device.platformName;
          final advName = r.advertisementData.advName;
          
          if (r.advertisementData.serviceUuids.contains(_service) || 
              nama.toLowerCase().contains('hydro') ||
              advName.toLowerCase().contains('hydro') ||
              nama.toLowerCase().contains('esp32') ||
              advName.toLowerCase().contains('esp32')) {
            alat = r.device;
            FlutterBluePlus.stopScan();
          }
        }
      });

      await FlutterBluePlus.startScan(timeout: const Duration(seconds: 10));
      await subscription.cancel();

      if (alat == null) {
        throw Exception('Tumbler tidak ditemukan. Pastikan GPS Aktif dan alat TIDAK terhubung ke nRF Connect.');
      }
      final device = alat!;
      _alat = device;

      status.value = 'Menghubungkan...';
      _subKoneksi = device.connectionState.listen((s) async {
        if (s == BluetoothConnectionState.connected) {
          try {
            await _siapkan(device);
          } catch (e) {
            status.value = 'Gagal membaca alat';
            debugPrint('BLE: $e');
          }
        } else if (status.value == 'Terhubung') {
          status.value = 'Terputus, mencoba lagi...';
        }
      });
      // autoConnect: false untuk menghindari konflik dengan requestMtu di Android.
      await device.connect(
        autoConnect: false,
      );
    } catch (e) {
      status.value = 'Tumbler tidak ditemukan';
      debugPrint('BLE: $e');
    } finally {
      _sibuk = false;
    }
  }

  static Future<void> _siapkan(BluetoothDevice alat) async {
    await alat.requestMtu(185);
    final services = await alat.discoverServices();
    final s = services.firstWhere((s) => s.uuid == _service);
    BluetoothCharacteristic cari(Guid id) =>
        s.characteristics.firstWhere((c) => c.uuid == id);

    for (final sub in _subData) {
      await sub.cancel();
    }
    _subData.clear();

    for (final c in [cari(_status), cari(_log)]) {
      _subData.add(c.onValueReceived.listen((v) {
        final pesan = utf8.decode(v);
        _antrean = _antrean
            .then((_) => _olah(pesan))
            .catchError((e) => debugPrint('BLE: $e'));
      }));
      await c.setNotifyValue(true);
    }

    // Samakan jam dulu, lalu minta semua record yang tersimpan di alat.
    final control = cari(_control);
    final epoch = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    await control.write(utf8.encode('TIME:$epoch'));
    await Future.delayed(const Duration(milliseconds: 300));
    await control.write(utf8.encode('SYNC:0'));
    status.value = 'Terhubung';
  }

  // Status : W:350.0,S:1,L:0,E:0
  // Record : seq,epoch,berat,delta,TIPE,bootId
  static Future<void> _olah(String pesan) async {
    if (pesan.startsWith('W:')) {
      final nilai = {
        for (final bagian in pesan.split(','))
          bagian.split(':')[0]: double.parse(bagian.split(':')[1]),
      };
      final berat = nilai['W']!;
      // Alat di-tare dengan tumbler kosong, jadi berat (g) = isi air (ml).
      if (nilai['S'] == 1 && nilai['L'] == 0 && nilai['E'] == 0 && berat > -10) {
        final isi = berat.round().clamp(0, 600);
        // Abaikan goyangan kecil 1-4 ml.
        if (sisa.value == null || (sisa.value! - isi).abs() >= 5) {
          await AppDb.simpanSisa(isi);
          sisa.value = isi;
        }
      }
      return;
    }

    final r = pesan.split(',');
    if (r.length != 6 || r[4] != 'MINUM') return;
    final baru = await AppDb.catatDariAlat(
      Minum(
        DateTime.fromMillisecondsSinceEpoch(int.parse(r[1]) * 1000),
        int.parse(r[3]).abs(),
      ),
      '${r[5]}-${r[0]}',
    );
    if (baru) {
      // Tunggu sebentar supaya banyak record cukup memuat layar sekali.
      _tunda?.cancel();
      _tunda = Timer(const Duration(milliseconds: 500), () => minumBaru.value++);
    }
  }
}