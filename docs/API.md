# API 参考

业务接口只接受 `GET`（`/api/auth/*` 除外），统一返回 `{ code, msg, body }` 信封。`code` 与 HTTP 状态码一致，
失败时 `body` 为 `null`。响应头包含 `Content-Type: application/json; charset=utf-8` 和
`Access-Control-Allow-Origin: *`。

## 鉴权

除 `/health`、`/assets/*` 与 `/api/auth/*` 外，所有接口都需要 API 密钥。三种方式任选其一：

```sh
curl -H 'X-API-Key: admin@ncm' 'http://127.0.0.1:8384/api/stats?id=186016'
curl -H 'Authorization: Bearer admin@ncm' 'http://127.0.0.1:8384/api/stats?id=186016'
curl 'http://127.0.0.1:8384/api/stats?id=186016&api_key=admin@ncm'
```

密钥缺失或错误：

```json
{ "code": 403, "msg": "forbidden: missing or invalid api key", "body": null }
```

浏览器登录后也可用签名 Cookie 调用。登录接口：

```sh
curl -c cookies.txt -H 'Content-Type: application/json' \
  -d '{"key":"admin@ncm","remember":true}' \
  http://127.0.0.1:8384/api/auth/login
curl -b cookies.txt 'http://127.0.0.1:8384/api/comments?id=186016'
```

`remember` 为 `true` 时额外下发 30 天记住 Cookie，会话 Cookie 有效期 12 小时。
`POST /api/auth/logout` 清除两者。`GET /api/auth/session` 返回
`{"authenticated":true,"expiresAt":"..."}`，仅凭记住 Cookie 通过时会带
`"renewed":true` 并在同一响应里续签会话 Cookie。

## 通用参数

| 参数 | 取值 | 默认 |
|---|---|---|
| `type` | `song`/`mv`/`playlist`/`album`/`dj`/`video`，或 `0`–`5` | `song` |
| `sort` | `recommended`/`time`/`hot`，或 `1`/`2`/`3` | `recommended` |
| `page` | 1–1000 | `1` |
| `pageSize` | 1–100 | `20` |
| `hot` | `true`/`false` 或 `1`/`0` | `true` |
| `reply_limit` | 0–50，每条评论附带的回复数 | `3` |

排序码：`1` 推荐、`2` 热度、`3` 时间。资源类型：`0` 歌曲、`1` MV、`2` 歌单、
`3` 专辑、`4` 电台节目、`5` 视频。

## GET /api/classic

经典评论列表。按歌名与歌手解析歌曲，返回热评在前、普通评论在后的扁平数组。

| 参数 | 必填 | 说明 |
|---|---|---|
| `song_name` | 是 | 歌名 |
| `singer_name` | 是 | 歌手 |
| `album_name` | 否 | 专辑，用于缩小搜索范围 |

缺少歌名或歌手时返回纯文本 `400 params error`。找不到歌曲时返回空数组。

```sh
curl -H 'X-API-Key: admin@ncm' \
  'http://127.0.0.1:8384/api/classic?song_name=晴天&singer_name=周杰伦'
```

```json
{ "code": 200, "msg": "success", "body": [ { "id": "186016", "commentId": "..." } ] }
```

## GET /api/comments

分页评论。用 `id`（或 `song_id`）直接查，或用 `song_name` 由服务端解析。
两者都没有时返回 `400`。

| 参数 | 说明 |
|---|---|
| `id` / `song_id` | 资源 ID；歌曲即歌曲 ID |
| `song_name` | 歌名，仅 `type=song` 可用 |
| `singer_name` / `artist` | 歌手，辅助解析 |
| `album_name` | 专辑，辅助解析 |
| `page`、`pageSize` | 分页 |
| `sort` | 排序 |
| `hot` | 是否附带热评 |
| `reply_limit` | 每条评论附带的二级回复数 |
| `cursor` | 时间排序时直接读取某一页的游标 |

`body` 字段：`id`、`type`、`typeName`、`resolvedBy`（`id` 或 `search`）、`total`、
`page`、`pageNo`、`pageSize`、`pageCount`、`hasMore`、`sort`、`nextCursor`、
`repliesPerComment`、`song`、`hotComments`、`comments`。

时间排序按游标翻页：第一页返回 `nextCursor`，下一页把它作为 `cursor` 传入，同时
`page` 递增。找不到歌曲返回 `404`。

```sh
curl -H 'X-API-Key: admin@ncm' \
  'http://127.0.0.1:8384/api/comments?id=186016&sort=hot&page=1&pageSize=20&reply_limit=3'
```

## GET /api/hot

热评，按资源 ID。

| 参数 | 必填 | 说明 |
|---|---|---|
| `id` / `song_id` | 是 | 资源 ID |
| `type` | 否 | 资源类型 |
| `limit` | 否 | 1–100，默认 20 |

`body`：`id`、`type`、`typeName`、`total`、`hotComments`。

## GET /api/replies

某条评论下的二级评论。

