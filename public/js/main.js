/* ============================================
   KAY PAM - Main JS (v4)
   Ak bouton Chat nan modal detay la
   ============================================ */

const API = '';
const TOKEN_KEY = 'kp_token';
const USER_KEY = 'kp_user';

function getToken() { return localStorage.getItem(TOKEN_KEY); }
function getUser() { try { return JSON.parse(localStorage.getItem(USER_KEY)); } catch { return null; } }
function setAuth(user, token) {
  localStorage.setItem(TOKEN_KEY, token);
  localStorage.setItem(USER_KEY, JSON.stringify(user));
}
function clearAuth() {
  localStorage.removeItem(TOKEN_KEY);
  localStorage.removeItem(USER_KEY);
}

async function apiFetch(url, options = {}) {
  const headers = Object.assign({}, options.headers || {});
  const token = getToken();
  if (token && !headers.Authorization) headers.Authorization = 'Bearer ' + token;
  if (!(options.body instanceof FormData) && !headers['Content-Type']) {
    headers['Content-Type'] = 'application/json';
  }
  const res = await fetch(API + url, Object.assign({}, options, { headers }));
  const data = await res.json().catch(() => ({}));
  if (!res.ok) throw new Error(data.error || 'Erè');
  return data;
}

function escapeHTML(str) {
  return String(str || '').replace(/[&<>"']/g, s => ({
    '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;'
  }[s]));
}

function formatPrix(prix) {
  return Number(prix || 0).toLocaleString('fr-FR') + ' GDES';
}

function updateNavAuth() {
  const user = getUser();
  document.querySelectorAll('[data-auth-link]').forEach(el => el.classList.toggle('d-none', !user));
  document.querySelectorAll('[data-guest-link]').forEach(el => el.classList.toggle('d-none', !!user));
  document.querySelectorAll('[data-user-name]').forEach(el => { if (user) el.textContent = user.nom; });
  document.querySelectorAll('[data-logout]').forEach(btn => btn.addEventListener('click', e => {
    e.preventDefault();
    clearAuth();
    window.location.href = 'index.html';
  }));
}

function initMap(lat, lng, containerId) {
  const el = document.getElementById(containerId);
  if (!el) return;
  if (!lat || !lng) {
    el.innerHTML = '<p class="section-desc">Pozisyon GPS pa disponib.</p>';
    return;
  }
  const url = `https://www.openstreetmap.org/export/embed.html?bbox=${lng - 0.01}%2C${lat - 0.01}%2C${lng + 0.01}%2C${lat + 0.01}&layer=mapnik&marker=${lat}%2C${lng}`;
  el.innerHTML = `<iframe src="${url}" style="width:100%;height:260px;border:1px solid var(--border-soft);border-radius:0.75rem;" loading="lazy"></iframe>`;
}

/* ---------- Kat kay la ---------- */

function propertyCardHTML(a) {
  const img = (a.photos && a.photos[0]) || 'https://images.unsplash.com/photo-1560518883-ce09059eeffa?auto=format&fit=crop&w=900&q=80';
  const nom = a.proprietaire_nom || 'Propriétè';
  const adr = a.adresse || '';
  const waMsg = encodeURIComponent('Bonjour, mwen enterese ak anons "' + a.titre + '" sou KAY PAM (ID: ' + a.id + ').');
  const waLink = 'https://wa.me/509' + (a.proprietaire_tel || '32924776').replace(/\D/g, '') + '?text=' + waMsg;

  return `
    <div class="col-md-6 col-lg-4">
      <article class="property-card">
        <div class="thumb">
          <img src="${escapeHTML(img)}" alt="${escapeHTML(a.titre)}" loading="lazy">
          <span class="tag">${escapeHTML(a.type)}${a.vip ? ' VIP' : ''}</span>
          <div class="watermark">${escapeHTML(nom)}${adr ? ' - ' + escapeHTML(adr) : ''}</div>
        </div>
        <div class="body">
          <div class="price">${formatPrix(a.prix)}${a.type === 'Lwe' ? ' / mwa' : ''}</div>
          <h3 class="title">${escapeHTML(a.titre)}</h3>
          <div class="meta">
            ${a.categorie ? `<span>${escapeHTML(a.categorie)}</span>` : ''}
            ${a.chambres ? `<span>${a.chambres} chanm</span>` : ''}
            ${a.sdb ? `<span>${a.sdb} sdb</span>` : ''}
            ${a.surface ? `<span>${a.surface} pye kare</span>` : ''}
          </div>
          <div class="meta" style="margin-top:0.25rem;">
            <span style="color:var(--gold);">${escapeHTML(nom)}</span>
            ${adr ? `<span>${escapeHTML(adr)}</span>` : ''}
          </div>
          <div class="d-flex gap-2 mt-auto pt-2">
            <a href="${waLink}" target="_blank" rel="noopener" class="btn-outline-gold" style="font-size:0.78rem;padding:0.45rem 0.85rem;">WhatsApp</a>
            <button class="btn-gold" style="font-size:0.78rem;padding:0.45rem 0.85rem;" data-detail="${a.id}">Detay</button>
          </div>
        </div>
      </article>
    </div>
  `;
}

