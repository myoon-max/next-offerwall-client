/// NEXT Offerwall Mediation for Flutter.
///
/// ```dart
/// await NextOfferwall.init(appId: 'YOUR_APP_ID', appKey: 'YOUR_APP_KEY');
/// NextOfferwall.setUserId(userId);
/// NextOfferwall.setAdvertisingId(adId);
/// NextOfferwall.registerSdkWall('adjoe', isDefault: true, open: () => showAdjoe());
/// NextOfferwall.show(placement: 'main');
/// ```
///
/// Nothing in this file decides which offerwall opens. Settings, the decision, addresses, link rules, events and
/// the web page screen are all done by the Android and iOS code underneath; this file passes calls on and runs
/// the open calls you registered.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Options for [NextOfferwall.init].
class NextOfferwallOptions {
  const NextOfferwallOptions({this.baseUrl, this.debugLogging = false});

  /// Server address. Leave it out; set it only for tests against a local mock server. Leave it out of release builds.
  final String? baseUrl;

  /// Prints detailed log lines with the tag "NextOfferwall".
  final bool debugLogging;
}

/// Opens an offerwall your app already has. Return (or complete the returned future) once the offerwall's own
/// show call has been made; do not wait for the offerwall to be closed.
typedef NextOfferwallOpen = FutureOr<void> Function();

/// Receives the decision ID right before the open call of the same offerwall runs.
typedef NextOfferwallTag = FutureOr<void> Function(String decisionId);

/// NEXT Offerwall Mediation. No function here throws.
class NextOfferwall {
  NextOfferwall._();

  static const MethodChannel _channel = MethodChannel('io.nextwavelab.nextofferwall/flutter');

  static final Map<int, NextOfferwallOpen> _openCalls = <int, NextOfferwallOpen>{};
  /// The same open calls by offerwall name (trimmed, lower case), for a button that names its own default offerwall.
  static final Map<String, NextOfferwallOpen> _openCallsByName = <String, NextOfferwallOpen>{};
  static final Map<int, NextOfferwallTag> _tagCalls = <int, NextOfferwallTag>{};
  /// The same tag calls by offerwall name (trimmed, lower case), for an open made here without the Android or iOS side.
  static final Map<String, NextOfferwallTag> _tagCallsByName = <String, NextOfferwallTag>{};
  static final Set<int> _cancelled = <int>{};
  static NextOfferwallOpen? _defaultOpenCall;
  static String? _defaultWallName;
  static int _lastNumber = 0;
  static bool _listening = false;

  /// Step 2. Call once when the app starts.
  static Future<void> init({required String appId, required String appKey, NextOfferwallOptions? options}) async {
    await _call('init', <String, Object?>{
      'appId': appId,
      'appKey': appKey,
      'baseUrl': options?.baseUrl,
      'debugLogging': options?.debugLogging ?? false,
    });
  }

  /// Step 2. The ID your app uses for this user with its offerwalls. It is passed on unchanged.
  static void setUserId(String? userId) {
    _call('setUserId', <String, Object?>{'userId': userId});
  }

  /// Step 2. The advertising ID (GAID on Android, IDFA on iOS) your app already reads.
  /// This package does not read it and does not show the tracking prompt.
  static void setAdvertisingId(String? advertisingId) {
    _call('setAdvertisingId', <String, Object?>{'advertisingId': advertisingId});
  }

  /// Step 3. Registers an offerwall your app already opens, under the name set for it on the server.
  /// Mark the one your button opens today with [isDefault].
  static void registerSdkWall(String wall, {bool isDefault = false, required NextOfferwallOpen open}) {
    final int number = ++_lastNumber;
    _openCalls[number] = open;
    final String name = wall.trim().toLowerCase();
    _openCallsByName[name] = open;
    if (isDefault) {
      _defaultOpenCall = open;
      _defaultWallName = name;
    }
    _call('registerSdkWall', <String, Object?>{'wall': wall, 'isDefault': isDefault, 'number': number});
  }

  /// Optional. [tag] gets the decision ID right before the open call of [wall] runs
  /// (an empty string when the offerwall opens without a decision).
  static void setTag(String wall, NextOfferwallTag tag) {
    final int number = ++_lastNumber;
    _tagCalls[number] = tag;
    _tagCallsByName[wall.trim().toLowerCase()] = tag;
    _call('setTag', <String, Object?>{'wall': wall, 'number': number});
  }

