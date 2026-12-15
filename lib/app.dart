import 'dart:convert';
import 'dart:io';

import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:shelf_router/shelf_router.dart';

import 'app_config.dart';
import 'router/handlers.dart';
import 'service/comment_service.dart';
import 'service/resolve_service.dart';
import 'shared/api_key_auth.dart';
import 'shared/rate_limiter.dart';
import 'shared/request_log.dart';
import 'shared/response.dart';
import 'shared/service_info.dart';
import 'util/https_utils.dart';
import 'web/common_js.dart';
import 'web/docs_page.dart';
import 'web/home_page.dart';
import 'web/login_page.dart';
import 'web/logs_page.dart';
import 'web/logs_view.dart';
import 'web/theme.dart';

/// Builds the whole service: one upstream client, one log store, one handler.
///
/// Middleware runs in this order, and the order is the contract:
///
/// 1. errors — no exception escapes as an HTML stack trace;
/// 2. request log — records the final status, except for the auth routes and
///    the log endpoint itself;
/// 3. CORS — preflight answers before any gate;
/// 4. rate limit — one bucket per client address for `/api/*`;
/// 5. API key gate — everything under `/api/` except `/api/auth/*`;
/// 6. the router.
Future<Handler> buildApp(AppConfig config, {UpstreamClient? upstream}) async {
  final client = upstream ??
      UpstreamClient(
        baseUrl: config.baseUrl,
        timeout: config.upstreamTimeout,
        cacheTtl: config.cacheTtl,
      );
  final resolve = ResolveService(client);
  final comments = CommentService(
    client,
    maxRepliesPerComment: config.maxRepliesPerComment,
  );
  final logs = RequestLogStore(
    file: File(config.requestLogPath),
    retentionDays: config.logRetentionDays,
  );
  if (config.requestLogEnabled) {
    await logs.open();
  }
  return _App(
    config: config,
    auth: ApiKeyAuth(key: config.apiKey, cookiePrefix: 'lain_ncm'),
    limiter: RateLimiter(limit: config.rateLimitPerMinute),
    loginLimiter: RateLimiter(limit: 20),
    logs: logs,
    handlers: Handlers(comments: comments, resolve: resolve),
    startedAt: DateTime.now(),
  ).build();
}

/// The service, as one object: routes, gates and helpers share its state.
class _App {
  _App({
    required this.config,
    required this.auth,
    required this.limiter,
    required this.loginLimiter,
    required this.logs,
    required this.handlers,
    required this.startedAt,
  });

  final AppConfig config;
  final ApiKeyAuth auth;
  final RateLimiter limiter;
  final RateLimiter loginLimiter;
  final RequestLogStore logs;
  final Handlers handlers;
  final DateTime startedAt;

  Handler build() {
    final router = Router();

    // ----- public -----

    router.get('/health', health);
    router.get('/assets/app.css', (Request request) => _asset(appCss, 'text/css'));
    router.get('/assets/app.js', (Request request) => _asset(appJs, 'text/javascript'));
    router.get('/assets/home.js', (Request request) => _asset(homeJs, 'text/javascript'));
    router.get('/assets/logs.js', (Request request) => _asset(logsJs, 'text/javascript'));
    router.get('/assets/docs.js', (Request request) => _asset(docsJs, 'text/javascript'));
    router.get('/assets/favicon.svg', favicon);
    router.get('/favicon.svg', favicon);

    // ----- auth (the only public API routes) -----

    router.post('/api/auth/login', login);
    router.post('/api/auth/logout', logout);
    router.get('/api/auth/session', session);

    // ----- pages (full page gate) -----

    router.get('/', homePage);
    router.get('/logs', logsPage);
    router.get('/docs', docsPage);

    // ----- JSON API (gated by middleware) -----

    router.get('/api/classic', handlers.classic);
    router.get('/api/comments', handlers.commentsPage);
    router.get('/api/hot', handlers.hot);
    router.get('/api/replies', handlers.replies);
    router.get('/api/stats', handlers.stats);
    router.get('/api/search', handlers.search);
    router.get('/api/song', handlers.song);
    router.get('/api/logs', apiLogs);

    return Pipeline()
        .addMiddleware(errorsMiddleware())
        .addMiddleware(logMiddleware())
        .addMiddleware(corsMiddleware())
        .addMiddleware(rateLimitMiddleware())
        .addMiddleware(apiGateMiddleware())
        .addHandler(router.call);
  }

  // ----- handlers -----

