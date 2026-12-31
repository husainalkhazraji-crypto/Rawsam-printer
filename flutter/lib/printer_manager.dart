import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:universal_ble/universal_ble.dart';

import 'printer_protocol.dart';
import 'shared.dart';

class FoundDevice {
  final BleDevice device;
  final String name;
  int rssi;
  FoundDevice(this.device, this.name, this.rssi);
  String get id => device.deviceId;
}

/// الاتصال بالطابعة عن طريق بلوتوث الجهاز (BLE).
class PrinterManager extends ChangeNotifier {
  final List<FoundDevice> devices = [];
  String? connectedName;
  bool isConnecting = false;
  bool bluetoothOff = false;
  String? permissionError;
  double? progress;
  String? lastMessage;
  final List<String> log = [];
  PrintMode autoMode = PrinterDetection.fallback;

  BleDevice? _current;
  BleCharacteristic? _target;
  bool _fast = false;
  int _chunk = 20;
  bool _cancel = false;
  bool _scanning = false;
  String _reply = '';
  final _subs = <StreamSubscription>[];
  StreamSubscription? _scanSub, _connSub;

  static const _lastId = 'lastPrinterID', _lastName = 'lastPrinterName';

  /// قنوات الكتابة الشائعة بطابعات البلوتوث الصينية، حسب الأولوية.
  static const _preferred = [
    'FF02', '49535343-8841-43F4-A8D4-ECBE34729BB3', 'AE01',
    'BEF8D6C9-9C21-4C9E-B632-BD58C1009F9F', 'FFF2', 'FFE1', '2AF1',
  ];
  static const _system = ['1800', '1801', '180A', '180F'];

  bool get isReady => _target != null && _current != null;
  bool get isPrinting => progress != null;

  static String short(String uuid) {
    final u = uuid.toLowerCase();
    final m = RegExp(r'^0000([0-9a-f]{4})-0000-1000-8000-00805f9b34fb$').firstMatch(u);
    return (m != null ? m.group(1)! : u).toUpperCase();
  }

  void _note(String t) {
    log.add(t);
    if (log.length > 300) log.removeRange(0, log.length - 300);
  }

  void init() {
    UniversalBle.availabilityStream.listen(_onAvailability);
    UniversalBle.getBluetoothAvailabilityState().then(_onAvailability).catchError((_) {});
  }

  void _onAvailability(AvailabilityState s) {
    final off = s == AvailabilityState.poweredOff || s == AvailabilityState.unauthorized || s == AvailabilityState.unsupported;
    if (off != bluetoothOff) {
      bluetoothOff = off;
      notifyListeners();
    }
    if (s == AvailabilityState.poweredOn) {
      if (_scanning) scan();
      _reconnectLast();
    }
  }

  bool looksLikePrinter(FoundDevice d) {
    final n = d.name.toUpperCase();
    if (n == Prefs.p.getString(_lastName)?.toUpperCase()) return true;
    return const ['MHT', 'P19', 'HERCULES', 'PRINTER', 'TATTOO', 'STENCIL', 'GT-', 'IMP-', 'PRT', 'PHOMEMO', 'M08', 'ITARI', 'ATS', 'A4']
        .any(n.contains);
  }

  // البحث والاتصال

  Future<void> scan() async {
    _scanning = true;
    permissionError = null;
    devices.clear();
    notifyListeners();
    _scanSub ??= UniversalBle.scanStream.listen(_onScan);
    try {
      await UniversalBle.stopScan();
    } catch (_) {}
    try {
      await UniversalBle.startScan(
        platformConfig: PlatformConfig(android: AndroidOptions(legacy: true)),
      );
    } catch (e) {
      permissionError = Platform.isAndroid
          ? 'يرجى السماح للتطبيق باستخدام البلوتوث (الأجهزة القريبة) من إعدادات الجهاز'
          : 'تعذر تشغيل البحث. تأكد أن البلوتوث يعمل في الحاسبة';
      _note('scan error: $e');
      notifyListeners();
    }
  }

  Future<void> stopScan() async {
    _scanning = false;
    try {
      await UniversalBle.stopScan();
    } catch (_) {}
  }

  void _onScan(BleDevice d) {
    final name = d.name ?? '';
    if (name.isEmpty) return;
    final i = devices.indexWhere((e) => e.id == d.deviceId);
    if (i >= 0) {
      devices[i].rssi = d.rssi ?? devices[i].rssi;
    } else {
      devices.add(FoundDevice(d, name, d.rssi ?? -100));
      devices.sort((a, b) {
        final pa = looksLikePrinter(a), pb = looksLikePrinter(b);
        if (pa != pb) return pa ? -1 : 1;
        return b.rssi.compareTo(a.rssi);
      });
    }
    notifyListeners();
  }

  Future<void> connect(FoundDevice d) async {
    await stopScan();
    await disconnect(forget: false);
    Prefs.p.setString(_lastId, d.id);
    Prefs.p.setString(_lastName, d.name);
    await _open(d.device, d.name);
  }