  /// Step 4. Call this where your button opened the offerwall before.
  ///
  /// An app with more than one offerwall button passes [defaultWall]: the name of the offerwall this button opened
  /// before the integration. It opens for this button whenever a decision is not available (instead of the one
  /// registered with isDefault). Leave it out for an app with one button.
  static void show({String placement = 'default', String? defaultWall}) {
    final Map<String, Object?> arguments = <String, Object?>{'placement': placement};
    if (defaultWall != null) arguments['defaultWall'] = defaultWall;
    _call('show', arguments).then((bool passedOn) {
      // The Android or iOS side could not be reached (or has no screen to open from): open the default offerwall here.
      if (!passedOn) unawaited(_openDefaultHere(defaultWall));
    });
  }

  // ---------------------------------------------------------------- internals

  static void _listen() {
    if (_listening) return;
    WidgetsFlutterBinding.ensureInitialized();
    _channel.setMethodCallHandler(_onCall);
    _listening = true;
  }

  /// Passes a call on. Completes with false when it did not arrive; never throws.
  static Future<bool> _call(String method, Map<String, Object?> arguments) async {
    try {
      _listen();
      final Object? answer = await _channel.invokeMethod<Object?>(method, arguments);
      return answer != false;
    } catch (error) {
      debugPrint('NextOfferwall: $method: check that the Android and iOS parts of this package are in the app build ($error)');
      return false;
    }
  }

  static Future<void> _openDefaultHere(String? defaultWall) async {
    // The button's own default offerwall when the app registered it, otherwise the one registered with isDefault.
    final String? ownName = defaultWall?.trim().toLowerCase();
    final NextOfferwallOpen? own = ownName == null ? null : _openCallsByName[ownName];
    final NextOfferwallOpen? open = own ?? _defaultOpenCall;
    if (open == null) {
      debugPrint('NextOfferwall: no default offerwall to open. Register the offerwall your button opens today: registerSdkWall(name, isDefault: true, open: ...)');
      return;
    }
    // It opens without a decision: its tag call gets an empty string first, so that an earlier decision ID is not sent again.
    final NextOfferwallTag? tag = _tagCallsByName[own != null ? ownName : _defaultWallName];
    if (tag != null) {
      try {
        await tag('');
      } catch (error) {
        debugPrint('NextOfferwall: the tag call failed ($error)');
      }
    }
    try {
      final FutureOr<void> running = open();
      if (running is Future<void>) {
        running.catchError((Object error) {
          debugPrint('NextOfferwall: check the open call of your default offerwall ($error)');
        });
      }
    } catch (error) {
      debugPrint('NextOfferwall: check the open call of your default offerwall ($error)');
    }
  }

  static Future<Object?> _onCall(MethodCall call) async {
    try {
      final Map<Object?, Object?> a = (call.arguments as Map<Object?, Object?>?) ?? const <Object?, Object?>{};
      if (call.method == 'open') {
        // Not awaited: the answer goes back with "opened" or "failed" when the open call is done.
        unawaited(_open((a['id'] as num).toInt(), (a['number'] as num).toInt(), (a['tagNumber'] as num?)?.toInt() ?? 0, (a['decisionId'] as String?) ?? ''));
      } else if (call.method == 'cancel') {
        // The wait for this request ended and the default offerwall opened instead: an open call that has not started is skipped.
        _cancelled.add((a['id'] as num).toInt());
        if (_cancelled.length > 64) _cancelled.remove(_cancelled.first);
      }
    } catch (error) {
      debugPrint('NextOfferwall: ${call.method} could not be handled ($error)');
    }
    return null;
  }

  static Future<void> _open(int id, int number, int tagNumber, String decisionId) async {
    try {
      final NextOfferwallOpen? open = _openCalls[number];
      if (open == null) {
        await _call('failed', <String, Object?>{'id': id, 'reason': 'no_open_call'});
        return;
      }
      final NextOfferwallTag? tag = _tagCalls[tagNumber];
      if (tag != null) {
        try {
          await tag(decisionId);
        } catch (error) {
          debugPrint('NextOfferwall: the tag call failed ($error)');
        }
      }
      if (_cancelled.remove(id)) return;
      await open();
      await _call('opened', <String, Object?>{'id': id});
    } catch (error) {
      await _call('failed', <String, Object?>{'id': id, 'reason': error.runtimeType.toString()});
    }
  }
}
