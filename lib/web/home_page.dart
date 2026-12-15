import 'dart:convert';

import '../shared/service_info.dart';
import 'theme.dart';

/// The work surface served at `/`.
///
/// One search field starts a query: a song id loads that song's comments, a
/// keyword lists matching songs. Results stay on the page and can be copied or
/// exported as JSON. The markup is server rendered and empty until the first
/// query; everything below that is filled by `/assets/home.js`.
String renderHomePage({required String version}) {
  return '''
<!DOCTYPE html>
<html lang="zh-CN">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
<meta name="theme-color" content="#f5f5f7" media="(prefers-color-scheme: light)">
<meta name="theme-color" content="#000000" media="(prefers-color-scheme: dark)">
<title>评论检索 · $serviceTitle</title>
<link rel="icon" href="/assets/favicon.svg" type="image/svg+xml">
<link rel="stylesheet" href="/assets/app.css">
<style>
$homeCss
</style>
</head>
<body>
${renderHeader(active: 'home', trailing: '''
  <span class="status-pill"><span class="dot"></span>v${_escape(version)}</span>
  <button class="btn-icon" type="button" id="logout" title="退出登录" aria-label="退出登录">${uiIcon('logout')}</button>
''')}
<main class="container">
  <section class="hero">
    <h1>评论检索</h1>
  </section>

  <form class="search-card" id="search-form" role="search">
    <div class="search-field">
      ${uiIcon('search')}
      <input id="query" name="query" type="search" placeholder="歌曲 ID、歌名或关键词" autocomplete="off" spellcheck="false" aria-label="歌曲 ID 或关键词" autofocus>
      <button class="btn btn-primary" type="submit" id="search-button">检索</button>
    </div>
    <div class="search-options">
      <div class="field grow">
        <span class="field-label">方式</span>
        <div class="segmented" id="mode" role="tablist" aria-label="检索方式">
          <button type="button" class="active" data-mode="id">歌曲 ID</button>
          <button type="button" data-mode="keyword">关键词</button>
        </div>
      </div>
      <label class="field" id="sort-field">
        <span class="field-label">排序</span>
        <span class="select-wrap">
          <select class="field-select" id="sort" aria-label="排序">
            <option value="recommended">推荐</option>
            <option value="time">最新</option>
            <option value="hot">最热</option>
          </select>
          ${uiIcon('chevron')}
        </span>
      </label>
      <label class="field">
        <span class="field-label">每次</span>
        <span class="select-wrap">
          <select class="field-select" id="limit" aria-label="每次数量">
            <option value="20" selected>20 条</option>
            <option value="50">50 条</option>
            <option value="100">100 条</option>
          </select>
          ${uiIcon('chevron')}
        </span>
      </label>
    </div>
    <p class="search-hints"><span>示例</span> <button class="link-btn" type="button" data-example="id:186016">186016</button> <button class="link-btn" type="button" data-example="keyword:晴天">晴天</button></p>
  </form>

  <section class="results-section" aria-live="polite">
    <div class="section-head">
      <h2>结果</h2>
      <span class="section-meta" id="results-meta"></span>
      <div class="toolbar-right result-actions" id="result-actions" hidden>
        <button class="btn btn-quiet btn-sm" type="button" id="copy-results">${uiIcon('copy')}<span>复制 JSON</span></button>
        <button class="btn btn-quiet btn-sm" type="button" id="export-results">${uiIcon('download')}<span>导出 JSON</span></button>
      </div>
    </div>
    <div id="song-banner" hidden></div>
    <div class="comment-list" id="results"></div>
    <div class="empty-state" id="results-empty">
      <div class="empty-icon">${uiIcon('search')}</div>
      <h3>尚未检索</h3>
      <p>输入歌曲 ID 或关键词开始。</p>
    </div>
    <div class="load-more-row" id="load-more-row" hidden>
      <button class="btn btn-secondary" type="button" id="load-more">加载更多</button>
    </div>
  </section>
</main>
${renderFooter()}
<div class="toast-stack" id="toast-stack"></div>
<script>window.LAIN_HOME = ${_jsonForScript({'version': version})};</script>
<script src="/assets/app.js"></script>
<script src="/assets/home.js"></script>
</body>
</html>
''';
}