| 参数 | 必填 | 说明 |
|---|---|---|
| `id` / `song_id` | 是 | 资源 ID |
| `comment_id` / `parentCommentId` | 是 | 父评论 ID |
| `limit` | 否 | 1–100，默认 20 |
| `time` | 否 | 上一页最后一条的 `createTimeMillis`，用于继续翻页 |

`body`：`id`、`type`、`typeName`、`commentId`、`total`、`hasMore`、`nextTime`、`replies`。
上游读取失败返回 `502`。

## GET /api/stats

评论数、点赞、分享、乐评数，来自上游 `/comment/info/list`。

| 参数 | 必填 |
|---|---|
| `id` / `song_id` | 是 |
| `type` | 否 |

`body`：`id`、`type`、`typeName`、`threadId`、`commentCount`、`commentCountDesc`、
`likedCount`、`shareCount`、`musicianCommentCount`。上游失败返回 `502`。

## GET /api/search

关键词搜索。

| 参数 | 必填 | 说明 |
|---|---|---|
| `keywords` / `query` | 是 | 关键词 |
| `type` | 否 | `song`(1)、`album`(10)、`artist`(100)、`playlist`(1000)、`mv`(1004)、`user`(1002)；默认 1 |
| `limit` | 否 | 1–100，默认 30 |

`body`：`keywords`、`type`、`total`、`songs`。每个命中含 `kind`、`id`、`name`、
`artist`、`album`、`coverUrl`、`duration`、`commentCount`。

## GET /api/song

歌曲信息。

| 参数 | 必填 | 说明 |
|---|---|---|
| `id` / `song_id` | 二选一 | 歌曲 ID |
| `song_name` | 二选一 | 歌名，可配 `singer_name`、`album_name` |

`body`：`songId`、`id`、`name`、`artist`、`album`、`coverUrl`、`duration`、
`commentCount`、`commentCountDesc`、`likedCount`。找不到返回 `404`。

## GET /api/logs

请求日志，按时间倒序。只记录 `/api/*`，排除 `/api/auth/*` 与 `/api/logs` 自身。
`?api_key=` 的值在入库前替换为 `[redacted]`。

| 参数 | 说明 |
|---|---|
| `limit` | 1–200，默认 50 |
| `offset` | 偏移，默认 0 |
| `q` | 匹配路径、IP 或查询串 |
| `status` | `2xx`/`3xx`/`4xx`/`5xx` 或具体状态码 |
| `method` | HTTP 方法 |
| `ok` | `true`/`false` |
| `since` | ISO 8601 时间，只保留之后的行 |

`body`：`enabled`、`items`、`total`、`limit`、`offset`、`summary`。
`items` 每行含 `id`、`createdAt`、`method`、`path`、`query`、`ip`、`status`、`ok`、
`durationMs`、`userAgent`。`summary` 含 `total`、`success`、`failed`、`successRate`、
`avgDurationMs`、`maxDurationMs`。

## GET /health

公开。返回服务名、版本、上游地址与运行秒数：

```json
{ "code": 200, "msg": "success", "body": { "status": "ok", "service": "lain-ncm-comment-api", "version": "1.0.2", "upstream": "http://127.0.0.1:3000", "uptimeSeconds": 12 } }
```

## 页面

| 路径 | 说明 |
|---|---|
| `GET /` | 控制台评论检索；未登录返回登录页 |
| `GET /logs` | 请求日志；未登录返回登录页 |
| `GET /docs` | 本文档渲染页；未登录返回登录页 |
| `GET /assets/*` | 样式与脚本，公开 |

## 评论字段

`comments`、`hotComments`、`replies` 中的评论对象：

| 字段 | 类型 | 说明 |
|---|---|---|
| `id` | string | 所属资源 ID |
| `commentId` | string | 评论 ID |
| `nick` | string | 昵称 |
| `avatarurl` / `avatarUrl` | string | 头像 |
| `content` | string | 正文 |
| `praiseNum` | int | 点赞数 |
| `createTime` | int | Unix 秒 |
| `createTimeMillis` | int | Unix 毫秒 |
| `createTimeStr` | string | 上游渲染的日期 |
| `ipLocation` | string | IP 属地 |
| `type` | int | `0`/`1` 热评，`2` 普通 |
| `isHot` | bool | 是否热评 |
| `userId` | string | 用户 ID |
| `isVip`、`vipType` | bool / int | 会员信息 |
| `parentCommentId` | string | 父评论 ID，楼中楼回复才有 |
| `replyCount` | int | 实际回复数 |
| `replies` | array | 已附带的二级回复 |
| `repliesHasMore` | bool | 是否还有未取回的回复 |

## 错误码

| 状态 | 场景 |
|---|---|
| `400` | 参数缺失或格式错误 |
| `401` | 登录密钥错误 |
| `403` | API 密钥缺失或错误 |
| `404` | 歌曲不存在 |
| `429` | 触发速率限制，响应带 `Retry-After`（秒） |
| `500` | 服务内部错误 |
| `502` | 上游读取失败 |

错误同样是信封：

```json
{ "code": 404, "msg": "song not found: 不存在的歌名", "body": null }
```