/* ---------- Modal Detay + Bouton Chat ---------- */

function bindDetailButtons(container) {
  container.querySelectorAll('[data-detail]').forEach(btn => {
    btn.addEventListener('click', async () => {
      try {
        const a = await apiFetch('/api/annonces/' + btn.dataset.detail);
        const modalEl = document.getElementById('detailModal');
        const body = document.getElementById('detailModalBody');
        if (!modalEl || !body) {
          window.location.href = 'annonce.html?id=' + btn.dataset.detail;
          return;
        }
        const photos = (a.photos || []).map(p =>
          `<img src="${escapeHTML(p)}" alt="Foto kay" style="width:100%;max-height:220px;object-fit:cover;border-radius:0.5rem;margin-bottom:0.5rem;">`
        ).join('');
        const user = getUser();
        const isOwner = user && Number(user.id) === Number(a.user_id);
        const chatBtn = isOwner
          ? '<span class="section-desc" style="font-size:0.8rem;">Se kay ou menm.</span>'
          : `<button class="btn-gold" id="startChatBtn" data-annonce="${a.id}" data-owner="${a.user_id}" style="font-size:0.82rem;padding:0.55rem 1rem;">Kòmanse Chat</button>`;

        body.innerHTML = `
          <div class="row g-3">
            <div class="col-md-6">${photos || '<p class="section-desc">Pa gen foto.</p>'}</div>
            <div class="col-md-6">
              <h4 class="serif text-gold">${escapeHTML(a.titre)}</h4>
              <p class="section-desc">${escapeHTML(a.description || '')}</p>
              <p class="text-gold serif" style="font-size:1.4rem;">${formatPrix(a.prix)}</p>
              <div class="meta mb-2">
                ${a.categorie ? `<span>${escapeHTML(a.categorie)}</span>` : ''}
                ${a.chambres ? `<span>${a.chambres} chanm</span>` : ''}
                ${a.sdb ? `<span>${a.sdb} sdb</span>` : ''}
                ${a.surface ? `<span>${a.surface} pye kare</span>` : ''}
              </div>
              <p class="section-desc mb-2">
                <strong>Propriétè:</strong> ${escapeHTML(a.proprietaire_nom || '')}<br>
                <strong>Telefòn:</strong> ${escapeHTML(a.proprietaire_tel || '')}<br>
                <strong>Zòn / Adrès:</strong> ${escapeHTML(a.adresse || '')}
              </p>
              ${a.video_url ? `<video src="${escapeHTML(a.video_url)}" controls style="width:100%;border-radius:0.5rem;margin-bottom:0.5rem;"></video>` : ''}
              <div class="d-flex flex-wrap gap-2 mb-3" id="detailActions">
                ${chatBtn}
              </div>
              <div id="detailMap"></div>
            </div>
          </div>
        `;

        const modal = new bootstrap.Modal(modalEl);
        modal.show();
        setTimeout(() => initMap(a.latitude, a.longitude, 'detailMap'), 400);

        const chatBtnEl = document.getElementById('startChatBtn');
        if (chatBtnEl) {
          chatBtnEl.addEventListener('click', async () => {
            if (!user) {
              alert('Ou bezwen konekte pou kòmanse yon chat.');
              window.location.href = 'login.html';
              return;
            }
            try {
              chatBtnEl.disabled = true;
              chatBtnEl.textContent = 'Ap ouvri...';
              await apiFetch('/api/conversations', {
                method: 'POST',
                body: JSON.stringify({ annonce_id: a.id })
              });
              window.location.href = 'chat.html';
            } catch (err) {
              alert('Erè: ' + err.message);
              chatBtnEl.disabled = false;
              chatBtnEl.textContent = 'Kòmanse Chat';
            }
          });
        }
      } catch (err) {
        alert('Erè chajman detay: ' + err.message);
      }
    });
  });
}

