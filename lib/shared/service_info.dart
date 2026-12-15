/// Per-service identity.
///
/// This is the **only** file a service edits when it adopts the shared kit:
/// every other shared module reads these values. Keep them consistent with the
/// package name, the binary name, the image name, the Docker Hub repository and
/// the version tag.
library;

/// Machine-readable id, used for image name, log tags and HMAC domains.
const String serviceSlug = 'lain-ncm-comment-api';

/// Human-facing brand line, rendered in the site header.
const String serviceTitle = 'Lain NCM';

/// One or two words describing the API, rendered under the brand.
const String serviceSubtitle = '评论 API';

/// Released version, reported by `/health`.
const String serviceVersion = '1.0.1';

/// Built-in key used when `API_KEY` and the config file leave it empty.
const String defaultApiKey = 'admin@ncm';

/// Port used when `PORT` is unset.
const int defaultPort = 8384;

/// Default upstream/base URL used when `BASE_URL` is unset: the api-enhanced
/// instance this service reads comments from.
const String defaultBaseUrl = 'http://127.0.0.1:3000';
