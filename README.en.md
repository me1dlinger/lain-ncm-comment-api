# lain-ncm-comment-api

[![Docker Hub](https://img.shields.io/docker/v/meidlinger1024/lain-ncm-comment-api?logo=docker&label=docker%20hub&color=2496ED)](https://hub.docker.com/r/meidlinger1024/lain-ncm-comment-api)
[![License](https://img.shields.io/badge/license-GPL--3.0-green)](LICENSE)

[简体中文](README.md)

A NetEase Cloud Music comment API built on [api-enhanced](https://github.com/neteasecloudmusicapienhanced/api-enhanced), with comment paging, nested replies, hot comments, stats, search and a web console.

## Features

- Comment paging with recommended, hot and time sorting; total count, page count and `hasMore`.
- Nested replies: included with the list or fetched floor by floor.
- Hot comments, comment stats, song info and keyword search.
- Resource types: songs, MVs, albums, playlists, radio programs and videos.
- Pages: comment search, request log and API docs; the server checks the login cookie.
- Static site: `site/` deploys to GitHub Pages and calls the API from the browser.

## Quick start

### Upstream

This service never talks to NetEase directly; every comment comes from an api-enhanced instance. Point `BASE_URL` at its HTTP address (default port 3000), either a self-hosted api-enhanced image or an existing instance.

### Docker

```sh
docker run -d --name lain-ncm-comment-api \
  -p 8384:8384 \
  -e API_KEY='change-me' \
  -e BASE_URL=http://host.docker.internal:3000 \
  --add-host host.docker.internal:host-gateway \
  -v "$PWD/data:/app/data" \
  --restart unless-stopped \
  meidlinger1024/lain-ncm-comment-api:latest
```

`BASE_URL` points at an api-enhanced instance. Use `host.docker.internal` when the upstream runs on the host (the `--add-host` flag makes it resolve on Linux too), or the container or machine address otherwise. Open `http://<host>:8384/` and sign in with `API_KEY`.

### Docker Compose

Two containers: the api-enhanced upstream and this service, on one bridge network. `BASE_URL` reaches the upstream by service name.

```yaml
services:
  ncm-api:
    image: moefurina/ncm-api:latest
    container_name: ncm-api
    restart: unless-stopped
    networks:
      - app-network

  lain-ncm-comment-api:
    image: meidlinger1024/lain-ncm-comment-api:latest
    container_name: lain-ncm-comment-api
    restart: unless-stopped
    ports:
      - "8384:8384"
    environment:
      PORT: 8384
      BASE_URL: http://ncm-api:3000
      API_KEY: change-me  # replace with your own key
      DATA_DIR: /app/data
    volumes:
      - ./data:/app/data
    depends_on:
      - ncm-api
    networks:
      - app-network

networks:
  app-network:
    driver: bridge
```

`BASE_URL` is the address this service uses to reach api-enhanced:

- Upstream in the same compose file: use the service name, `http://ncm-api:3000`. Inside a container `127.0.0.1` is the container itself, not the upstream.
- Upstream on the host or another machine: use an address reachable from the container network, for example `http://192.168.1.10:3000`.
- A different api-enhanced image or port only changes `BASE_URL`; this image stays as is.

Keep `PORT` and the port mapping consistent; `-p 8385:8384` with `PORT: 8384` also works when only the host port changes.

```sh
docker compose up -d
```

### From source

Requires Dart 3.9.2 or later.

```sh
git clone https://github.com/me1dlinger/lain-ncm-comment-api.git
cd lain-ncm-comment-api
dart pub get
API_KEY='change-me' BASE_URL=http://127.0.0.1:3000 dart run bin/lain_ncm_comment_api.dart
```

## Pages

| Path | Contents |
| --- | --- |
| `/` | Comment search: by song ID or keyword, cards, copy and export |
| `/logs` | Request log: filters, paging and summary |
| `/docs` | API reference: rendered view and Markdown source |
| `/docs?raw=1` | Raw Markdown of the API reference |
| `/health` | Service status: version, upstream, uptime |

Every page except `/health` and static assets checks the login cookie on the server; without a session it returns the login page, and after login the browser holds an HttpOnly cookie.

The static site at <https://me1dlinger.github.io/lain-ncm-comment-api/> is a client-side page that calls this service. The API base URL and key are entered in the page, and the key is stored encrypted in the browser.

## API

| Method | Path | Description |
| --- | --- | --- |
| GET | `/api/classic` | Classic mode: comments by song name and singer name |
| GET | `/api/comments` | Comment paging by song ID or name, with sorting, replies and cursor |
| GET | `/api/hot` | Hot comments |
| GET | `/api/replies` | Reply paging for one comment |
| GET | `/api/stats` | Comment stats |
| GET | `/api/search` | Keyword search for songs, albums, playlists and more |
| GET | `/api/song` | Song info and comment count |
| GET | `/api/logs` | Request log queries |
| GET | `/health` | Service status |
| POST | `/api/auth/login` | Page login, issues cookies |
| POST | `/api/auth/logout` | Clears the login cookies |
| GET | `/api/auth/session` | Current session state |

Responses use the `{ code, msg, body }` envelope; `code` matches the HTTP status and `body` is `null` on failure. A missing or wrong key returns `403`, bad parameters `400`, a missing resource `404`, and an unreadable upstream `502`. See [docs/API.md](docs/API.md) for all parameters and examples.

## Authentication

Key precedence: environment `API_KEY` > config file `[api] api_key` > default `admin@ncm`. The same key covers the JSON API and page login.

An API request may carry the key as any of:

- the `X-API-Key` header
- `Authorization: Bearer <key>`
- the `?api_key=<key>` query parameter
- the session cookie from a page login

Page login uses `POST /api/auth/login` with the JSON body `{"key":"...","remember":false}`; `remember: true` also issues a 30-day cookie. The session cookie is `lain_ncm_session` (12 hours) and the remember cookie is `lain_ncm_remember` (30 days), both `HttpOnly; SameSite=Lax` and `Secure` over HTTPS. A valid remember cookie renews the session cookie on page or API requests. `POST /api/auth/logout` clears both.

## Configuration

| Variable | Default | Description |
| --- | --- | --- |
| `CONFIG_FILE` | `config.conf` | Config file path |
| `PORT` | `8384` | HTTP port |
| `API_KEY` | `admin@ncm` | API and page login key |
| `DATA_DIR` | `./data` | Data directory; the request log lives in `requests.sqlite3` |
| `LOG_RETENTION_DAYS` | `30` | Request log retention in days |
| `RATE_LIMIT_PER_MINUTE` | `600` | Requests per IP per minute |
| `BASE_URL` | `http://127.0.0.1:3000` | api-enhanced base URL; inside a container use a host-reachable address or the compose service name |
| `UPSTREAM_TIMEOUT` | `30` | Upstream timeout in seconds |
| `CACHE_TTL` | `60` | Upstream response cache in seconds; `0` disables |
| `MAX_REPLIES_PER_COMMENT` | `500` | Maximum replies fetched for one comment |
| `REQUEST_LOG_ENABLED` | `true` | Whether to record the request log |

Environment variables win over the config file, and the config file wins over defaults. The file uses the sections in [config.conf.example](config.conf.example): `[server]`, `[api]`, `[log]`, `[upstream]`, `[comments]`. The image sets `CONFIG_FILE` to `/app/config.conf`.

## Build and release

Pushing a `v*` tag runs [docker-publish.yml](.github/workflows/docker-publish.yml):

1. `dart pub get`, `dart analyze --fatal-infos`, `dart test`.
2. Compile the native executables on amd64 and arm64 runners.
3. Build the `linux/amd64` and `linux/arm64` image with buildx and push it to Docker Hub, tagged with the full version and `latest`.

The repository needs `DOCKERHUB_USERNAME` and `DOCKERHUB_TOKEN` secrets.

## Development

```sh
dart pub get
dart analyze --fatal-infos
dart test
```

Tests run against an in-memory fake upstream and do not touch the network. `dart run bin/lain_ncm_comment_api.dart` listens on `8384` by default.

## License

[GPL-3.0](LICENSE)