/* ---------- Akèy ---------- */

async function loadHomeListings() {
  const container = document.getElementById('homeListings');
  if (!container) return;
  try {
    const list = await apiFetch('/api/annonces');
    container.innerHTML = list.slice(0, 6).map(propertyCardHTML).join('') ||
      '<p class="section-desc">Pa gen anons pou kounye a.</p>';
    bindDetailButtons(container);
  } catch (e) {
    container.innerHTML = '<p class="section-desc">Pa gen anons ki disponib.</p>';
  }
}

function initHomeSearch() {
  const form = document.getElementById('homeSearchForm');
  if (!form) return;
  if (typeof ZONES_GONAIVES !== 'undefined') {
    const sel = form.querySelector('[name="katye"]');
    if (sel && sel.tagName === 'SELECT') {
      sel.innerHTML = '<option value="">Tout kote</option>' +
        ZONES_GONAIVES.map(z => `<option>${escapeHTML(z)}</option>`).join('');
    }
  }
  form.addEventListener('submit', e => {
    e.preventDefault();
    const params = new URLSearchParams();
    ['type', 'categorie', 'katye'].forEach(k => {
      const v = form.querySelector(`[name="${k}"]`).value;
      if (v) params.set(k, v);
    });
    window.location.href = 'annonces.html' + (params.toString() ? '?' + params.toString() : '');
  });
}

function initNewsletter() {
  const form = document.getElementById('newsletterForm');
  if (!form) return;
  form.addEventListener('submit', e => {
    e.preventDefault();
    alert('Mèsi. Yo ajoute imèl ou nan lis nouvèl yo.');
    form.reset();
  });
}

/* ---------- Paj Kay yo ---------- */

async function initAnnoncesPage() {
  const grid = document.getElementById('annoncesGrid');
  if (!grid) return;

  const params = new URLSearchParams(window.location.search);
  const filterType = document.getElementById('filterType');
  const filterCategorie = document.getElementById('filterCategorie');
  const filterKatye = document.getElementById('filterKatye');
  const searchInput = document.getElementById('filterSearch');

  if (filterKatye && typeof ZONES_GONAIVES !== 'undefined') {
    filterKatye.innerHTML = '<option value="">Zòn: Tout Gonaïves</option>' +
      ZONES_GONAIVES.map(z => `<option>${escapeHTML(z)}</option>`).join('');
  }
  if (filterType && params.get('type')) filterType.value = params.get('type');
  if (filterCategorie && params.get('categorie')) filterCategorie.value = params.get('categorie');
  if (filterKatye && params.get('katye')) filterKatye.value = params.get('katye');

  async function applyFilters() {
    grid.innerHTML = '<div class="col-12 text-center py-5"><p class="section-desc mx-auto">Ap chaje kay yo...</p></div>';
    const q = new URLSearchParams();
    if (filterType && filterType.value) q.set('type', filterType.value);
    if (filterCategorie && filterCategorie.value) q.set('categorie', filterCategorie.value);
    if (filterKatye && filterKatye.value) q.set('katye', filterKatye.value);
    if (searchInput && searchInput.value.trim()) q.set('q', searchInput.value.trim());

    try {
      const list = await apiFetch('/api/annonces?' + q.toString());
      if (!list.length) {
        grid.innerHTML = '<div class="col-12 text-center py-5"><p class="section-desc mx-auto">Pa gen kay ki matche ak rechèch ou a pou kounye a.</p></div>';
        return;
      }
      grid.innerHTML = list.map(propertyCardHTML).join('');
      bindDetailButtons(grid);
    } catch (e) {
      grid.innerHTML = '<p class="section-desc">Erè chajman.</p>';
    }
  }

  [filterType, filterCategorie, filterKatye, searchInput].forEach(el => {
    if (el) el.addEventListener('input', applyFilters);
  });

  applyFilters();
}