/// Styles only this page needs. Everything shared — panels, buttons, fields,
/// radii — comes from `app.css` so the three pages stay one design.
const String homeCss = r'''
.comment-list { display: flex; flex-direction: column; gap: 12px; }
.comment-card {
  background: var(--panel); border: 1px solid var(--line); border-radius: var(--radius-md);
  padding: 16px 18px; box-shadow: var(--card-shadow); display: flex; flex-direction: column; gap: 10px;
}
.comment-head { display: flex; align-items: center; gap: 10px; }
.avatar {
  width: 34px; height: 34px; flex: none; border-radius: 50%; display: grid; place-items: center;
  background: var(--panel-muted); color: var(--text-secondary); font-size: 13px; font-weight: 600;
  border: 1px solid var(--line);
}
.comment-who { display: flex; flex-direction: column; gap: 2px; min-width: 0; flex: 1; }
.comment-author { font-size: 14px; font-weight: 600; color: var(--text); overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
.comment-sub { font-size: 12px; color: var(--text-tertiary); display: flex; gap: 6px; align-items: center; flex-wrap: wrap; }
.comment-like { display: inline-flex; align-items: center; gap: 4px; color: var(--text-secondary); font-size: 12px; font-variant-numeric: tabular-nums; }
.comment-like svg { width: 14px; height: 14px; }
.comment-body { font-size: 14px; line-height: 1.65; color: var(--text); white-space: pre-wrap; overflow-wrap: anywhere; margin: 0; }
.comment-replies { display: flex; flex-direction: column; gap: 8px; padding-left: 44px; }
.reply-item { background: var(--panel-soft); border: 1px solid var(--line); border-radius: var(--radius-sm); padding: 9px 12px; }
.reply-item .reply-who { display: flex; gap: 8px; align-items: baseline; margin-bottom: 4px; }
.reply-item strong { font-size: 12.5px; }
.reply-item time { font-size: 11.5px; color: var(--text-tertiary); }
.reply-item p { margin: 0; font-size: 13px; line-height: 1.6; white-space: pre-wrap; overflow-wrap: anywhere; }
.comment-foot { display: flex; gap: 12px; align-items: center; flex-wrap: wrap; font-size: 12px; color: var(--text-tertiary); }
.song-banner {
  background: var(--panel); border: 1px solid var(--line); border-radius: var(--radius-md);
  padding: 14px 18px; box-shadow: var(--card-shadow); margin-bottom: 14px;
  display: flex; align-items: center; gap: 12px; flex-wrap: wrap;
}
.song-banner .song-title { font-size: 15px; font-weight: 600; }
.song-banner .song-sub { font-size: 12.5px; color: var(--text-secondary); }
.song-banner .toolbar-right { margin-left: auto; }
.hit-card {
  background: var(--panel); border: 1px solid var(--line); border-radius: var(--radius-md);
  padding: 13px 16px; box-shadow: var(--card-shadow); display: flex; align-items: center; gap: 12px;
}
.hit-main { min-width: 0; flex: 1; display: flex; flex-direction: column; gap: 2px; }
.hit-title { font-size: 14px; font-weight: 600; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
.hit-sub { font-size: 12px; color: var(--text-secondary); overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
.result-actions { display: flex; gap: 8px; margin-left: auto; }
.section-head { flex-wrap: wrap; }
@media (max-width: 560px) {
  .comment-replies { padding-left: 0; }
  .comment-head { align-items: flex-start; }
  .song-banner .toolbar-right { margin-left: 0; }
}
''';

String _escape(String value) => value
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&#39;');

String _jsonForScript(Object? value) =>
    jsonEncode(value).replaceAll('<', r'\u003c').replaceAll('>', r'\u003e');

