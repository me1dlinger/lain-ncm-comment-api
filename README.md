# lain-ncm-comment-api

[![Docker Hub](https://img.shields.io/docker/v/meidlinger1024/lain-ncm-comment-api?logo=docker&label=docker%20hub&color=2496ED)](https://hub.docker.com/r/meidlinger1024/lain-ncm-comment-api)
[![License](https://img.shields.io/badge/license-GPL--3.0-green)](LICENSE)

[English](README.en.md)

基于 [api-enhanced](https://github.com/neteasecloudmusicapienhanced/api-enhanced) 的网易云音乐评论查询服务，提供评论分页、楼中楼、热评、统计、搜索接口与网页控制台。

## 功能

- 评论分页：推荐、热度、时间排序，返回总数、页数与 `hasMore`。
- 楼中楼：列表附带二级评论，或按楼层单独翻页。
- 热评、评论统计、歌曲信息、关键词搜索。
- 资源类型：歌曲、MV、专辑、歌单、电台节目、视频。
- 页面：评论检索、请求日志、接口文档，服务端校验登录 Cookie。
- 静态站点：`site/` 可直接部署到 GitHub Pages，浏览器直连 API。

## 快速开始

### Docker

```sh
docker run -d --name lain-ncm-comment-api \
  -p 8384:8384 \
  -e API_KEY='换成你的密钥' \
  -e BASE_URL=http://127.0.0.1:3000 \
  -v "$PWD/data:/app/data" \
  --restart unless-stopped \
  meidlinger1024/lain-ncm-comment-api:latest
```

`BASE_URL` 指向一个 api-enhanced 实例。打开 `http://<host>:8384/`，用 `API_KEY` 登录。

### Docker Compose

```yaml
services:
  lain-ncm-comment-api:
    image: meidlinger1024/lain-ncm-comment-api:latest
    container_name: lain-ncm-comment-api
    restart: unless-stopped
    ports:
      - "8384:8384"
    environment:
      API_KEY: change-me
      BASE_URL: http://127.0.0.1:3000
      DATA_DIR: /app/data
    volumes:
      - ./data:/app/data
```

```sh
docker compose up -d
```

### 源码

需要 Dart 3.9.2 或更高版本。

```sh
git clone https://github.com/me1dlinger/lain-ncm-comment-api.git
cd lain-ncm-comment-api
dart pub get
API_KEY='换成你的密钥' BASE_URL=http://127.0.0.1:3000 dart run bin/lain_ncm_comment_api.dart
```

## 页面

| 路径 | 内容 |
| --- | --- |
| `/` | 评论检索：按歌曲 ID 或关键词查询，卡片展示，复制与导出 |
| `/logs` | 请求日志：筛选、翻页、汇总 |
| `/docs` | 接口文档：预览与 Markdown 源切换 |
| `/docs?raw=1` | 接口文档的原始 Markdown |
| `/health` | 服务状态：版本、上游、运行时长 |

除 `/health` 和静态资源外，所有页面在服务端检查登录 Cookie；未登录返回登录页，登录后浏览器持有 HttpOnly Cookie。

静态站点 <https://me1dlinger.github.io/lain-ncm-comment-api/> 是纯前端页面，直接调用本服务。API 地址和密钥在页面内填写，密钥加密后保存在浏览器。

## API

| 方法 | 路径 | 说明 |
| --- | --- | --- |
| GET | `/api/classic` | 经典模式：歌曲名 + 歌手名查询评论 |
| GET | `/api/comments` | 评论分页：歌曲 ID 或歌曲名，支持排序、楼层回复、游标 |
| GET | `/api/hot` | 热评 |
| GET | `/api/replies` | 指定评论的回复分页 |
| GET | `/api/stats` | 评论统计 |
| GET | `/api/search` | 关键词搜索歌曲、专辑、歌单等 |
| GET | `/api/song` | 歌曲信息与评论总数 |
| GET | `/api/logs` | 请求日志查询 |
| GET | `/health` | 服务状态 |
| POST | `/api/auth/login` | 页面登录，签发 Cookie |
| POST | `/api/auth/logout` | 清除登录 Cookie |
| GET | `/api/auth/session` | 当前会话状态 |

响应统一为 `{ code, msg, body }`，`code` 与 HTTP 状态码一致，失败时 `body` 为 `null`。缺少或错误密钥返回 `403`，参数错误 `400`，资源不存在 `404`，上游不可读 `502`。完整参数与示例见 [docs/API.md](docs/API.md)。

## 鉴权

密钥来源优先级：环境变量 `API_KEY` > 配置文件 `[api] api_key` > 默认值 `admin@ncm`。同一密钥用于 JSON API 和页面登录。

接口请求携带密钥的任一方式：

- `X-API-Key` 请求头
- `Authorization: Bearer <key>`
- 查询参数 `?api_key=<key>`
- 登录后的会话 Cookie

页面登录使用 `POST /api/auth/login`，JSON 请求体 `{"key":"...","remember":false}`；`remember` 为 `true` 时同时签发 30 天记住 Cookie。会话 Cookie 名为 `lain_ncm_session`（12 小时），记住 Cookie 名为 `lain_ncm_remember`（30 天），均为 `HttpOnly; SameSite=Lax`，HTTPS 下附加 `Secure`。凭记住 Cookie 访问页面或接口时自动续签会话 Cookie。`POST /api/auth/logout` 清除两者。

## 配置

| 环境变量 | 默认值 | 说明 |
| --- | --- | --- |
| `CONFIG_FILE` | `config.conf` | 配置文件路径 |
| `PORT` | `8384` | HTTP 端口 |
| `API_KEY` | `admin@ncm` | API 与页面登录密钥 |
| `DATA_DIR` | `./data` | 数据目录，请求日志写入 `requests.sqlite3` |
| `LOG_RETENTION_DAYS` | `30` | 请求日志保留天数 |
| `RATE_LIMIT_PER_MINUTE` | `600` | 每 IP 每分钟请求上限 |
| `BASE_URL` | `http://127.0.0.1:3000` | api-enhanced 地址 |
| `UPSTREAM_TIMEOUT` | `30` | 上游超时，秒 |
| `CACHE_TTL` | `60` | 上游响应缓存，秒；`0` 关闭 |
| `MAX_REPLIES_PER_COMMENT` | `500` | 单条评论最多拉取的回复数 |
| `REQUEST_LOG_ENABLED` | `true` | 是否记录请求日志 |

环境变量优先于配置文件，配置文件优先于默认值。配置文件按 [config.conf.example](config.conf.example) 的节名读取：`[server]`、`[api]`、`[log]`、`[upstream]`、`[comments]`。镜像内 `CONFIG_FILE` 为 `/app/config.conf`。

## 构建与发布

推送 `v*` 标签触发 [docker-publish.yml](.github/workflows/docker-publish.yml)：

1. `dart pub get`、`dart analyze --fatal-infos`、`dart test`。
2. 在 amd64 与 arm64 运行器上分别编译原生可执行文件。
3. 用 buildx 构建 `linux/amd64`、`linux/arm64` 多平台镜像并推送到 Docker Hub，标签为完整版本号与 `latest`。

需要在仓库配置 `DOCKERHUB_USERNAME` 和 `DOCKERHUB_TOKEN` 两个 secret。

## 开发

```sh
dart pub get
dart analyze --fatal-infos
dart test
```

测试通过内存中的伪上游运行，不访问外网。`dart run bin/lain_ncm_comment_api.dart` 启动后默认监听 `8384`。

## 许可

[GPL-3.0](LICENSE)
