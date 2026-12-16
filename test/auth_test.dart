import 'dart:convert';
import 'dart:io';

import 'package:lain_ncm_comment_api/app.dart';
import 'package:lain_ncm_comment_api/app_config.dart';
import 'package:lain_ncm_comment_api/shared/request_log.dart';
import 'package:lain_ncm_comment_api/shared/service_info.dart';
import 'package:lain_ncm_comment_api/web/login_page.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

/// Builds the service with a temporary data directory, so no test writes into
/// the repository.
Future<Handler> newApp({
  String apiKey = 'test-key',
  bool logs = false,
  Directory? dataDir,
}) async {
  final dir = dataDir ?? await Directory.systemTemp.createTemp('ncm-auth-');
  return buildApp(
    AppConfig(
      apiKey: apiKey,
      dataDir: dir.path,
      baseUrl: 'http://fake',
      requestLogEnabled: logs,
      cacheTtl: Duration.zero,
    ),
  );
}

Future<Response> get(Handler app, String path, {Map<String, String>? headers}) async =>
    app(Request('GET', Uri.parse('http://localhost$path'), headers: headers));

List<String> cookiesOf(Response response) {
  final header = response.headers['set-cookie'];
  if (header == null || header.isEmpty) {
    return const [];
  }
  return header.split(RegExp(r',(?=[^;,=]+=)'));
}

String cookieHeader(List<String> cookies) =>
    cookies.map((cookie) => cookie.split(';').first).join('; ');

Map<String, dynamic> envelopeOf(Response response, String body) =>
    jsonDecode(body) as Map<String, dynamic>;

