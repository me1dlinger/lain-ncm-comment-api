import 'dart:io';

import 'package:lain_ncm_comment_api/shared/service_info.dart';

/// Everything this service reads from the environment or `config.conf`.
///
/// Precedence is always environment → config file → the defaults in
/// [service_info], so a container can be configured entirely with `-e` flags
/// and a long-lived deployment can keep a file instead.
///
/// The shared keys are documented in the kit README:
///
/// | Key | Env | Config |
/// | --- | --- | --- |
/// | Port | `PORT` | `[server] port` |
/// | API key | `API_KEY` | `[api] api_key` |
/// | Data dir | `DATA_DIR` | `[server] data_dir` |
/// | Log retention | `LOG_RETENTION_DAYS` | `[log] retention_days` |
/// | Rate limit | `RATE_LIMIT_PER_MINUTE` | `[api] rate_limit` |
/// | Upstream | `BASE_URL` | `[upstream] base_url` |
///
/// Service-specific additions: `UPSTREAM_TIMEOUT` / `[upstream] timeout`
/// (seconds), `CACHE_TTL` / `[upstream] cache_ttl` (seconds, 0 disables) and
/// `MAX_REPLIES_PER_COMMENT` / `[comments] max_replies`.
///
/// Two keys from the previous release are still read so an existing
/// `config.conf` keeps working: `wyy_api_base_url` and `default_port` (both
/// lived under `[api]`). `username`/`password` are ignored — the API key
/// replaced them.
class AppConfig {
  const AppConfig({
    this.port = defaultPort,
    this.apiKey = defaultApiKey,
    this.dataDir = './data',
    this.logRetentionDays = 30,
    this.rateLimitPerMinute = 600,
    this.baseUrl = defaultBaseUrl,
    this.upstreamTimeout = const Duration(seconds: 30),
    this.maxRepliesPerComment = 500,
    this.cacheTtl = const Duration(seconds: 60),
    this.requestLogEnabled = true,
    this.configFilePath = 'config.conf',
  });

  /// Listening port.
  final int port;

  /// The one secret that opens both the JSON API and the console. Never
  /// logged, echoed or embedded in a page.
  final String apiKey;

  /// Where the request log database lives.
  final String dataDir;

  /// How many days of request log rows are kept; zero or negative keeps all.
  final int logRetentionDays;

  /// API requests allowed per client address and minute.
  final int rateLimitPerMinute;

  /// Base URL of the api-enhanced instance, without a trailing slash.
  final String baseUrl;

  /// How long one upstream request may take.
  final Duration upstreamTimeout;

  /// Upper bound on how many second level replies one request may fetch for
  /// every top level comment on the page.
  final int maxRepliesPerComment;

  /// How long an upstream answer is reused. Zero disables the cache.
  final Duration cacheTtl;

  /// Whether `/api/*` calls are written to the request log.
  final bool requestLogEnabled;

  /// Path of the INI file that was read (it need not exist).
  final String configFilePath;

  String get requestLogPath => '$dataDir/requests.sqlite3';

  bool get apiKeyIsDefault => apiKey == defaultApiKey;

  /// Reads the config file named by `CONFIG_FILE` (default `config.conf`) and
  /// overlays the environment on top of it.
  static Future<AppConfig> load({Map<String, String>? environment}) async {
    final env = environment ?? Platform.environment;
    final path = _firstNonEmpty([env['CONFIG_FILE'], 'config.conf'])!;
    final file = await _readIni(File(path));
    return AppConfig.fromValues(env: env, file: file, configFilePath: path);
  }

  /// Builds a config from already-read containers; exposed for tests and for
  /// deployments that do not use a file at all.
  factory AppConfig.fromValues({
    Map<String, String> env = const {},
    Map<String, String> file = const {},
    String configFilePath = 'config.conf',
  }) {
    String read(String envKey, String sectionKey, String fallback, {String? legacy}) {
      final fromEnv = env[envKey]?.trim();
      if (fromEnv != null && fromEnv.isNotEmpty) {
        return fromEnv;
      }
      final fromFile = file[sectionKey]?.trim();
      if (fromFile != null && fromFile.isNotEmpty) {
        return fromFile;
      }
      if (legacy != null) {
        final fromLegacy = file[legacy]?.trim();
        if (fromLegacy != null && fromLegacy.isNotEmpty) {
          return fromLegacy;
        }
      }
      return fallback;
    }

    int readInt(String envKey, String sectionKey, int fallback, {String? legacy}) {
      return int.tryParse(read(envKey, sectionKey, '', legacy: legacy)) ??
          fallback;
    }

    final baseUrl = read('BASE_URL', 'upstream.base_url', defaultBaseUrl,
            legacy: 'api.wyy_api_base_url')
        .replaceFirst(RegExp(r'/+$'), '');
    final timeout = readInt('UPSTREAM_TIMEOUT', 'upstream.timeout', 30);
    final cacheTtl = readInt('CACHE_TTL', 'upstream.cache_ttl', 60);
    final maxReplies = readInt(
      'MAX_REPLIES_PER_COMMENT',
      'comments.max_replies',
      500,
    );

    return AppConfig(
      port: readInt('PORT', 'server.port', defaultPort,
          legacy: 'api.default_port'),
      apiKey: read('API_KEY', 'api.api_key', defaultApiKey),
      dataDir: read('DATA_DIR', 'server.data_dir', './data'),
      logRetentionDays:
          readInt('LOG_RETENTION_DAYS', 'log.retention_days', 30),
      rateLimitPerMinute:
          readInt('RATE_LIMIT_PER_MINUTE', 'api.rate_limit', 600),
      baseUrl: baseUrl,
      upstreamTimeout: Duration(seconds: timeout <= 0 ? 30 : timeout),
      maxRepliesPerComment: maxReplies < 0 ? 0 : maxReplies,
      cacheTtl: cacheTtl <= 0 ? Duration.zero : Duration(seconds: cacheTtl),
      requestLogEnabled:
          !const {'0', 'false', 'no', 'off'}
              .contains((env['REQUEST_LOG_ENABLED'] ?? 'true').toLowerCase()),
      configFilePath: configFilePath,
    );
  }

  /// Flattens an INI file to `section.key` entries. Lines outside a section
  /// keep their bare key. Missing files yield an empty map.
  static Future<Map<String, String>> _readIni(File file) async {
    final map = <String, String>{};
    if (!await file.exists()) {
      return map;
    }
    final lines = await file.readAsLines();
    var section = '';
    for (final line in lines) {
      final trimmed = line.trim();
      if (trimmed.isEmpty || trimmed.startsWith(';') || trimmed.startsWith('#')) {
        continue;
      }
      if (trimmed.startsWith('[') && trimmed.endsWith(']')) {
        section = trimmed.substring(1, trimmed.length - 1).trim();
        continue;
      }
      final index = trimmed.indexOf('=');
      if (index <= 0) {
        continue;
      }
      final key = trimmed.substring(0, index).trim();
      final value = trimmed.substring(index + 1).trim();
      map[section.isEmpty ? key : '$section.$key'] = value;
    }
    return map;
  }

  static String? _firstNonEmpty(List<String?> values) {
    for (final value in values) {
      if (value != null && value.trim().isNotEmpty) {
        return value.trim();
      }
    }
    return null;
  }
}
