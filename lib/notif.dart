import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'db.dart';

class Notif {
  static final _plugin = FlutterLocalNotificationsPlugin();
  static Future<void>? _siap;
  static Future<void> _antrian = Future.value();

  // Jumlah pengingat yang dijadwalkan ke depan.
  static const int _maks = 100;

  static const _detail = NotificationDetails(
    android: AndroidNotificationDetails(
      'minum',
      'Pengingat minum',
      importance: Importance.high,
      priority: Priority.high,
    ),
  );

  static Future<void> siapkan() => _siap ??= _init();

  static Future<void> _init() async {
    tzdata.initializeTimeZones();
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      ),
    );
    await _plugin
        .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>()
        ?.requestNotificationsPermission();
  }

  // Dibuat antre supaya dua penjadwalan tidak saling tabrak.
  static Future<void> jadwalkan(Pengaturan p, DateTime? minumTerakhir) {
    return _antrian = _antrian
        .catchError((_) {})
        .then((_) => _jadwalkan(p, minumTerakhir));
  }

  static Future<void> _jadwalkan(Pengaturan p, DateTime? minumTerakhir) async {
    await siapkan();
    await _plugin.cancelAll();
    if (!p.aktif) return;

    final sekarang = DateTime.now();
    final jeda = Duration(minutes: p.interval);
    var waktu = (minumTerakhir ?? sekarang).add(jeda);
    while (!waktu.isAfter(sekarang)) {
      waktu = waktu.add(jeda);
    }

    var jumlah = 0;
    while (jumlah < _maks) {
      if (waktu.hour >= p.mulai && waktu.hour < p.selesai) {
        await _plugin.zonedSchedule(
          id: jumlah,
          title: 'Waktunya minum!',
          body: 'Jangan lupa minum air ya.',
          scheduledDate: tz.TZDateTime.from(waktu, tz.UTC),
          notificationDetails: _detail,
          androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        );
        jumlah++;
      }
      waktu = waktu.add(jeda);
    }
  }

  static Future<void> tes() async {
    await siapkan();
    await _plugin.show(
      id: 999,
      title: 'Tes notifikasi',
      body: 'Notifikasi HydroSense sudah jalan.',
      notificationDetails: _detail,
    );
  }
}