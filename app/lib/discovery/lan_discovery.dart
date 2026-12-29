import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../api/models.dart';

const beaconPort = 8744;

class LanDiscovery {
  RawDatagramSocket? _socket;
  Timer? _probeTimer;
  final _hosts = <String, DiscoveredHost>{};
  final _controller = StreamController<List<DiscoveredHost>>.broadcast();

  Stream<List<DiscoveredHost>> get stream => _controller.stream;
  List<DiscoveredHost> get hosts => _hosts.values.toList();

  Future<void> start() async {
    await stop();
    try {
      _socket = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        beaconPort,
        reuseAddress: true,
      );
    } on SocketException {
      try {
        _socket = await RawDatagramSocket.bind(
          InternetAddress.anyIPv4,
          0,
          reuseAddress: true,
        );
      } on SocketException {
        return;
      }
    }
    _socket!.broadcastEnabled = true;
    _socket!.listen((event) {
      if (event != RawSocketEvent.read) return;
      final datagram = _socket?.receive();
      if (datagram == null) return;
      _ingest(datagram.data, datagram.address.address);
    });
    _probe();
    _probeTimer = Timer.periodic(const Duration(seconds: 2), (_) => _probe());
  }

  void _probe() {
    final socket = _socket;
    if (socket == null) return;
    final payload = utf8.encode(
      jsonEncode({'service': 'lan-link', 'op': 'discover'}),
    );
    try {
      socket.send(payload, InternetAddress('255.255.255.255'), beaconPort);
    } catch (_) {}
  }

  void _ingest(List<int> data, String sourceAddress) {
    try {
      final json = jsonDecode(utf8.decode(data));
      if (json is! Map<String, dynamic>) return;
      if (json['service'] != 'lan-link') return;
      if (json['op'] == 'discover') return;
      final port = (json['port'] as num?)?.toInt() ?? 8743;
      final hostname = json['hostname'] as String? ?? sourceAddress;
      final addresses = (json['addresses'] as List<dynamic>? ?? const [])
          .map((e) => '$e')
          .where((e) => e.isNotEmpty)
          .toList();
      final address = addresses.contains(sourceAddress)
          ? sourceAddress
          : (addresses.isNotEmpty ? addresses.first : sourceAddress);
      final key = '$address:$port';
      _hosts[key] = DiscoveredHost(
        hostname: hostname,
        address: address,
        port: port,
      );
      _controller.add(hosts);
    } catch (_) {
      // ignore malformed beacons
    }
  }

  Future<void> stop() async {
    _probeTimer?.cancel();
    _probeTimer = null;
    _socket?.close();
    _socket = null;
  }

  Future<void> dispose() async {
    await stop();
    await _controller.close();
  }
}

({String host, int port}) parseHostPort(String input, {int defaultPort = 8743}) {
  final trimmed = input.trim();
  if (trimmed.contains(':')) {
    final parts = trimmed.split(':');
    final port = int.tryParse(parts.last) ?? defaultPort;
    return (host: parts.sublist(0, parts.length - 1).join(':'), port: port);
  }
  return (host: trimmed, port: defaultPort);
}
