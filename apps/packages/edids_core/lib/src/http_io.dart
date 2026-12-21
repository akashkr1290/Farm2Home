import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

import 'config.dart';

/// Phone (Android/iOS): dart:io client with timeout and optional self-signed certificate.
http.Client createHttpClient() {
  final io = HttpClient()..connectionTimeout = AppConfig.timeout;
  if (AppConfig.allowSelfSigned) io.badCertificateCallback = (_, _, _) => true;
  return IOClient(io);
}

bool isNetworkError(Object e) => e is SocketException || e is TlsException || e is HttpException;

String devicePlatform() => Platform.isIOS ? 'IOS' : 'ANDROID';
