import 'dart:async';
import 'dart:io';
import 'package:flutter/services.dart';
import 'app_store.dart';

/// A loopback-only origin lets Android WebView load ES modules and Blob images
/// without granting file:// access to user storage or requiring a remote CDN.
class AvatarServer {
  AvatarServer(this.store);
  final AppStore store;
  HttpServer? _server;
  Uri get origin => Uri.parse('http://127.0.0.1:${_server!.port}');
  Future<void> start() async {
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server!.listen((request) {
      unawaited(_serve(request));
    });
  }

  Future<void> _serve(HttpRequest request) async {
    try {
      if (request.method != 'GET') {
        request.response.statusCode = 405;
        return;
      }
      request.response.headers.set('Cache-Control', 'no-store');
      request.response.headers.set('X-Content-Type-Options', 'nosniff');
      if (request.uri.path.startsWith('/avatar/')) {
        final id = request.uri.pathSegments.last.replaceFirst(
          RegExp(r'\.mavatar$'),
          '',
        );
        final avatar = store.avatar(id);
        if (avatar == null) {
          request.response.statusCode = 404;
          return;
        }
        request.response.headers.contentType = ContentType.binary;
        await request.response.addStream(File(avatar.path).openRead());
      } else {
        final name = switch (request.uri.path) {
          '/' || '/index.html' => 'index.html',
          '/mesh-avatar.js' => 'mesh-avatar.js',
          _ => null,
        };
        if (name == null) {
          request.response.statusCode = 404;
          return;
        }
        request.response.headers.contentType = ContentType(
          name.endsWith('.js') ? 'application' : 'text',
          name.endsWith('.js') ? 'javascript' : 'html',
          charset: 'utf-8',
        );
        request.response.headers.set(
          'Content-Security-Policy',
          "default-src 'none'; script-src 'self' 'unsafe-inline'; style-src 'unsafe-inline'; img-src blob: data:; connect-src 'self' blob:; worker-src blob:",
        );
        final data = await rootBundle.load('assets/viewer/$name');
        request.response.add(
          data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        );
      }
    } catch (_) {
      request.response.statusCode = 500;
    } finally {
      await request.response.close();
    }
  }

  Future<void> close() async {
    await _server?.close(force: true);
    _server = null;
  }
}
