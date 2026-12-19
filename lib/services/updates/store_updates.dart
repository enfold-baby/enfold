import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import '../../features/settings/providers/app_info_provider.dart';

enum UpdateStatus { available, current, unavailable }

class StoreUpdates {
  const StoreUpdates(this.platform, {this.release = kReleaseMode});

  final TargetPlatform platform;
  final bool release;

  static const _channel = MethodChannel('baby.enfold.app/store_updates');
  static const _appId = 6811765288;
  static const _bundle = 'baby.enfold.app';
  static const _timeout = Duration(seconds: 8);

  bool automaticAllowed(AppPackageInfo info) =>
      release &&
      !kIsWeb &&
      switch (platform) {
        TargetPlatform.android => info.installerStore == 'com.android.vending',
        TargetPlatform.iOS => info.installerStore == 'com.apple',
        _ => false,
      };

  Future<UpdateStatus> check(AppPackageInfo info) async {
    if (kIsWeb) return UpdateStatus.unavailable;
    try {
      switch (platform) {
        case TargetPlatform.android:
          final installed = int.tryParse(info.buildNumber);
          if (installed == null || installed < 1) {
            return UpdateStatus.unavailable;
          }
          final code = await _channel
              .invokeMethod<int>('checkPlay')
              .timeout(_timeout);
          if (code == null || code < 0) return UpdateStatus.unavailable;
          return code > installed
              ? UpdateStatus.available
              : UpdateStatus.current;
        case TargetPlatform.iOS:
          final store = await _channel
              .invokeMapMethod<String, String>('storefront')
              .timeout(_timeout);
          final country = store?['country'];
          final os = store?['os'];
          if (country == null ||
              !RegExp(r'^[A-Za-z]{2}$').hasMatch(country) ||
              os == null) {
            return UpdateStatus.unavailable;
          }
          final url = Uri.https('itunes.apple.com', '/lookup', {
            'id': '$_appId',
            'country': country.toLowerCase(),
          });
          final client = http.Client();
          try {
            final response = await client.get(url).timeout(_timeout);
            if (response.statusCode != 200) return UpdateStatus.unavailable;
            return appleStatus(
              jsonDecode(utf8.decode(response.bodyBytes)),
              info.version,
              os,
            );
          } finally {
            client.close();
          }
        default:
          return UpdateStatus.unavailable;
      }
    } catch (_) {
      // A store outage or missing native service says nothing about currency.
      return UpdateStatus.unavailable;
    }
  }

  @visibleForTesting
  static UpdateStatus appleStatus(Object? data, String installed, String os) {
    if (data case {
      'resultCount': 1,
      'results': [
        {
          'trackId': _appId,
          'bundleId': _bundle,
          'version': final String version,
          'minimumOsVersion': final String minimum,
        },
      ],
    }) {
      final newer = _compare(version, installed);
      final compatible = _compare(os, minimum);
      if (newer != null && compatible != null && compatible >= 0) {
        return newer > 0 ? UpdateStatus.available : UpdateStatus.current;
      }
    }
    return UpdateStatus.unavailable;
  }

  // Marketing versions use one to three decimal components. 1.0.10 > 1.0.9.
  static int? _compare(String a, String b) {
    final valid = RegExp(r'^\d{1,9}(\.\d{1,9}){0,2}$');
    if (!valid.hasMatch(a) || !valid.hasMatch(b)) return null;
    final left = a.split('.');
    final right = b.split('.');
    for (var i = 0; i < 3; i++) {
      final x = i < left.length ? int.parse(left[i]) : 0;
      final y = i < right.length ? int.parse(right[i]) : 0;
      if (x != y) return x.compareTo(y);
    }
    return 0;
  }

  Future<bool> prepareReview() async {
    if (platform == TargetPlatform.iOS) return true;
    return platform == TargetPlatform.android &&
        await _channel.invokeMethod<bool>('prepareReview').timeout(_timeout) ==
            true;
  }

  Future<void> requestReview() => _channel.invokeMethod<void>('requestReview');

  Future<bool> open() => _openListing(review: false);

  Future<bool> openReviewListing() => _openListing(review: true);

  Future<bool> _openListing({required bool review}) async {
    if (kIsWeb) return false;
    final Uri url;
    switch (platform) {
      case TargetPlatform.android:
        try {
          if (await _channel.invokeMethod<bool>('openPlay') == true) {
            return true;
          }
        } on PlatformException {
          // Fall through to the public listing.
        } on MissingPluginException {
          // No native Play handler.
        }
        url = Uri.https('play.google.com', '/store/apps/details', {
          'id': _bundle,
        });
      case TargetPlatform.iOS:
        url = Uri.https(
          'apps.apple.com',
          '/app/id$_appId',
          review ? {'action': 'write-review'} : null,
        );
      default:
        return false;
    }
    try {
      return await launchUrl(url, mode: LaunchMode.externalApplication);
    } catch (_) {
      return false;
    }
  }
}