  Response health(Request request) {
    return jsonResponse(
      envelope({
        'status': 'ok',
        'service': serviceSlug,
        'version': serviceVersion,
        'upstream': config.baseUrl,
        'uptimeSeconds': DateTime.now().difference(startedAt).inSeconds,
      }),
      status: 200,
    );
  }

  Response favicon(Request request) => Response.ok(
        faviconSvg,
        headers: {
          'Content-Type': 'image/svg+xml; charset=utf-8',
          'Cache-Control': 'public, max-age=86400',
        },
      );

  Future<Response> login(Request request) async {
    final retryAfter = loginLimiter.check('login:${clientAddress(request)}');
    if (retryAfter != null) {
      return failure(429, 'too many login attempts')
          .change(headers: {'Retry-After': '$retryAfter'});
    }
    Object? raw;
    try {
      raw = jsonDecode(await request.readAsString());
    } catch (_) {
      return failure(400, 'body must be JSON');
    }
    if (raw is! Map) {
      return failure(400, 'body must be a JSON object');
    }
    final key = raw['key']?.toString().trim() ?? '';
    if (key.isEmpty) {
      return failure(400, 'key is required');
    }
    if (!auth.verifyKey(key)) {
      return failure(401, 'invalid api key');
    }
    final expiresAt = DateTime.now().add(auth.sessionTtl).toUtc();
    return withCookies(
      jsonResponse(
        envelope({
          'authenticated': true,
          'expiresAt': expiresAt.toIso8601String(),
        }),
        status: 200,
      ),
      auth.loginCookies(request, remember: raw['remember'] == true),
    );
  }

  Future<Response> logout(Request request) async {
    return withCookies(
      jsonResponse(envelope({'authenticated': false}), status: 200),
      auth.logoutCookies(),
    );
  }

  Future<Response> session(Request request) async {
    final expiry = auth.sessionExpiryOf(request);
    if (expiry != null) {
      return jsonResponse(
        envelope({
          'authenticated': true,
          'expiresAt': expiry.toIso8601String(),
        }),
        status: 200,
      );
    }
    if (auth.rememberExpiryOf(request) != null) {
      final renewed = DateTime.now().add(auth.sessionTtl).toUtc();
      return withCookies(
        jsonResponse(
          envelope({
            'authenticated': true,
            'expiresAt': renewed.toIso8601String(),
            'renewed': true,
          }),
          status: 200,
        ),
        auth.renewalCookies(request),
      );
    }
    return jsonResponse(envelope({'authenticated': false}), status: 401);
  }

  Response homePage(Request request) => _page(
        request,
        () => html(renderHomePage(version: serviceVersion)),
      );

  Response logsPage(Request request) => _page(
        request,
        () => html(renderLogsPage(version: serviceVersion)),
      );

  Response docsPage(Request request) => _page(request, () {
        final file = File('docs/API.md');
        if (!file.existsSync()) {
          return Response.notFound(
            'API 文档位于仓库的 docs/API.md',
            headers: {'Content-Type': 'text/plain; charset=utf-8'},
          );
        }
        final markdown = file.readAsStringSync();
        if (param(request, 'raw') == '1') {
          return Response.ok(
            markdown,
            headers: {
              'Content-Type': 'text/markdown; charset=utf-8',
              'Cache-Control': 'no-cache',
            },
          );
        }
        return html(renderDocsPage(markdown: markdown, version: serviceVersion));
      });

  Response apiLogs(Request request) {
    return jsonResponse(
      envelope(logs.query(
        limit: intParam(request, 'limit', fallback: 50, min: 1, max: 200),
        offset: intParam(request, 'offset', fallback: 0, min: 0, max: 1 << 30),
        q: param(request, 'q'),
        status: param(request, 'status'),
        method: param(request, 'method'),
        ok: optionalBool(param(request, 'ok')),
        since: parseSince(param(request, 'since')),
      )),
      status: 200,
    );
  }

  // ----- page helpers -----

  /// Pages are gated on the server: without a valid session the visitor gets
  /// the login card instead of a flash of the console underneath it.
  Response _page(Request request, Response Function() render) {
    if (!auth.isAuthenticated(request)) {
      return html(renderLoginPage(returnTo: _returnTarget(request)));
    }
    final renewal = auth.renewalCookies(request);
    final response = render();
    return renewal.isEmpty ? response : withCookies(response, renewal);
  }

  /// The path plus its query string, so signing in on `/docs?raw=1` returns to
  /// the raw view instead of the rendered article.
  String _returnTarget(Request request) {
    final uri = request.requestedUri;
    if (uri.path.isEmpty) {
      return '/';
    }
    return uri.hasQuery ? '${uri.path}?${uri.query}' : uri.path;
  }

