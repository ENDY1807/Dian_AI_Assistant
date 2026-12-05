import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:http/http.dart' as http;

enum ConnectionHealth {
  online,
  offline,
  unconfigured,
  error,
  checking,
}

/// Checks real network connectivity and probes configured HTTP endpoints.
class SystemHealthChecker {
  SystemHealthChecker({
    Connectivity? connectivity,
    http.Client? httpClient,
  })  : _connectivity = connectivity ?? Connectivity(),
        _httpClient = httpClient ?? http.Client();

  final Connectivity _connectivity;
  final http.Client _httpClient;

  Stream<List<ConnectivityResult>> get onConnectivityChanged =>
      _connectivity.onConnectivityChanged;

  Future<bool> hasNetworkConnection() async {
    final results = await _connectivity.checkConnectivity();
    return results.any((r) => r != ConnectivityResult.none);
  }

  Future<String> describeNetwork() async {
    final results = await _connectivity.checkConnectivity();
    if (results.contains(ConnectivityResult.wifi)) return 'Wi-Fi';
    if (results.contains(ConnectivityResult.ethernet)) return 'Ethernet';
    if (results.contains(ConnectivityResult.mobile)) return 'Mobile Data';
    if (results.contains(ConnectivityResult.vpn)) return 'VPN';
    return 'Offline';
  }

  /// Probes an HTTP endpoint with a short timeout to avoid hanging on low-end devices.
  Future<ConnectionHealth> probeEndpoint(
    String rawUrl, {
    Map<String, String>? headers,
    String healthPath = '',
  }) async {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty) {
      return ConnectionHealth.unconfigured;
    }

    final uri = Uri.tryParse(
      healthPath.isEmpty
          ? trimmed
          : '${trimmed.replaceAll(RegExp(r'/+$'), '')}$healthPath',
    );
    if (uri == null || !uri.hasScheme || !uri.hasAuthority) {
      return ConnectionHealth.error;
    }

    try {
      final response = await _httpClient
          .get(uri, headers: headers)
          .timeout(const Duration(seconds: 4));
      if (response.statusCode >= 200 && response.statusCode < 400) {
        return ConnectionHealth.online;
      }
      return ConnectionHealth.error;
    } on TimeoutException {
      return ConnectionHealth.offline;
    } catch (_) {
      return ConnectionHealth.offline;
    }
  }
}
