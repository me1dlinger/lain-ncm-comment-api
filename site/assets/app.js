(() => {
  'use strict';

  const $ = (id) => document.getElementById(id);
  const DB_NAME = 'lain_ncm_site';
  const DB_STORE = 'keys';
  const KEY_ID = 'api_key';
  const LS_CIPHER = 'lain_ncm_key_enc';
  const LS_PLAIN = 'lain_ncm_key_plain';
  const LS_BASE = 'lain_ncm_base';
  const PAGE_SIZE = 20;

  const state = {
    mode: 'id',
    sort: 'recommended',
    query: '',
    page: 1,
    total: 0,
    hasMore: false,
    comments: [],
    baseUrl: localStorage.getItem(LS_BASE) || '',
    apiKey: null,
  };

  // ----- storage -----

  const b64 = (bytes) => btoa(String.fromCharCode(...new Uint8Array(bytes)));
  const unb64 = (text) => Uint8Array.from(atob(text), (ch) => ch.charCodeAt(0));

  function openDb() {
    return new Promise((resolve, reject) => {
      const request = indexedDB.open(DB_NAME, 1);
      request.onupgradeneeded = () => request.result.createObjectStore(DB_STORE);
      request.onsuccess = () => resolve(request.result);
      request.onerror = () => reject(request.error);
    });
  }

  function idbGet(db, key) {
    return new Promise((resolve, reject) => {
      const request = db.transaction(DB_STORE, 'readonly').objectStore(DB_STORE).get(key);
      request.onsuccess = () => resolve(request.result);
      request.onerror = () => reject(request.error);
    });
  }

  function idbPut(db, key, value) {
    return new Promise((resolve, reject) => {
      const tx = db.transaction(DB_STORE, 'readwrite');
      tx.objectStore(DB_STORE).put(value, key);
      tx.oncomplete = () => resolve();
      tx.onerror = () => reject(tx.error);
    });
  }

  const hasCrypto = () =>
    typeof crypto !== 'undefined' && crypto.subtle && typeof indexedDB !== 'undefined';

  async function saveKey(keyText) {
    if (hasCrypto()) {
      try {
        const cryptoKey = await crypto.subtle.generateKey(
          { name: 'AES-GCM', length: 256 }, false, ['encrypt', 'decrypt']);
        const iv = crypto.getRandomValues(new Uint8Array(12));
        const ciphertext = await crypto.subtle.encrypt(
          { name: 'AES-GCM', iv }, cryptoKey, new TextEncoder().encode(keyText));
        const db = await openDb();
        await idbPut(db, KEY_ID, cryptoKey);
        db.close();
        localStorage.setItem(LS_CIPHER, `${b64(iv)}.${b64(ciphertext)}`);
        localStorage.removeItem(LS_PLAIN);
        $('key-note').textContent = '密钥加密后保存在本机浏览器。';
        return;
      } catch (error) {
        // Fall through to the plain fallback when WebCrypto or IndexedDB is
        // unavailable, which is the only case this path is meant for.
      }
    }
    localStorage.setItem(LS_PLAIN, keyText);
    localStorage.removeItem(LS_CIPHER);
    $('key-note').textContent = '当前浏览器不支持加密存储，密钥以明文保存。';
  }

  async function loadKey() {
    const stored = localStorage.getItem(LS_CIPHER);
    if (stored) {
      try {
        const [ivPart, cipherPart] = stored.split('.');
        const db = await openDb();
        const cryptoKey = await idbGet(db, KEY_ID);
        db.close();
        if (!cryptoKey) throw new Error('key missing');
        const plain = await crypto.subtle.decrypt(
          { name: 'AES-GCM', iv: unb64(ivPart) }, cryptoKey, unb64(cipherPart));
        return new TextDecoder().decode(plain);
      } catch (error) {
        localStorage.removeItem(LS_CIPHER);
        return null;
      }
    }
    return localStorage.getItem(LS_PLAIN);
  }

  // ----- API -----

  class ApiError extends Error {
    constructor(status, message) {
      super(message);
      this.status = status;
    }
  }

  async function api(path, params) {
    const query = new URLSearchParams(params || {}).toString();
    const url = `${state.baseUrl.replace(/\/+$/, '')}${path}${query ? `?${query}` : ''}`;
    let response;
    try {
      response = await fetch(url, {
        headers: { 'X-API-Key': state.apiKey, Accept: 'application/json' },
      });
    } catch (error) {
      throw new ApiError(0, '无法连接 API');
    }
    let payload;
    try {
      payload = await response.json();
    } catch (error) {
      throw new ApiError(response.status, `HTTP ${response.status}`);
    }
    if (!response.ok || payload.code !== 200) {
      throw new ApiError(response.status, payload.msg || `HTTP ${response.status}`);
    }
    return payload.body;
  }

  // ----- rendering -----

  const esc = (value) =>
    String(value == null ? '' : value)
      .replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;')
      .replace(/"/g, '&quot;').replace(/'/g, '&#39;');

  const initials = (nick) => {
    const text = Array.from(String(nick || '?').trim()).slice(0, 1).join('');
    return esc((text || '?').toUpperCase());
  };

  const formatTime = (comment) => {
    if (comment.createTimeStr) return esc(comment.createTimeStr);
    const millis = comment.createTimeMillis || (comment.createTime ? comment.createTime * 1000 : 0);
    if (!millis) return '';
    const date = new Date(millis);
    if (Number.isNaN(date.getTime())) return '';
    return date.toLocaleString('zh-CN', {
      year: 'numeric', month: '2-digit', day: '2-digit',
      hour: '2-digit', minute: '2-digit',
    });
  };

  const likes = (count) => {
    const value = Number(count) || 0;
    if (value >= 10000) return `${(value / 10000).toFixed(value >= 100000 ? 0 : 1)}万`;
    return String(value);
  };

  function toast(message, kind) {
    const stack = $('toast-stack');
    const node = document.createElement('div');
    node.className = `toast ${kind || ''}`.trim();
    node.setAttribute('role', 'status');
    node.textContent = message;
    stack.appendChild(node);
    setTimeout(() => node.remove(), 3200);
  }

  function renderEmpty(title, text) {
    $('results').innerHTML = '';
    $('results').className = 'results-grid';
    $('results-empty').hidden = false;
    $('results-empty').querySelector('h3').textContent = title;
    $('results-empty').querySelector('p').textContent = text;
    $('results-meta').textContent = '';
    $('load-more').hidden = true;
    $('copy-results').hidden = true;
    $('export-results').hidden = true;
  }

  function renderMeta(songName) {
    if (state.mode !== 'id') return;
    let text;
    if (state.total > 0) {
      const pageCount = Math.max(1, Math.ceil(state.total / PAGE_SIZE));
      text = `共 ${state.total} 条 · 第 ${state.page}/${pageCount} 页`;
    } else {
      text = `已载入 ${state.comments.length} 条`;
    }
    $('results-meta').textContent = songName ? `${text} · ${songName}` : text;
  }

  function replyNode(reply) {
    const time = formatTime(reply);
    return `<div class="reply"><strong>${esc(reply.nick)}</strong>
      <span class="reply-content">${esc(reply.content)}</span>${time ? `<time>${time}</time>` : ''}</div>`;
  }

  function commentNode(comment) {
    const replies = (comment.replies || []).map(replyNode).join('');
    const more = comment.repliesHasMore || comment.replyCount > (comment.replies || []).length
      ? '<div class="reply">还有更多回复</div>' : '';
    return `<article class="comment-card">
      <div class="comment-head">
        <span class="avatar" aria-hidden="true">${initials(comment.nick)}</span>
        <span class="comment-author">
          <strong>${esc(comment.nick)}${comment.isHot ? '<span class="comment-hot">热门</span>' : ''}</strong>
          <span>${formatTime(comment)}${comment.ipLocation ? ` · ${esc(comment.ipLocation)}` : ''}</span>
        </span>
        <span class="comment-likes">
          <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M12 20s-7-4.4-7-9a4 4 0 0 1 7-2.6A4 4 0 0 1 19 11c0 4.6-7 9-7 9z"/></svg>
          ${likes(comment.praiseNum)}
        </span>
      </div>
      <p class="comment-text">${esc(comment.content)}</p>
      ${replies ? `<div class="replies">${replies}${more}</div>` : ''}
    </article>`;
  }

  function commentKey(comment) {
    return String(comment.commentId || `${comment.nick}\u0000${comment.createTimeMillis || comment.createTime}\u0000${comment.content}`);
  }

  function renderComments(page, append) {
    const seen = new Set(state.comments.map(commentKey));
    const incoming = append
      ? page.comments || []
      : [...(page.hotComments || []), ...(page.comments || [])];
    const fresh = incoming.filter((comment) => {
      const key = commentKey(comment);
      if (seen.has(key)) return false;
      seen.add(key);
      return true;
    });

    state.total = page.total >= 0 ? page.total : -1;
    state.hasMore = Boolean(page.hasMore);
    state.comments = append ? state.comments.concat(fresh) : fresh;

    if (!append) {
      $('results').innerHTML = '';
      $('results').className = 'results-grid comments';
      $('results-meta').textContent = '';
    }
    $('results').insertAdjacentHTML('beforeend', fresh.map(commentNode).join(''));
    $('results-empty').hidden = state.comments.length > 0;
    $('load-more').hidden = !state.hasMore;
    $('copy-results').hidden = state.comments.length === 0;
    $('export-results').hidden = state.comments.length === 0;
    renderMeta(page.song && page.song.name);
  }

  function renderSongHits(payload) {
    const songs = Array.isArray(payload && payload.songs) ? payload.songs : [];
    state.total = songs.length;
    state.comments = [];
    state.hasMore = false;
    $('results').className = 'results-grid';
    $('results').innerHTML = songs.map((song) => {
      const cover = song.coverUrl
        ? `<img class="song-hit-cover" src="${esc(song.coverUrl)}" alt="" loading="lazy">` : '';
      const sub = [song.artist, song.album].filter(Boolean).join(' · ');
      return `<article class="song-hit">${cover}
        <div class="song-hit-main"><strong>${esc(song.name || '未命名')}</strong>
          <span>${esc(sub || '—')}</span></div>
        <button class="btn btn-secondary btn-sm" type="button" data-song="${esc(song.id)}">查看评论</button>
        <a class="btn btn-ghost btn-sm" href="https://music.163.com/#/song?id=${encodeURIComponent(song.id)}" target="_blank" rel="noopener">打开歌曲</a>
      </article>`;
    }).join('');
    $('results-meta').textContent = songs.length ? `共 ${songs.length} 首` : '';
    $('load-more').hidden = true;
    $('copy-results').hidden = true;
    $('export-results').hidden = true;
    if (songs.length) {
      $('results-empty').hidden = true;
    } else {
      renderEmpty('没有匹配的歌曲', '换一个关键词。');
    }
  }

  async function loadComments(term, pageNumber, append) {
    state.query = term;
    state.page = pageNumber;
    if (!append) {
      $('results').innerHTML = '';
      $('results-empty').hidden = true;
      $('results-meta').textContent = '检索中…';
      $('load-more').hidden = true;
      $('copy-results').hidden = true;
      $('export-results').hidden = true;
    }
    try {
      const page = await api('/api/comments', {
        id: term,
        page: String(state.page),
        pageSize: String(PAGE_SIZE),
        sort: state.sort,
        hot: 'true',
        reply_limit: '3',
      });
      renderComments(page, append);
    } catch (error) {
      handleError(error, append);
    }
  }

  async function searchSongs(term) {
    state.query = term;
    state.page = 1;
    state.comments = [];
    $('results').innerHTML = '';
    $('results-empty').hidden = true;
    $('results-meta').textContent = '检索中…';
    $('load-more').hidden = true;
    $('copy-results').hidden = true;
    $('export-results').hidden = true;
    try {
      const payload = await api('/api/search', { keywords: term, type: 'song', limit: '30' });
      renderSongHits(payload);
    } catch (error) {
      handleError(error, false);
    }
  }

  async function search(pageNumber) {
    const term = $('query').value.trim();
    if (!term) {
      $('query').focus();
      return;
    }
    if (!state.baseUrl || !state.apiKey) {
      openSettings();
      return;
    }
    const button = $('search-button');
    button.disabled = true;
    try {
      if (state.mode === 'keyword') {
        await searchSongs(term);
      } else {
        await loadComments(term, pageNumber || 1, (pageNumber || 1) > 1);
      }
    } finally {
      button.disabled = false;
    }
  }

  function handleError(error, append) {
    if (error.status === 403) {
      toast('密钥无效或已失效');
      openSettings();
      return;
    }
    if (error.status === 404) {
      renderEmpty('未找到歌曲', '换一个歌曲 ID 或关键词。');
      return;
    }
    if (error.status === 429) {
      toast('请求过于频繁，稍后再试');
      return;
    }
    if (append) {
      toast(error.message || '加载失败');
      return;
    }
    renderEmpty('请求失败', '稍后重试。');
  }

  // ----- settings -----

  function openSettings() {
    $('base-url').value = state.baseUrl;
    $('api-key').value = '';
    $('api-key').placeholder = state.apiKey ? '已保存，留空则不变' : '';
    $('settings-error').textContent = '';
    $('settings').setAttribute('aria-hidden', 'false');
    $('settings').classList.add('open');
    $('base-url').focus();
  }

  function closeSettings() {
    $('settings').setAttribute('aria-hidden', 'true');
    $('settings').classList.remove('open');
  }

  async function saveSettings(event) {
    event.preventDefault();
    const base = $('base-url').value.trim().replace(/\/+$/, '');
    const key = $('api-key').value.trim();
    if (!/^https?:\/\/[^\s]+$/.test(base)) {
      $('settings-error').textContent = '地址需以 http:// 或 https:// 开头';
      return;
    }
    if (!key && !state.apiKey) {
      $('settings-error').textContent = '请输入 API 密钥';
      return;
    }
    state.baseUrl = base;
    localStorage.setItem(LS_BASE, base);
    if (key) {
      state.apiKey = key;
      await saveKey(key);
    }
    closeSettings();
    if (state.query) {
      search(1);
    }
  }

  // ----- wiring -----

  function setMode(mode) {
    state.mode = mode;
    document.querySelectorAll('#mode-filter button').forEach((button) => {
      button.classList.toggle('active', button.dataset.mode === mode);
    });
    $('sort-field').hidden = mode === 'keyword';
    $('query').placeholder = mode === 'id' ? '歌曲 ID，如 186016' : '歌名或关键词';
  }

  function setSort(sort) {
    state.sort = sort;
    document.querySelectorAll('#sort-filter button').forEach((button) => {
      button.classList.toggle('active', button.dataset.sort === sort);
    });
  }

  async function copyResults() {
    try {
      await navigator.clipboard.writeText(JSON.stringify(state.comments, null, 2));
      toast('已复制');
    } catch (error) {
      toast('复制失败');
    }
  }

  function exportResults() {
    const blob = new Blob([JSON.stringify({
      mode: state.mode, query: state.query, total: state.total, comments: state.comments,
    }, null, 2)], { type: 'application/json' });
    const link = document.createElement('a');
    link.href = URL.createObjectURL(blob);
    link.download = `ncm-comments-${state.mode === 'id' ? state.query : 'search'}.json`;
    link.click();
    URL.revokeObjectURL(link.href);
  }

  async function init() {
    state.apiKey = await loadKey();
    setMode('id');
    setSort('recommended');
    renderEmpty('尚未检索', '输入歌曲 ID 或关键词开始。');

    $('search-form').addEventListener('submit', (event) => {
      event.preventDefault();
      search(1);
    });
    $('mode-filter').addEventListener('click', (event) => {
      const button = event.target.closest('button[data-mode]');
      if (button) {
        setMode(button.dataset.mode);
        if (state.query) search(1);
      }
    });
    $('sort-filter').addEventListener('click', (event) => {
      const button = event.target.closest('button[data-sort]');
      if (!button || button.dataset.sort === state.sort) return;
      setSort(button.dataset.sort);
      if (state.mode === 'id' && state.query) search(1);
    });
    $('results').addEventListener('click', (event) => {
      const button = event.target.closest('button[data-song]');
      if (!button) return;
      setMode('id');
      $('query').value = button.dataset.song;
      search(1);
    });
    $('load-more').addEventListener('click', () => search(state.page + 1));
    $('copy-results').addEventListener('click', copyResults);
    $('export-results').addEventListener('click', exportResults);
    $('settings-button').addEventListener('click', openSettings);
    $('settings-cancel').addEventListener('click', closeSettings);
    $('settings-form').addEventListener('submit', saveSettings);
    $('settings').addEventListener('click', (event) => {
      if (event.target === $('settings')) closeSettings();
    });
    document.addEventListener('keydown', (event) => {
      if (event.key === 'Escape') closeSettings();
      if (event.key === '/' && document.activeElement !== $('query')) {
        event.preventDefault();
        $('query').focus();
      }
    });

    $('key-note').textContent = localStorage.getItem(LS_PLAIN)
      ? '当前浏览器不支持加密存储，密钥以明文保存。'
      : (state.apiKey ? '密钥加密后保存在本机浏览器。' : '密钥保存在本机浏览器。');

    if (!state.baseUrl || !state.apiKey) {
      openSettings();
    }
  }

  init();
})();
