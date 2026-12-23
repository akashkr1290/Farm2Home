import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

Future<void>? _loading;

/// Adds Google's map script to the page, once, when the first map opens.
Future<void> loadGoogleMaps(String key) => _loading ??= _load(key).onError((Object e, _) {
  _loading = null; // try again when the next map opens
  throw e;
});

Future<void> _load(String key) {
  final done = Completer<void>();
  globalContext['farm2homeMapReady'] = (() {
    if (!done.isCompleted) done.complete();
  }).toJS;
  final script = web.HTMLScriptElement()
    ..async = true
    ..src = Uri.https('maps.googleapis.com', '/maps/api/js', {
      'key': key,
      'callback': 'farm2homeMapReady',
      'region': 'IN',
    }).toString()
    ..onerror = ((JSAny? _) {
      if (!done.isCompleted) done.completeError(StateError('Google map did not load'));
    }).toJS;
  web.document.head!.append(script);
  return done.future.timeout(const Duration(seconds: 20));
}