  Response html(String body) => Response.ok(
        body,
        headers: {
          'Content-Type': 'text/html; charset=utf-8',
          'Cache-Control': 'no-store',
        },
      );

  Response withCookies(Response response, List<String> cookies) =>
      response.change(headers: {'set-cookie': cookies});

  // ----- middleware -----

  Middleware corsMiddleware() => (inner) => (request) async {
        if (request.method == 'OPTIONS') {
          return Response(204, headers: apiHeaders);
        }
        final response = await inner(request);
        if (!request.url.path.startsWith('api/')) {
          return response;
        }
        return response.change(
          headers: {
            'Access-Control-Allow-Origin': '*',
            'Access-Control-Allow-Methods': 'GET, POST, PUT, OPTIONS',
            'Access-Control-Allow-Headers': '*',
          },
        );
      };

  Middleware rateLimitMiddleware() => (inner) => (request) async {
        if (!request.url.path.startsWith('api/')) {
          return inner(request);
        }
        final retryAfter = limiter.check(clientAddress(request));
        if (retryAfter == null) {
          return inner(request);
        }
        return failure(429, 'rate limit exceeded')
            .change(headers: {'Retry-After': '$retryAfter'});
      };

  Middleware apiGateMiddleware() => (inner) => (request) async {
        final path = request.url.path;
        if (!path.startsWith('api/') ||
            path.startsWith('api/auth/') ||
            path == 'api/auth') {
          return inner(request);
        }
        if (!auth.isAuthenticated(request)) {
          return failure(403, 'forbidden: missing or invalid api key');
        }
        return inner(request);
      };

  Middleware logMiddleware() => (inner) => (request) async {
        final watch = Stopwatch()..start();
        final response = await inner(request);
        watch.stop();
        final path = request.url.path;
        final recordable = config.requestLogEnabled &&
            path.startsWith('api/') &&
            !path.startsWith('api/auth/') &&
            path != 'api/logs' &&
            path != 'api/logs/';
        if (recordable) {
          logs.record(
            at: DateTime.now(),
            method: request.method,
            path: '/$path',
            query: loggedQuery(request),
            ip: clientAddress(request),
            status: response.statusCode,
            durationMs: watch.elapsedMilliseconds,
            userAgent: request.headers['user-agent'] ?? '',
          );
        }
        return response;
      };

  Middleware errorsMiddleware() => (inner) => (request) async {
        try {
          return await inner(request);
        } catch (error, stack) {
          stderr.writeln(
            '[$serviceSlug] ${request.method} /${request.url.path}: $error\n$stack',
          );
          if (request.url.path.startsWith('api/')) {
            return failure(500, 'internal error');
          }
          return Response.internalServerError(
            body: '500 Internal Server Error',
            headers: {'Content-Type': 'text/plain; charset=utf-8'},
          );
        }
      };
}

/// A static asset, cached briefly so a page reload does not refetch it.
Response _asset(String body, String type) => Response.ok(
      body,
      headers: {
        'Content-Type': '$type; charset=utf-8',
        'Cache-Control': 'public, max-age=300',
      },
    );

/// `?ok=false` must be distinguishable from a missing `?ok`.
bool? optionalBool(String? raw) {
  if (raw == null) {
    return null;
  }
  final value = raw.toLowerCase();
  if (value == 'true' || value == '1') {
    return true;
  }
  if (value == 'false' || value == '0') {
    return false;
  }
  return null;
}

DateTime? parseSince(String? raw) => raw == null ? null : DateTime.tryParse(raw);

/// The query string as recorded, with every credential removed: the API key
/// can arrive as `?api_key=`, `?apikey=`, `?token=` or `?key=`, and none of them
/// may end up in the request log.
String loggedQuery(Request request) {
  final params = Map<String, String>.from(request.requestedUri.queryParameters)
    ..remove('token')
    ..remove('key')
    ..remove('api_key')
    ..remove('apikey');
  if (params.isEmpty) {
    return '';
  }
  return params.entries
      .map(
        (entry) =>
            '${Uri.encodeQueryComponent(entry.key)}=${Uri.encodeQueryComponent(entry.value)}',
      )
      .join('&');
}

/// Starts the service, for `bin/` and tests.
Future<HttpServer> serve(AppConfig config, {Object? address}) async {
  final handler = await buildApp(config);
  return shelf_io.serve(handler, address ?? InternetAddress.anyIPv4, config.port);
}
