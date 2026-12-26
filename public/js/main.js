/* KAY PAM - fonksyon tout paj yo pataje */
const TOKEN_KEY = 'kp_token';
const USER_KEY = 'kp_user';
const ADMIN_TEL = '32924776';
const ADMIN_EMAIL = 'ogsunentreprise@gmail.com';

const getToken = () => localStorage.getItem(TOKEN_KEY);
function getUser() { try { return JSON.parse(localStorage.getItem(USER_KEY)); } catch (e) { return null; } }
function setAuth(user, token) {
  localStorage.setItem(USER_KEY, JSON.stringify(user));
  if (token) localStorage.setItem(TOKEN_KEY, token);
}
function clearAuth() { localStorage.removeItem(TOKEN_KEY); localStorage.removeItem(USER_KEY); }

async function api(url, method = 'GET', body) {
  const headers = {};
  if (getToken()) headers.Authorization = 'Bearer ' + getToken();
  const isForm = body instanceof FormData;
  if (body && !isForm) headers['Content-Type'] = 'application/json';
  let res;
  try {
    res = await fetch(url, { method, headers, body: body && !isForm ? JSON.stringify(body) : body });
  } catch (e) {
    throw new Error('Pa gen koneksyon. Verifye entènèt ou.');
  }
  const data = await res.json().catch(() => ({}));
  if (res.status === 401 && getToken()) { clearAuth(); location.href = 'login.html'; }
  if (!res.ok) throw new Error(data.error || 'Gen yon erè.');
  return data;
}

const $ = (sel, root = document) => root.querySelector(sel);
const $$ = (sel, root = document) => Array.from(root.querySelectorAll(sel));
const esc = v => String(v == null ? '' : v).replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
const gdes = v => String(Math.round(Number(v) || 0)).replace(/\B(?=(\d{3})+(?!\d))/g, ' ') + ' GDES';
const dateFr = v => (v ? new Date(v).toLocaleDateString('fr-FR') : '-');

function waLink(tel, message) {
  let n = String(tel || ADMIN_TEL).replace(/\D/g, '');
  if (n.length === 8) n = '509' + n;
  return 'https://wa.me/' + n + (message ? '?text=' + encodeURIComponent(message) : '');
}

function toast(message, isError) {
  $$('.toast-kp').forEach(t => t.remove());
  const el = document.createElement('div');
  el.className = 'toast-kp' + (isError ? ' err' : '');
  el.setAttribute('role', 'status');
  el.textContent = message;
  document.body.appendChild(el);
  setTimeout(() => el.remove(), 4500);
}

// Deziyen aksyon ak erè pou tout bouton
async function run(button, task) {
  if (button) button.disabled = true;
  try { await task(); }
  catch (e) { toast(e.message, true); }
  finally { if (button) button.disabled = false; }
}

/* ---------- Ikon (SVG) ---------- */
const PATHS = {
  home: '<path d="M3 10.5 12 3l9 7.5V21H3z"/><path d="M9 21v-7h6v7"/>',
  search: '<circle cx="11" cy="11" r="7"/><path d="m20 20-4-4"/>',
  plus: '<path d="M12 5v14M5 12h14"/>',
  chat: '<path d="M21 15a2 2 0 0 1-2 2H7l-4 4V5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2z"/>',
  user: '<circle cx="12" cy="8" r="4"/><path d="M4 21c1-4.5 4.5-6 8-6s7 1.5 8 6"/>'
};
const icon = (name, size = 22) => `<svg width="${size}" height="${size}" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${PATHS[name]}</svg>`;

/* ---------- Antèt, ba anba, pye paj ---------- */
function layout() {
  const user = getUser();
  const page = location.pathname.split('/').pop() || 'index.html';
  const on = p => (p === page ? 'active' : '');
  const account = user ? (user.role === 'admin' ? 'admin.html' : 'dashboard.html') : 'login.html';

  const nav = $('#nav');
  if (nav) {
    const links = [['index.html', 'Akèy'], ['annonces.html', 'Kay yo'], ['publier.html', 'Pibliye'], ['chat.html', 'Chat'], ['paiement.html', 'Peyman'], ['contact.html', 'Kontak']];
    nav.className = 'nav-kp';
    nav.innerHTML = `<div class="container inner">
      <a class="brand" href="index.html">${icon('home', 24)} KAY PAM</a>
      <div class="nav-links">${links.map(([h, t]) => `<a class="${on(h)}" href="${h}">${t}</a>`).join('')}</div>
      <div class="nav-actions">${user
        ? `<a class="btn-line btn-sm-kp" href="${account}">Kont mwen</a><button class="btn-line btn-sm-kp d-none d-sm-inline-flex" data-logout>Dekonekte</button>`
        : `<a class="btn-line btn-sm-kp" href="login.html">Konekte</a><a class="btn-gold btn-sm-kp d-none d-sm-inline-flex" href="register.html">Enskri</a>`}</div>
    </div>`;
  }
  if (!document.body.dataset.notabs) {
    const tabs = [['index.html', 'home', 'Akèy'], ['annonces.html', 'search', 'Kay yo'], ['publier.html', 'plus', 'Pibliye'], ['chat.html', 'chat', 'Chat'], [account, 'user', 'Kont']];
    document.body.classList.add('has-tabbar');
    document.body.insertAdjacentHTML('beforeend', `<nav class="tabbar">${tabs.map(([h, i, t]) => `<a class="${on(h)}" href="${h}" data-tab="${i}">${icon(i)}<span>${t}</span></a>`).join('')}</nav>`);
  }
  const foot = $('#foot');
  if (foot) {
    foot.innerHTML = `<div class="container"><div class="row g-4">
      <div class="col-md-5"><a class="brand mb-2" href="index.html">${icon('home', 24)} KAY PAM</a><p>Platfòm imobilye lokal pou Gonaïves. Lwe, Vann, Viv.</p></div>
      <div class="col-6 col-md-3"><p class="eyebrow">Navigasyon</p><a href="annonces.html">Kay yo</a><br><a href="portfolio.html">Seleksyon VIP</a><br><a href="paiement.html">Peyman</a><br><a href="contact.html">Kontak</a></div>
      <div class="col-6 col-md-4"><p class="eyebrow">Kontak</p><a href="${waLink()}" target="_blank" rel="noopener">WhatsApp ${ADMIN_TEL}</a><br><a href="mailto:${ADMIN_EMAIL}">Voye yon imèl</a><br>Natcash / Moncash ${ADMIN_TEL}</div>
    </div><p class="mt-4 mb-0">${new Date().getFullYear()} KAY PAM. Tout dwa rezève.</p></div>`;
  }
  $$('[data-logout]').forEach(b => b.addEventListener('click', () => { clearAuth(); location.href = 'index.html'; }));

  if (user && page !== 'chat.html') {
    api('/api/conversations').then(list => {
      const n = list.reduce((s, c) => s + c.unread, 0);
      const tab = $('[data-tab="chat"]');
      if (n && tab) tab.insertAdjacentHTML('beforeend', `<span class="dot">${n}</span>`);
    }).catch(() => {});
  }
}

