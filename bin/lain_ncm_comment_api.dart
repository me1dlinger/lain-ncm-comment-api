import 'dart:io';

import 'package:lain_ncm_comment_api/app.dart';
import 'package:lain_ncm_comment_api/app_config.dart';
import 'package:lain_ncm_comment_api/shared/service_info.dart';

/// Starts the service.
///
/// Configuration comes from `config.conf` and the environment; see the README.
/// The API key and the console share one secret, and it is never printed.
Future<void> main(List<String> args) async {
  final config = await AppConfig.load();
  final server = await serve(config);
  stdout.writeln('$serviceTitle $serviceVersion listening on port ${server.port}');
  stdout.writeln('upstream: ${config.baseUrl}');
  stdout.writeln('console: http://127.0.0.1:${config.port}/');
  if (config.apiKeyIsDefault) {
    stdout.writeln('warning: using the default api key; set API_KEY');
  }
}
