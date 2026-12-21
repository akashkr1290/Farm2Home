import 'package:http/http.dart' as http;

/// Browser preview: the browser handles TLS and timeouts.
http.Client createHttpClient() => http.Client();

bool isNetworkError(Object e) => false;

String devicePlatform() => 'ANDROID';
