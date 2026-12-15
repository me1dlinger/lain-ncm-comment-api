# lain-ncm-comment-api

[![Docker Image](https://img.shields.io/badge/docker-meidlinger1024%2Flain--ncm--comment--api-blue)](https://hub.docker.com/r/meidlinger1024/lain-ncm-comment-api)
[![License](https://img.shields.io/badge/license-GPL--3.0-green)](LICENSE)

基于 [api-enhanced](https://github.com/neteasecloudmusicapienhanced/api-enhanced) 的网易云音乐评论查询服务。
对外提供统一 `{ code, msg, body }` 信封、单一 API 密钥、服务端渲染控制台和请求日志。

当前版本 `1.0.0`。

## 功能

- 评论分页：推荐、热度、时间三种排序，返回总数、页数与 `hasMore`。
- 楼中楼：列表可附带二级评论，也可按楼层单独翻页。
- 热评、评论统计、歌曲信息、关键词搜索。
- 资源类型：歌曲、MV、专辑、歌单、电台节目、视频。
- 控制台：评论检索、请求日志、接口文档，全部走整页鉴权。
- 静态站点：`site/` 可直接部署到 GitHub Pages，浏览器直连 API。

## 快速开始

### Docker

```sh
docker run -d --name lain-ncm-comment-api \
  -p 8383:8383 \
  -e API_KEY='换成你的密钥' \
  -e BASE_URL=http://127.0.0.1:3000 \
  --restart unless-stopped \
  meidlinger1024/lain-ncm-comment-api:latest
```

`BASE_URL` 指向一个 api-enhanced 实例。镜像内已包含 `libsqlite3-0`，请求日志默认写入 `/app/data`。

### Docker Compose

```sh
API_KEY='换成你的密钥' BASE_URL=http://127.0.0.1:3000 docker compose up -d
```

`docker-compose.yml` 挂载 `./data:/app/data`，容器重启后日志保留。

### 从源码运行

```sh
dart pub get
dart run bin/lain_ncm_comment_api.dart
```

## 配置

环境变量优先于 `config.conf`，配置文件优先于内置默认值。配置文件不再自动生成，可从
[config.conf.example](config.conf.example) 复制。

| 环境变量 | 配置项 | 默认值 | 说明 |
|---|---|---|---|
| `PORT` | `[server] port` | `8383` | 监听端口 |
| `API_KEY` | `[api] api_key` | `admin@ncm` | API 与控制台共用的唯一密钥 |
| `DATA_DIR` | `[server] data_dir` | `./data` | 请求日志数据库目录 |
| `LOG_RETENTION_DAYS` | `[log] retention_days` | `30` | 日志保留天数，`0` 表示不清理 |
| `RATE_LIMIT_PER_MINUTE` | `[api] rate_limit` | `600` | 每 IP 每分钟 API 请求上限 |
| `BASE_URL` | `[upstream] base_url` | `http://127.0.0.1:3000` | api-enhanced 地址 |
| `UPSTREAM_TIMEOUT` | `[upstream] timeout` | `30` | 上游超时（秒） |
| `CACHE_TTL` | `[upstream] cache_ttl` | `60` | 上游响应缓存（秒），`0` 关闭 |
| `MAX_REPLIES_PER_COMMENT` | `[comments] max_replies` | `500` | 单页每层楼最多回复数 |
| `REQUEST_LOG_ENABLED` | — | `true` | 是否记录请求日志 |
| `CONFIG_FILE` | — | `./config.conf` | 配置文件路径 |

## 鉴权

一个密钥同时打开 API 和控制台。三种请求头方式任选其一：

```sh
curl -H 'X-API-Key: admin@ncm' 'http://127.0.0.1:8383/api/comments?id=186016'
curl -H 'Authorization: Bearer admin@ncm' 'http://127.0.0.1:8383/api/comments?id=186016'
curl 'http://127.0.0.1:8383/api/comments?id=186016&api_key=admin@ncm'
```

浏览器通过 `POST /api/auth/login` 用密钥换取签名 Cookie，之后页面和页面脚本都不再携带密钥。
Cookie 分为 12 小时的会话 Cookie 和可选的 30 天记住 Cookie；密钥轮换会让全部会话立即失效。

所有 `/api/*`（`/api/auth/*` 除外）在缺失或密钥错误时返回 `403` 信封：

```json
{ "code": 403, "msg": "forbidden: missing or invalid api key", "body": null }
```

`GET /`、`/logs`、`/docs` 未登录时由服务端直接返回登录页，不经过前端跳转。
`GET /health` 与 `/assets/*` 公开。

## 接口

| 接口 | 说明 |
|---|---|
| `GET /api/classic` | 经典评论列表：`song_name` + `singer_name`，可选 `album_name` |
| `GET /api/comments` | 分页评论：`id`/`song_id` 或 `song_name`，`sort`、`page`、`pageSize`、`hot`、`reply_limit`、`cursor` |
| `GET /api/hot` | 热评：`id` + 可选 `limit` |
| `GET /api/replies` | 楼中楼：`id` + `comment_id`，可选 `limit`、`time` |
| `GET /api/stats` | 评论数、点赞、分享、乐评数 |
| `GET /api/search` | 关键词搜索：`keywords`，可选 `type`、`limit` |
| `GET /api/song` | 歌曲信息：`id`/`song_id` 或 `song_name` |
| `GET /api/logs` | 请求日志：`limit`、`offset`、`q`、`status`、`method`、`ok`、`since` |
| `GET /health` | 健康检查，公开 |
| `POST /api/auth/login` | 登录，JSON `{ "key": "...", "remember": true }` |
| `POST /api/auth/logout` | 退出，清除 Cookie |
| `GET /api/auth/session` | 当前会话状态，有效时顺带续期 |

响应统一为：

```json
{ "code": 200, "msg": "success", "body": {} }
```

参数、字段、分页方式与错误码见 **[docs/API.md](docs/API.md)**。

## 控制台

| 页面 | 内容 |
|---|---|
| `/` | 评论检索：歌曲 ID 或关键词，评论卡片、复制与导出 |
| `/logs` | 请求日志：按路径、IP、状态、方法、时间筛选 |
| `/docs` | 接口文档，来源为仓库 `docs/API.md` |

统计数字只来自请求日志与上游返回，不做估算。

## 静态站点

`site/` 是纯前端页面，可部署到 GitHub Pages（`.github/workflows/pages.yml`）。
打开后填写 API 地址与密钥，密钥用 WebCrypto AES-GCM 加密，密文存 `localStorage`，
不可导出的 `CryptoKey` 存 IndexedDB；浏览器不支持 WebCrypto 时退回明文存储。
请求直接发往 API，需要服务端允许跨域（本服务默认 `Access-Control-Allow-Origin: *`）。

## 构建与发布

镜像只包含编译好的二进制：

```sh
dart pub get
dart compile exe bin/lain_ncm_comment_api.dart -o build/lain_ncm_comment_api-amd64
docker build --platform linux/amd64 -t lain-ncm-comment-api .
```

推送 `v*` 标签触发 `.github/workflows/docker-publish.yml`：

1. `test`：`dart pub get` → `dart analyze --fatal-infos` → `dart test`
2. `compile`：amd64 与 arm64 各自在对应架构的 runner 上原生编译
3. `publish`：一次多平台 buildx 构建并推送 `1.0.0` 与 `latest`

需要仓库 Secrets：`DOCKERHUB_USERNAME`、`DOCKERHUB_TOKEN`。

## 开发

```sh
dart pub get
dart analyze --fatal-infos
dart test
dart compile exe bin/lain_ncm_comment_api.dart
```

测试使用内置的 `FakeUpstream`，不访问网络。

## 致谢

- [api-enhanced](https://github.com/neteasecloudmusicapienhanced/api-enhanced)：上游数据接口

## License

[GPL-3.0](LICENSE)