void main() {
  late Handler app;

  setUp(() async {
    app = await newApp();
  });

  group('api key gate', () {
    test('missing key is a 403 envelope', () async {
      final response = await get(app, '/api/logs');
      expect(response.statusCode, 403);
      final body = envelopeOf(response, await response.readAsString());
      expect(body['code'], 403);
      expect(body['msg'], 'forbidden: missing or invalid api key');
    });

    test('X-API-Key is accepted', () async {
      final response = await get(app, '/api/logs', headers: {'x-api-key': 'test-key'});
      expect(response.statusCode, 200);
    });

    test('Bearer is accepted', () async {
      final response = await get(app, '/api/logs', headers: {'authorization': 'Bearer test-key'});
      expect(response.statusCode, 200);
    });

    test('?api_key is accepted', () async {
      final response = await get(app, '/api/logs?api_key=test-key');
      expect(response.statusCode, 200);
    });

    test('a wrong key is refused in every form', () async {
      for (final headers in [
        {'x-api-key': 'nope'},
        {'authorization': 'Bearer nope'},
      ]) {
        expect((await get(app, '/api/logs', headers: headers)).statusCode, 403);
      }
      expect((await get(app, '/api/logs?api_key=nope')).statusCode, 403);
    });

    test('the gate covers every /api route', () async {
      for (final path in [
        '/api/classic',
        '/api/comments',
        '/api/hot',
        '/api/replies',
        '/api/stats',
        '/api/search',
        '/api/song',
        '/api/logs',
      ]) {
        expect((await get(app, path)).statusCode, 403, reason: path);
      }
    });
  });

  group('login', () {
    test('rejects a wrong key with 401', () async {
      final response = await app(
        Request(
          'POST',
          Uri.parse('http://localhost/api/auth/login'),
          body: jsonEncode({'key': 'wrong'}),
        ),
      );
      expect(response.statusCode, 401);
      expect(cookiesOf(response), isEmpty);
    });

    test('rejects a body that is not JSON', () async {
      final response = await app(
        Request('POST', Uri.parse('http://localhost/api/auth/login'), body: 'key=x'),
      );
      expect(response.statusCode, 400);
    });

    test('sets a session cookie, and a remember cookie when asked', () async {
      final response = await app(
        Request(
          'POST',
          Uri.parse('http://localhost/api/auth/login'),
          body: jsonEncode({'key': 'test-key', 'remember': true}),
        ),
      );
      expect(response.statusCode, 200);
      final cookies = cookiesOf(response);
      expect(cookies, hasLength(2));
      expect(cookies.first, startsWith('lain_ncm_session='));
      expect(cookies.any((c) => c.startsWith('lain_ncm_remember=')), isTrue);
      expect(cookies.first, contains('HttpOnly'));
      expect(cookies.first, isNot(contains('test-key')));
      final body = envelopeOf(response, await response.readAsString());
      expect(body['body']['authenticated'], isTrue);
    });

    test('without remember there is only the session cookie', () async {
      final response = await app(
        Request(
          'POST',
          Uri.parse('http://localhost/api/auth/login'),
          body: jsonEncode({'key': 'test-key', 'remember': false}),
        ),
      );
      expect(cookiesOf(response), hasLength(1));
    });

    test('the session cookie opens the API gate', () async {
      final login = await app(
        Request(
          'POST',
          Uri.parse('http://localhost/api/auth/login'),
          body: jsonEncode({'key': 'test-key'}),
        ),
      );
      final cookie = cookieHeader(cookiesOf(login));
      final response = await get(app, '/api/logs', headers: {'cookie': cookie});
      expect(response.statusCode, 200);
    });

    test('a tampered cookie is refused', () async {
      final login = await app(
        Request(
          'POST',
          Uri.parse('http://localhost/api/auth/login'),
          body: jsonEncode({'key': 'test-key'}),
        ),
      );
      final value = cookiesOf(login).first.split(';').first;
      final tampered = '${value.substring(0, value.length - 2)}xx';
      final response = await get(app, '/api/logs', headers: {'cookie': tampered});
      expect(response.statusCode, 403);
    });

    test('logout clears both cookies', () async {
      final response = await app(
        Request('POST', Uri.parse('http://localhost/api/auth/logout')),
      );
      expect(response.statusCode, 200);
      final cookies = cookiesOf(response);
      expect(cookies, hasLength(2));
      expect(cookies.every((c) => c.contains('Max-Age=0')), isTrue);
    });

    test('too many attempts answer 429 with Retry-After', () async {
      Response? last;
      for (var i = 0; i < 25; i++) {
        last = await app(
          Request(
            'POST',
            Uri.parse('http://localhost/api/auth/login'),
            body: jsonEncode({'key': 'wrong'}),
          ),
        );
      }
      expect(last!.statusCode, 429);
      expect(last.headers['retry-after'], isNotNull);
    });
  });

  group('session', () {
    test('is 401 without a cookie', () async {
      final response = await get(app, '/api/auth/session');
      expect(response.statusCode, 401);
      final body = envelopeOf(response, await response.readAsString());
      expect(body['body']['authenticated'], isFalse);
    });

    test('reports the session expiry', () async {
      final login = await app(
        Request(
          'POST',
          Uri.parse('http://localhost/api/auth/login'),
          body: jsonEncode({'key': 'test-key'}),
        ),
      );
      final cookie = cookieHeader(cookiesOf(login));
      final response = await get(app, '/api/auth/session', headers: {'cookie': cookie});
      expect(response.statusCode, 200);
      final body = envelopeOf(response, await response.readAsString());
      expect(body['body']['authenticated'], isTrue);
      expect(body['body']['expiresAt'], isA<String>());
    });

    test('renews from a remember cookie alone, in the same response', () async {
      final login = await app(
        Request(
          'POST',
          Uri.parse('http://localhost/api/auth/login'),
          body: jsonEncode({'key': 'test-key', 'remember': true}),
        ),
      );
      final remember = cookiesOf(login).firstWhere((c) => c.startsWith('lain_ncm_remember='));
      final cookie = remember.split(';').first;
      final response = await get(app, '/api/auth/session', headers: {'cookie': cookie});
      expect(response.statusCode, 200);
      final body = envelopeOf(response, await response.readAsString());
      expect(body['body']['renewed'], isTrue);
      expect(cookiesOf(response), hasLength(1));
      expect(cookiesOf(response).first, startsWith('lain_ncm_session='));
    });
  });

  group('page gate', () {
    Future<String> loginCookie({bool remember = false}) async {
      final login = await app(
        Request(
          'POST',
          Uri.parse('http://localhost/api/auth/login'),
          body: jsonEncode({'key': 'test-key', 'remember': remember}),
        ),
      );
      return cookieHeader(cookiesOf(login));
    }

    /// A marker that only the rendered page carries, never the login card.
    const shellMarkers = {
      '/': 'id="search-form"',
      '/logs': 'id="log-rows"',
      '/docs': 'id="docs-source"',
      '/docs?raw=1': '# API 参考',
    };

    test('every page route answers the login card without a session', () async {
      for (final path in ['/', '/logs', '/docs', '/docs?raw=1']) {
        final response = await get(app, path);
        expect(response.statusCode, 200, reason: path);
        expect(
          response.headers['content-type'],
          contains('text/html'),
          reason: path,
        );
        final html = await response.readAsString();
        expect(html, contains('id="login-form"'), reason: path);
        expect(html, contains('/api/auth/login'), reason: path);
        expect(html, isNot(contains(shellMarkers[path])), reason: path);
        // The login card returns to the same path, query string included.
        expect(
          html,
          contains('var target = ${jsonEncode(path)};'),
          reason: path,
        );
      }
    });

    test('a session opens every page with no key field', () async {
      final cookie = await loginCookie();

      final home = await get(app, '/', headers: {'cookie': cookie});
      expect(home.statusCode, 200);
      final homeHtml = await home.readAsString();
      expect(homeHtml, contains('id="search-form"'));
      expect(homeHtml, isNot(contains('id="login-form"')));

      final logs = await get(app, '/logs', headers: {'cookie': cookie});
      expect(logs.statusCode, 200);
      final logsHtml = await logs.readAsString();
      expect(logsHtml, contains('id="log-rows"'));
      expect(logsHtml, isNot(contains('id="login-form"')));

      final docs = await get(app, '/docs', headers: {'cookie': cookie});
      expect(docs.statusCode, 200);
      final docsHtml = await docs.readAsString();
      expect(docsHtml, contains('id="docs-source"'));
      expect(docsHtml, contains('# API 参考'));
      expect(docsHtml, isNot(contains('id="login-form"')));

      final raw = await get(app, '/docs?raw=1', headers: {'cookie': cookie});
      expect(raw.statusCode, 200);
      expect(raw.headers['content-type'], contains('text/markdown'));
      expect(await raw.readAsString(), startsWith('# API 参考'));

      for (final html in [homeHtml, logsHtml, docsHtml]) {
        expect(html, isNot(contains('id="api-key"')));
        expect(html, isNot(contains('localStorage')));
      }
      // The docs page embeds docs/API.md, which documents the header; the
      // application shells must not build one.
      for (final html in [homeHtml, logsHtml]) {
        expect(html, isNot(contains('X-API-Key')));
      }
    });

    test('page scripts call the API with the session cookie', () async {
      final script = await get(app, '/assets/app.js');
      expect(script.statusCode, 200);
      expect(await script.readAsString(), contains("credentials: 'same-origin'"));
    });

    test('the login card and console use the project controls', () async {
      final card = await (await get(app, '/')).readAsString();
      expect(card, contains('switch-track'));
      expect(card, isNot(contains('accent-color')));

      final cookie = await loginCookie();
      final home = await (await get(app, '/', headers: {'cookie': cookie})).readAsString();
      expect(home, contains('data-dropdown'));
      expect(home, contains('type="hidden" id="sort"'));
      expect(home, contains('type="hidden" id="limit"'));
      expect(home, contains('dropdown-trigger'));
      expect(home, isNot(contains('accent-color')));
      expect(home, isNot(contains('<select')));
    });

    test('a remember cookie renews the session on the page response', () async {
      final login = await app(
        Request(
          'POST',
          Uri.parse('http://localhost/api/auth/login'),
          body: jsonEncode({'key': 'test-key', 'remember': true}),
        ),
      );
      final remember = cookiesOf(login).firstWhere(
        (cookie) => cookie.startsWith('lain_ncm_remember='),
      );
      final response = await get(
        app,
        '/logs',
        headers: {'cookie': remember.split(';').first},
      );
      expect(response.statusCode, 200);
      expect(await response.readAsString(), contains('id="log-rows"'));
      expect(
        cookiesOf(response).any(
          (cookie) =>
              cookie.startsWith('lain_ncm_session=') &&
              !cookie.contains('Max-Age=0'),
        ),
        isTrue,
      );
    });

    test('/health and assets stay public', () async {
      final health = await get(app, '/health');
      expect(health.statusCode, 200);
      final body = envelopeOf(health, await health.readAsString());
      expect(body['body']['status'], 'ok');
      expect(body['body']['version'], serviceVersion);
      expect((await get(app, '/assets/app.css')).statusCode, 200);
      expect((await get(app, '/assets/home.js')).statusCode, 200);
      expect((await get(app, '/favicon.svg')).statusCode, 200);
    });
  });

  group('request log store', () {
    test('records, filters and summarises', () async {
      final dir = await Directory.systemTemp.createTemp('ncm-log-');
      final store = RequestLogStore(file: File('${dir.path}/requests.sqlite3'), retentionDays: 30);
      await store.open();
      addTearDown(() async {
        store.close();
        await dir.delete(recursive: true);
      });

      final now = DateTime.now().toUtc();
      store.record(at: now, method: 'GET', path: 'api/comments', query: 'id=1', ip: '1.1.1.1', status: 200, durationMs: 12);
      store.record(at: now, method: 'GET', path: 'api/stats', query: 'id=1', ip: '2.2.2.2', status: 500, durationMs: 40);
      store.record(at: now, method: 'POST', path: 'api/replies', query: '', ip: '1.1.1.1', status: 404, durationMs: 8);

      final all = store.query();
      expect(all['enabled'], isTrue);
      expect(all['total'], 3);
      final summary = all['summary'] as Map<String, dynamic>;
      expect(summary['success'], 1);
      expect(summary['failed'], 2);

      final failed = store.query(status: '5xx');
      expect(failed['total'], 1);
      expect((failed['items'] as List).single['path'], 'api/stats');

      final byIp = store.query(q: '1.1.1.1');
      expect(byIp['total'], 2);

      final ok = store.query(ok: true);
      expect(ok['total'], 1);

      final posts = store.query(method: 'POST');
      expect(posts['total'], 1);
    });
  });

  group('request log redaction', () {
    test('never stores a key passed in the query string', () async {
      final dir = await Directory.systemTemp.createTemp('ncm-redact-');
      addTearDown(() => dir.delete(recursive: true));
      final logged = await newApp(logs: true, dataDir: dir);

      final stats = await get(
        logged,
        '/api/stats?id=1&api_key=test-key&apikey=secret-two&token=secret-three&key=secret-four&note=keep',
        headers: {'x-api-key': 'test-key'},
      );
      expect(stats.statusCode, isNot(403));

      final response =
          await get(logged, '/api/logs?q=api/stats', headers: {'x-api-key': 'test-key'});
      final body = envelopeOf(response, await response.readAsString());
      final items = (body['body'] as Map<String, dynamic>)['items'] as List;
      expect(items, hasLength(1));
      expect(items.single['query'], 'id=1&note=keep');
    });
  });

  group('config precedence', () {
    test('environment wins over the file, the file over the default', () {
      expect(
        AppConfig.fromValues(
          env: {'API_KEY': 'env-key'},
          file: {'api.api_key': 'file-key'},
        ).apiKey,
        'env-key',
      );
      expect(AppConfig.fromValues(file: {'api.api_key': 'file-key'}).apiKey, 'file-key');
      expect(AppConfig.fromValues().apiKey, 'admin@ncm');
      expect(AppConfig.fromValues(env: {'PORT': '9000'}).port, 9000);
      expect(AppConfig.fromValues(file: {'server.port': '9001'}).port, 9001);
      expect(
        AppConfig.fromValues(file: {'api.wyy_api_base_url': 'http://legacy/'}).baseUrl,
        'http://legacy',
      );
    });
  });

  group('login page', () {
    test('escapes the return target inside the script block', () {
      final page = renderLoginPage(returnTo: '/x</script><script>alert(1)</script>');
      expect(page.contains('</script><script>'), isFalse);
      expect(page.contains(r'\u003c/script\u003e'), isTrue);
    });

    test('refuses protocol-relative and absolute return targets', () {
      for (final target in [
        '//evil.example/',
        'https://evil.example/',
        'javascript:alert(1)',
      ]) {
        final page = renderLoginPage(returnTo: target);
        expect(page.contains('var target = "/";'), isTrue, reason: target);
        expect(page.contains('evil'), isFalse, reason: target);
      }
    });
  });
}
