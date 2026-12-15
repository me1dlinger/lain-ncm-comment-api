# 静态站点

纯前端页面，部署在 GitHub Pages 上，直接调用 lain-ncm-comment-api 的接口。

## 部署

`.github/workflows/pages.yml` 在 `site/` 变更推送到 `main` 时自动发布：仓库
Settings → Pages → Source 选择 GitHub Actions 即可。

## 使用

1. 打开页面，点击右上角「设置」。
2. 填写 API 地址（如 `https://ncm.example.com`）与 API 密钥。
3. 按歌曲 ID 或关键词搜索评论。

密钥用 WebCrypto AES-GCM 加密：密文存于 `localStorage`，不可导出的 `CryptoKey`
存于 IndexedDB（数据库 `lain_ncm_site`）。浏览器不支持 WebCrypto 或 IndexedDB 时退回
明文存储，页面会提示这一降级。请求以 `X-API-Key` 头发送，因此服务端必须允许跨域。

## 本地预览

```sh
python3 -m http.server 8080 --directory site
```