  Future<void> _open(BleDevice device, String name, {bool quiet = false}) async {
    _current = device;
    isConnecting = true;
    notifyListeners();
    _note('connect $name');
    try {
      await device.connect(timeout: const Duration(seconds: 15));
      if (_current != device) return;
      connectedName = name;
      _connSub?.cancel();
      _connSub = device.connectionStream.listen((up) {
        if (!up && _current == device) {
          _note('disconnected');
          _reset();
          notifyListeners();
          _reconnectLast();
        }
      });
      await _discover(device);
    } catch (e) {
      _note('connect failed: $e');
      if (_current == device) {
        _reset();
        if (!quiet) lastMessage = 'فشل الاتصال بالطابعة';
        notifyListeners();
      }
    }
  }

  Future<void> _discover(BleDevice device) async {
    final services = await device.discoverServices();
    final writable = <BleCharacteristic>[];
    for (final s in services) {
      final sys = _system.contains(short(s.uuid));
      for (final c in s.characteristics) {
        final p = c.properties;
        if (p.contains(CharacteristicProperty.notify) || p.contains(CharacteristicProperty.indicate)) {
          try {
            _subs.add(c.onValueReceived.listen(_readReply));
            if (p.contains(CharacteristicProperty.notify)) {
              await c.notifications.subscribe();
            } else {
              await c.indications.subscribe();
            }
          } catch (e) {
            _note('subscribe ${c.uuid}: $e');
          }
        }
        final canWrite = p.contains(CharacteristicProperty.write) || p.contains(CharacteristicProperty.writeWithoutResponse);
        if (canWrite && !sys) writable.add(c);
      }
    }
    if (writable.isEmpty) throw Exception('no writable characteristic');
    int rank(BleCharacteristic c) {
      final i = _preferred.indexOf(short(c.uuid));
      return i < 0 ? _preferred.length : i;
    }

    writable.sort((a, b) => rank(a).compareTo(rank(b)));
    _target = writable.first;
    _fast = _target!.properties.contains(CharacteristicProperty.writeWithoutResponse);
    try {
      final mtu = await device.requestMtu(517);
      _chunk = (mtu - 3).clamp(20, 512);
    } catch (_) {
      _chunk = 20;
    }
    _note('target ${_target!.uuid} fast=$_fast chunk=$_chunk');
    _identify();
    isConnecting = false;
    notifyListeners();
  }

  void _identify() {
    autoMode = PrinterDetection.fallback;
    _note('detect by name: $connectedName -> ${PrinterDetection.matches(connectedName)}');
    // سؤال الموديل بلغة MHT. الطابعات الثانية تتجاهله بأمان.
    _target?.write(PrinterProtocol.queryModel, withResponse: !_fast).catchError((_) {});
  }

  void _readReply(Uint8List v) {
    final text = String.fromCharCodes(v.where((b) => b >= 32 && b < 127));
    if (text.isEmpty) return;
    _reply = (_reply + text);
    if (_reply.length > 64) _reply = _reply.substring(_reply.length - 64);
    _note('rx $text');
  }

  Future<void> _reconnectLast() async {
    final id = Prefs.p.getString(_lastId);
    if (_current != null || id == null || bluetoothOff) return;
    final name = Prefs.p.getString(_lastName) ?? 'طابعة';
    await _open(BleDevice(deviceId: id, name: name), name, quiet: true);
  }

  Future<void> disconnect({required bool forget}) async {
    if (forget) Prefs.p.remove(_lastId);
    final d = _current;
    _reset();
    notifyListeners();
    if (d != null) {
      try {
        await d.disconnect();
      } catch (_) {}
    }
  }

  void _reset() {
    for (final s in _subs) {
      s.cancel();
    }
    _subs.clear();
    _connSub?.cancel();
    _connSub = null;
    _reply = '';
    _current = null;
    _target = null;
    connectedName = null;
    isConnecting = false;
    progress = null;
  }

  // الإرسال

  Future<void> send(Uint8List data) async {
    final t = _target;
    if (t == null || isPrinting) return;
    _cancel = false;
    progress = 0;
    lastMessage = null;
    notifyListeners();
    _note('send ${data.length} bytes');
    var lastShown = 0.0;
    try {
      for (var off = 0; off < data.length; off += _chunk) {
        if (_cancel || _target != t) return;
        final end = off + _chunk < data.length ? off + _chunk : data.length;
        await t.write(Uint8List.sublistView(data, off, end), withResponse: !_fast);
        final p = end / data.length;
        if (p - lastShown >= 0.01 || end == data.length) {
          lastShown = p;
          progress = p;
          notifyListeners();
        }
      }
      progress = null;
      lastMessage = 'تم الإرسال إلى الطابعة';
      _note('send complete');
    } catch (e) {
      _note('write error: $e');
      progress = null;
      lastMessage = 'حدث خطأ أثناء الإرسال إلى الطابعة';
    }
    notifyListeners();
  }

  Future<void> cancelPrint() async {
    if (!isPrinting) return;
    _cancel = true;
    // قطع الاتصال أضمن طريقة لإيقاف مهمة بنصها، وبعدها نرجع نتصل.
    await disconnect(forget: false);
    lastMessage = 'تم إلغاء الطباعة';
    notifyListeners();
    _reconnectLast();
  }
}

final printer = PrinterManager();