/* ---------- Paj Pibliye ---------- */

async function initPublierPage() {
  const form = document.getElementById('publierForm');
  if (!form) return;
  const user = getUser();
  if (!user) {
    form.innerHTML = '<div class="col-12"><p class="section-desc">Ou bezwen yon kont pou pibliye yon kay.</p><a href="register.html?role=proprietaire" class="btn-gold mt-3">Kreye Kont</a> <a href="login.html" class="btn-outline-gold mt-3">Konekte</a></div>';
    return;
  }

  const adrInput = form.querySelector('[name="adresse"]');
  if (adrInput && typeof ZONES_GONAIVES !== 'undefined') {
    const dl = document.createElement('datalist');
    dl.id = 'zonesList';
    dl.innerHTML = ZONES_GONAIVES.map(z => `<option value="${escapeHTML(z)}">`).join('');
    document.body.appendChild(dl);
    adrInput.setAttribute('list', 'zonesList');
  }

  let lat = null, lng = null;
  const geoStatus = document.getElementById('geoStatus');
  const geoBtn = document.getElementById('geoBtn');
  if (geoBtn) {
    geoBtn.addEventListener('click', () => {
      if (!navigator.geolocation) { geoStatus.textContent = 'GPS pa sipòte.'; return; }
      geoStatus.textContent = 'Ap chèche pozisyon...';
      navigator.geolocation.getCurrentPosition(pos => {
        lat = pos.coords.latitude;
        lng = pos.coords.longitude;
        geoStatus.textContent = `Pozisyon jwenn: ${lat.toFixed(5)}, ${lng.toFixed(5)}`;
        document.getElementById('latitude').value = lat;
        document.getElementById('longitude').value = lng;
      }, () => { geoStatus.textContent = 'Pa ka jwenn pozisyon.'; }, { enableHighAccuracy: true, timeout: 15000 });
    });
  }

  form.addEventListener('submit', async e => {
    e.preventDefault();
    const fd = new FormData(form);
    if (lat !== null) { fd.set('latitude', lat); fd.set('longitude', lng); }
    const btn = form.querySelector('button[type="submit"]');
    btn.disabled = true;
    btn.textContent = 'Ap pibliye...';
    try {
      await apiFetch('/api/annonces', { method: 'POST', body: fd });
      alert('Kay ou a pibliye avèk siksè.');
      window.location.href = 'annonces.html';
    } catch (err) {
      alert('Erè: ' + err.message);
    } finally {
      btn.disabled = false;
      btn.textContent = 'Pibliye Kay la';
    }
  });
}

/* ---------- Portfolio ---------- */

async function initPortfolioPage() {
  const grid = document.getElementById('portfolioGrid');
  if (!grid) return;
  try {
    const list = await apiFetch('/api/annonces');
    if (!list.length) {
      grid.innerHTML = '<p class="section-desc">Pa gen pwojè pou kounye a.</p>';
      return;
    }
    grid.innerHTML = list.slice(0, 8).map(propertyCardHTML).join('');
    bindDetailButtons(grid);
  } catch (e) {
    grid.innerHTML = '<p class="section-desc">Erè chajman.</p>';
  }
}

document.addEventListener('DOMContentLoaded', () => {
  updateNavAuth();
  loadHomeListings();
  initHomeSearch();
  initNewsletter();
  initAnnoncesPage();
  initPublierPage();
  initPortfolioPage();
});