/// The page script, served as `/assets/home.js`.
String get homeJs => r'''
(function () {
  'use strict';
  const L = window.Lain;
  const { $, $$, escapeHtml, formatNumber, relativeTime, toast, copyText, downloadText, requestJSON } = L;

  const state = {
    mode: 'id', page: 1, limit: 20, sort: 'recommended',
    keyword: '', songId: '', comments: [], lastPayload: null, loading: false
  };

  const els = {
    form: $('#search-form'), query: $('#query'), mode: $('#mode'), sort: $('#sort'),
    limit: $('#limit'), results: $('#results'), meta: $('#results-meta'),
    empty: $('#results-empty'), banner: $('#song-banner'), more: $('#load-more-row'),
    actions: $('#result-actions'), logout: $('#logout'), sortField: $('#sort-field')
  };

  const ICON_HEART = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><path d="M12 20s-7.5-4.4-7.5-9.5A4.5 4.5 0 0 1 12 7a4.5 4.5 0 0 1 7.5 3.5C19.5 15.6 12 20 12 20Z"/></svg>';

  function initials(name) {
    const value = String(name || '').trim();
    return value ? Array.from(value).slice(0, 1).join('').toUpperCase() : '?';
  }

  function timeText(comment) {
    if (comment.createTimeStr) return comment.createTimeStr;
    if (comment.createTime) return relativeTime(new Date(comment.createTime * 1000));
    return '—';
  }

  function songUrl(id) {
    return 'https://music.163.com/#/song?id=' + encodeURIComponent(String(id));
  }

  function replyHtml(reply) {
    return '<div class="reply-item">' +
      '<div class="reply-who"><strong>' + escapeHtml(reply.nick || '匿名用户') + '</strong><time>' + escapeHtml(timeText(reply)) + '</time></div>' +
      '<p>' + escapeHtml(reply.content) + '</p></div>';
  }

  function commentHtml(comment) {
    const replies = Array.isArray(comment.replies) ? comment.replies : [];
    const replyBlock = replies.length
      ? '<div class="comment-replies">' + replies.map(replyHtml).join('') + '</div>'
      : '';
    const badge = comment.isHot ? ' <span class="chip">热门</span>' : '';
    const more = comment.replyCount > replies.length
      ? '<span>共 ' + formatNumber(comment.replyCount) + ' 条回复</span>'
      : '';
    return '<article class="comment-card">' +
      '<div class="comment-head">' +
        '<span class="avatar" aria-hidden="true">' + escapeHtml(initials(comment.nick)) + '</span>' +
        '<div class="comment-who"><strong class="comment-author">' + escapeHtml(comment.nick || '匿名用户') + '</strong>' +
          '<span class="comment-sub"><span>' + escapeHtml(timeText(comment)) + '</span>' +
          (comment.ipLocation ? '<span>' + escapeHtml(comment.ipLocation) + '</span>' : '') + '</span></div>' +
        '<span class="comment-like" title="点赞">' + ICON_HEART + formatNumber(comment.praiseNum) + '</span>' +
      '</div>' +
      '<p class="comment-body">' + escapeHtml(comment.content) + '</p>' +
      replyBlock +
      '<div class="comment-foot">' + badge + more + '</div>' +
    '</article>';
  }

  function renderBanner(payload) {
    if (state.mode !== 'id') {
      els.banner.hidden = true;
      els.banner.innerHTML = '';
      return;
    }
    const song = payload && payload.song ? payload.song : {};
    const id = payload && payload.id ? payload.id : state.songId;
    const title = song.name && String(song.name).trim() ? escapeHtml(song.name) : '歌曲 ' + escapeHtml(String(id));
    const sub = [song.artist, song.album].filter(Boolean).map(escapeHtml).join(' · ');
    els.banner.innerHTML = '<div class="song-banner">' +
      '<div><div class="song-title">' + title + '</div>' +
      (sub ? '<div class="song-sub">' + sub + '</div>' : '') + '</div>' +
      '<div class="toolbar-right"><a class="btn btn-quiet btn-sm" href="' + songUrl(id) + '" target="_blank" rel="noopener">' +
      L.ICONS.external + '<span>打开歌曲</span></a></div></div>';
    els.banner.hidden = false;
  }

  function renderSongHits(payload) {
    const songs = Array.isArray(payload && payload.songs) ? payload.songs : [];
    state.lastPayload = payload;
    els.results.innerHTML = songs.map((song) =>
      '<article class="hit-card">' +
        '<div class="hit-main"><strong class="hit-title">' + escapeHtml(song.name || '未命名') + '</strong>' +
          '<span class="hit-sub">' + escapeHtml([song.artist, song.album].filter(Boolean).join(' · ') || '—') + '</span></div>' +
        '<button class="btn btn-secondary btn-sm" type="button" data-song="' + escapeHtml(String(song.id)) + '">查看评论</button>' +
        '<a class="btn btn-quiet btn-sm" href="' + songUrl(song.id) + '" target="_blank" rel="noopener">' + L.ICONS.external + '<span>打开歌曲</span></a>' +
      '</article>').join('');
    els.meta.textContent = songs.length ? '共 ' + songs.length + ' 首' : '';
    els.more.hidden = true;
    if (!songs.length) {
      showEmpty('没有匹配的歌曲', '换一个关键词。');
    } else {
      els.empty.hidden = true;
    }
    els.actions.hidden = !songs.length;
  }

  function renderComments(payload, append) {
    const comments = [];
    if (payload && Array.isArray(payload.hotComments)) comments.push(...payload.hotComments);
    if (payload && Array.isArray(payload.comments)) comments.push(...payload.comments);
    if (append) {
      state.comments = state.comments.concat(comments);
      state.lastPayload = payload;
    } else {
      state.comments = comments;
      state.lastPayload = payload;
    }
    const html = comments.map(commentHtml).join('');
    els.results.insertAdjacentHTML(append ? 'beforeend' : 'afterbegin', html);
    els.actions.hidden = state.comments.length === 0;
    els.more.hidden = !(payload && payload.hasMore);
    els.empty.hidden = state.comments.length > 0;
    const total = payload && payload.total >= 0 ? payload.total : null;
    els.meta.textContent = state.comments.length
      ? (total !== null ? '共 ' + formatNumber(total) + ' 条 · 已载入 ' + state.comments.length : '已载入 ' + state.comments.length)
      : '';
  }

  function showEmpty(title, detail) {
    els.empty.innerHTML = '<div class="empty-icon">' + L.ICONS.search + '</div><h3>' + escapeHtml(title) +
      '</h3><p>' + escapeHtml(detail || '') + '</p>';
    els.empty.hidden = false;
  }

  function resetView() {
    els.results.innerHTML = '';
    els.banner.hidden = true;
    els.banner.innerHTML = '';
    els.meta.textContent = '';
    els.more.hidden = true;
    els.actions.hidden = true;
    state.comments = [];
  }

  async function loadComments(page, append) {
    state.loading = true;
    els.empty.hidden = true;
    try {
      const payload = await requestJSON('/api/comments', null, {
        id: state.songId,
        page: page,
        pageSize: state.limit,
        sort: state.sort,
        hot: 'true',
        reply_limit: 3
      });
      renderBanner(payload);
      renderComments(payload, append);
      if (!state.comments.length) {
        showEmpty('暂无评论', '换一个歌曲 ID 或排序。');
        els.actions.hidden = true;
      }
    } catch (error) {
      if (!append) resetView();
      if (append) {
        toast(error.message || '检索失败', 'error');
      } else if (error.status === 404) {
        showEmpty('未找到歌曲', '换一个歌曲 ID。');
      } else {
        showEmpty('检索失败', error.message || '稍后重试，或换一个歌曲 ID。');
      }
    } finally {
      state.loading = false;
    }
  }

  async function search() {
    if (state.loading) return;
    const value = els.query.value.trim();
    if (!value) return;
    resetView();
    els.empty.hidden = true;
    if (state.mode === 'keyword') {
      state.keyword = value;
      state.loading = true;
      els.meta.textContent = '检索中…';
      try {
        const payload = await requestJSON('/api/search', null, {
          keywords: value, type: 'song', limit: 30
        });
        renderSongHits(payload);
      } catch (error) {
        els.meta.textContent = '';
        showEmpty('检索失败', error.message || '稍后重试。');
      } finally {
        state.loading = false;
      }
      return;
    }
    state.songId = value;
    state.page = 1;
    els.meta.textContent = '载入中…';
    await loadComments(1, false);
  }

  els.form.addEventListener('submit', (event) => { event.preventDefault(); search(); });
  els.mode.addEventListener('click', (event) => {
    const button = event.target.closest('[data-mode]');
    if (!button || button.dataset.mode === state.mode) return;
    state.mode = button.dataset.mode;
    $$('#mode button').forEach((item) => item.classList.toggle('active', item.dataset.mode === state.mode));
    els.sortField.hidden = state.mode === 'keyword';
    els.query.placeholder = state.mode === 'id' ? '歌曲 ID' : '歌名、艺人或关键词';
    els.query.focus();
    resetView();
    showEmpty('尚未检索', state.mode === 'id' ? '输入歌曲 ID 开始。' : '输入关键词开始。');
  });
  els.sort.addEventListener('change', () => {
    state.sort = els.sort.value;
    if (state.songId && state.mode === 'id') { resetView(); state.page = 1; loadComments(1, false); }
  });
  els.limit.addEventListener('change', () => { state.limit = Number(els.limit.value) || 20; });
  els.more.addEventListener('click', () => {
    if (state.loading) return;
    state.page += 1;
    loadComments(state.page, true);
  });
  els.results.addEventListener('click', (event) => {
    const button = event.target.closest('[data-song]');
    if (!button) return;
    state.mode = 'id';
    $$('#mode button').forEach((item) => item.classList.toggle('active', item.dataset.mode === 'id'));
    els.sortField.hidden = false;
    els.query.value = button.dataset.song;
    els.query.placeholder = '歌曲 ID';
    search();
  });
  $$('[data-example]').forEach((button) => {
    button.addEventListener('click', () => {
      const [mode, value] = button.dataset.example.split(':');
      state.mode = mode;
      $$('#mode button').forEach((item) => item.classList.toggle('active', item.dataset.mode === mode));
      els.sortField.hidden = mode === 'keyword';
      els.query.value = value;
      search();
    });
  });
  els.logout.addEventListener('click', async () => {
    try { await fetch('/api/auth/logout', { method: 'POST', credentials: 'same-origin' }); } catch (_) { /* cookie may already be gone */ }
    location.replace('/');
  });
  els.query.addEventListener('keydown', (event) => {
    if (event.key === 'Enter') { event.preventDefault(); search(); }
  });

  function exportPayload() {
    return {
      mode: state.mode,
      id: state.songId || null,
      keywords: state.keyword || null,
      total: state.lastPayload && typeof state.lastPayload.total === 'number' ? state.lastPayload.total : state.comments.length,
      comments: state.comments
    };
  }
  els.copyRes = $('#copy-results');
  els.exportRes = $('#export-results');
  els.copyRes.addEventListener('click', async () => {
    const ok = await copyText(JSON.stringify(exportPayload(), null, 2));
    toast(ok ? '已复制 JSON' : '复制失败', ok ? 'success' : 'error');
  });
  els.exportRes.addEventListener('click', () => {
    const name = 'ncm-comments-' + (state.songId || state.keyword || 'result') + '.json';
    downloadText(JSON.stringify(exportPayload(), null, 2), name, 'application/json;charset=utf-8');
  });

  els.sortField.hidden = false;
  if (location.hash === '#keyword') {
    els.query.focus();
  }
})();
''';
