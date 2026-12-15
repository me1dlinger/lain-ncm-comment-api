import 'dart:convert';

import '../shared/service_info.dart';
import 'logs_view.dart';
import 'theme.dart';

/// The request log page served at `/logs`.
///
/// The panel and its script come from the shared kit: filters, paging and the
/// summary are the same on every service. It reads `/api/logs`, which is gated
/// like every other API route.
String renderLogsPage({required String version}) {
  return '''
<!DOCTYPE html>
<html lang="zh-CN">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
<meta name="theme-color" content="#f5f5f7" media="(prefers-color-scheme: light)">
<meta name="theme-color" content="#000000" media="(prefers-color-scheme: dark)">
<title>请求日志 · $serviceTitle</title>
<link rel="icon" href="/assets/favicon.svg" type="image/svg+xml">
<link rel="stylesheet" href="/assets/app.css">
</head>
<body>
${renderHeader(active: 'logs', trailing: '''
  <span class="status-pill"><span class="dot"></span>v${_escape(version)}</span>
  <button class="btn-icon" type="button" id="logout" title="退出登录" aria-label="退出登录">${uiIcon('logout')}</button>
''')}
<main class="container page-pad">
${logsPanel()}
</main>
${renderFooter()}
<div class="toast-stack" id="toast-stack"></div>
<script>window.LAIN_LOGS = ${_jsonForScript({'endpoint': '/api/logs', 'prefix': 'log', 'version': version})};</script>
<script src="/assets/app.js"></script>
<script src="/assets/logs.js"></script>
<script>
(function () {
  'use strict';
  var button = document.getElementById('logout');
  if (!button) return;
  button.addEventListener('click', function () {
    fetch('/api/auth/logout', { method: 'POST', credentials: 'same-origin' })
      .catch(function () { /* cookie may already be gone */ })
      .then(function () { location.replace('/'); });
  });
})();
</script>
</body>
</html>
''';
}

String _escape(String value) => value
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&#39;');

String _jsonForScript(Object? value) =>
    jsonEncode(value).replaceAll('<', r'\u003c').replaceAll('>', r'\u003e');