/* ---------- Kay ---------- */
const watermark = a => `<span class="wm">KAY PAM · ${esc(a.proprietaire_nom || 'Propriétè')} · ${esc(a.adresse || 'Gonaïves')}</span>`;
const prixText = a => gdes(a.prix) + (a.type === 'Lwe' ? ' / mwa' : '');
const metaHTML = a => `<div class="meta"><span>${esc(a.categorie)}</span>
  ${a.chambres ? `<span>${a.chambres} chanm</span>` : ''}${a.sdb ? `<span>${a.sdb} sdb</span>` : ''}${a.surface ? `<span>${a.surface} pye kare</span>` : ''}</div>`;
const contactMsg = a => `Bonjou, mwen enterese ak "${a.titre}" sou KAY PAM: ${location.origin}/annonce.html?id=${a.id}`;

function cardHTML(a) {
  const href = 'annonce.html?id=' + a.id;
  const img = a.photos && a.photos[0];
  return `<div class="col-sm-6 col-lg-4"><article class="pcard">
    <a class="media" href="${href}">
      ${img ? `<img src="${esc(img)}" alt="${esc(a.titre)}" loading="lazy">` : '<span class="d-grid h-100 muted" style="place-items:center">Pa gen foto</span>'}
      <span class="tag">${esc(a.type)}</span>${a.vip ? '<span class="tag dark">VIP</span>' : ''}${a.stamped ? '' : watermark(a)}
    </a>
    <div class="body">
      <div class="price">${prixText(a)}</div>
      <h3 class="h6 mb-0"><a href="${href}">${esc(a.titre)}</a></h3>
      <div class="meta"><span>${esc(a.adresse)}</span></div>
      ${metaHTML(a)}
      <div class="actions">
        <a class="btn-line btn-sm-kp" href="${href}">Detay</a>
        <a class="btn-gold btn-sm-kp" href="${esc(waLink(a.proprietaire_tel, contactMsg(a)))}" target="_blank" rel="noopener">Kontakte</a>
      </div>
    </div>
  </article></div>`;
}

async function loadCards(grid, url, limit, emptyText) {
  grid.innerHTML = '<div class="col-sm-6 col-lg-4"><div class="skeleton"></div></div>'.repeat(3);
  try {
    const list = (await api(url)).slice(0, limit);
    grid.innerHTML = list.length ? list.map(cardHTML).join('') : `<div class="col-12"><div class="empty">${emptyText}</div></div>`;
    return list;
  } catch (e) {
    grid.innerHTML = `<div class="col-12"><div class="empty">${esc(e.message)}</div></div>`;
    return [];
  }
}

function mapHTML(lat, lng) {
  lat = Number(lat); lng = Number(lng);
  if (!lat || !lng) return '<p class="muted">Pozisyon GPS pa disponib.</p>';
  const box = [lng - 0.008, lat - 0.006, lng + 0.008, lat + 0.006].join('%2C');
  return `<iframe class="map" title="Kat OpenStreetMap" loading="lazy" src="https://www.openstreetmap.org/export/embed.html?bbox=${box}&layer=mapnik&marker=${lat}%2C${lng}"></iframe>
    <a class="small-2 text-gold" target="_blank" rel="noopener" href="https://www.openstreetmap.org/?mlat=${lat}&mlon=${lng}#map=17/${lat}/${lng}">Louvri nan OpenStreetMap</a>`;
}

function fillZones(select, allLabel) {
  if (!select || typeof ZONES_GONAIVES === 'undefined') return;
  select.innerHTML = `<option value="">${allLabel}</option>` + [...ZONES_GONAIVES].sort((a, b) => a.localeCompare(b)).map(z => `<option>${esc(z)}</option>`).join('');
}

document.addEventListener('DOMContentLoaded', layout);
