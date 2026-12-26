/* ============================================
   KAY PAM - Logique principale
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
  return String(str || '').replace(/[&<>"']/g, s => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[s]));
}

function formatPrix(prix) {
  return Number(prix || 0).toLocaleString('fr-FR') + ' GDES';
}

function watermarkedPhoto(url, nomProprietaire, adresse) {
  return url;
}

/* ---------- Nav ---------- */

function updateNavAuth() {
  const user = getUser();
  const authLinks = document.querySelectorAll('[data-auth-link]');
  const guestLinks = document.querySelectorAll('[data-guest-link]');
  const userNameEl = document.querySelectorAll('[data-user-name]');
  const logoutBtns = document.querySelectorAll('[data-logout]');

  authLinks.forEach(el => el.classList.toggle('d-none', !user));
  guestLinks.forEach(el => el.classList.toggle('d-none', !!user));
  userNameEl.forEach(el => { if (user) el.textContent = user.nom; });
  logoutBtns.forEach(btn => btn.addEventListener('click', e => {
    e.preventDefault(); clearAuth(); window.location.href = 'index.html';
  }));
}

/* ---------- Rendu cartes ---------- */

function propertyCardHTML(a) {
  const img = (a.photos && a.photos[0]) || 'https://images.unsplash.com/photo-1560518883-ce09059eeffa?auto=format&fit=crop&w=900&q=80';
  const nom = a.proprietaire_nom || '';
  const adr = a.adresse || '';
  const waMsg = encodeURIComponent('Bonjour, mwen enterese ak anons "' + a.titre + '" sou KAY PAM (ID: ' + a.id + ').');
  const waLink = 'https://wa.me/509' + (a.proprietaire_tel || '32924776').replace(/\D/g, '') + '?text=' + waMsg;

  return `
    <div class="col-md-6 col-lg-4">
      <article class="property-card">
        <div class="thumb">
          <img src="${escapeHTML(img)}" alt="${escapeHTML(a.titre)}" loading="lazy">
          <span class="tag">${escapeHTML(a.type)}</span>
          <div class="watermark">${escapeHTML(nom)}${adr ? ' - ' + escapeHTML(adr) : ''}</div>
        </div>
        <div class="body">
          <div class="price">${formatPrix(a.prix)}${a.type === 'Lwe' ? ' / mwa' : ''}</div>
          <h3 class="title">${escapeHTML(a.titre)}</h3>
          <div class="meta">
            ${a.chambres ? `<span>${a.chambres} chanm</span>` : ''}
            ${a.sdb ? `<span>${a.sdb} sdb</span>` : ''}
            ${a.surface ? `<span>${a.surface} pye kare</span>` : ''}
            ${a.adresse ? `<span>${escapeHTML(a.adresse)}</span>` : ''}
          </div>
          <a href="${waLink}" target="_blank" rel="noopener" class="btn-outline-gold mt-auto" style="align-self:flex-start;">Kontakte sou WhatsApp</a>
        </div>
      </article>
    </div>
  `;
}

/* ---------- Home ---------- */

async function loadHomeListings() {
  const container = document.getElementById('homeListings');
  if (!container) return;
  try {
    const list = await apiFetch('/api/annonces');
    container.innerHTML = list.slice(0, 6).map(propertyCardHTML).join('') || '<p class="section-desc">Pa gen anons pou kounye a.</p>';
  } catch (e) {
    container.innerHTML = '<p class="section-desc">Pa gen anons ki disponib.</p>';
  }
}

function initHomeSearch() {
  const form = document.getElementById('homeSearchForm');
  if (!form) return;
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

/* ---------- Annonces ---------- */

async function initAnnoncesPage() {
  const grid = document.getElementById('annoncesGrid');
  if (!grid) return;

  const params = new URLSearchParams(window.location.search);
  const filterType = document.getElementById('filterType');
  const filterCategorie = document.getElementById('filterCategorie');
  const filterKatye = document.getElementById('filterKatye');
  const filterMin = document.getElementById('filterMin');
  const filterMax = document.getElementById('filterMax');
  const searchInput = document.getElementById('filterSearch');

  if (filterType && params.get('type')) filterType.value = params.get('type');
  if (filterCategorie && params.get('categorie')) filterCategorie.value = params.get('categorie');
  if (filterKatye && params.get('katye')) filterKatye.value = params.get('katye');

  async function applyFilters() {
    const q = new URLSearchParams();
    if (filterType && filterType.value) q.set('type', filterType.value);
    if (filterCategorie && filterCategorie.value) q.set('categorie', filterCategorie.value);
    if (filterKatye && filterKatye.value) q.set('katye', filterKatye.value);
    if (filterMin && filterMin.value) q.set('prixMin', filterMin.value);
    if (filterMax && filterMax.value) q.set('prixMax', filterMax.value);
    if (searchInput && searchInput.value.trim()) q.set('q', searchInput.value.trim());

    try {
      const list = await apiFetch('/api/annonces?' + q.toString());
      if (!list.length) {
        grid.innerHTML = '<div class="col-12 text-center py-5"><p class="section-desc mx-auto">Pa gen anons ki matche ak filtè ou yo.</p></div>';
        return;
      }
      grid.innerHTML = list.map(propertyCardHTML).join('');
    } catch (e) {
      grid.innerHTML = '<p class="section-desc">Erè chajman.</p>';
    }
  }

  [filterType, filterCategorie, filterKatye, filterMin, filterMax, searchInput].forEach(el => {
    if (el) el.addEventListener('input', applyFilters);
  });

  applyFilters();
}

/* ---------- Publier ---------- */

async function initPublierPage() {
  const form = document.getElementById('publierForm');
  if (!form) return;

  const user = getUser();
  if (!user) {
    form.innerHTML = '<div class="col-12"><p class="section-desc">Ou bezwen kreye yon kont oswa konekte pou pibliye yon anons.</p><a href="register.html?role=proprietaire" class="btn-gold mt-3">Kreye Kont</a> <a href="login.html" class="btn-outline-gold mt-3">Konekte</a></div>';
    return;
  }

  let lat = null, lng = null;
  const geoStatus = document.getElementById('geoStatus');
  const geoBtn = document.getElementById('geoBtn');
  if (geoBtn) {
    geoBtn.addEventListener('click', () => {
      if (!navigator.geolocation) { geoStatus.textContent = 'Navigatè pa sipòte GPS.'; return; }
      geoStatus.textContent = 'Ap chèche pozisyon...';
      navigator.geolocation.getCurrentPosition(pos => {
        lat = pos.coords.latitude;
        lng = pos.coords.longitude;
        geoStatus.innerHTML = `Pozisyon jwenn: ${lat.toFixed(5)}, ${lng.toFixed(5)}`;
        document.getElementById('latitude').value = lat;
        document.getElementById('longitude').value = lng;
      }, () => { geoStatus.textContent = 'Pa ka jwenn pozisyon.'; }, { enableHighAccuracy: true, timeout: 15000 });
    });
  }

  const photosInput = form.querySelector('[name="photos"]');
  if (photosInput) {
    photosInput.addEventListener('change', () => {
      if (photosInput.files.length > 5) {
        alert('Maksimòm 5 foto.');
        photosInput.value = '';
      }
    });
  }

  form.addEventListener('submit', async e => {
    e.preventDefault();
    const fd = new FormData(form);
    if (lat !== null) { fd.set('latitude', lat); fd.set('longitude', lng); }

    const submitBtn = form.querySelector('button[type="submit"]');
    submitBtn.disabled = true;
    submitBtn.textContent = 'Ap pibliye...';

    try {
      await apiFetch('/api/annonces', { method: 'POST', body: fd });
      alert('Anons ou a pibliye avèk siksè.');
      window.location.href = 'annonces.html';
    } catch (err) {
      alert('Erè: ' + err.message);
    } finally {
      submitBtn.disabled = false;
      submitBtn.textContent = 'Pibliye Anons la';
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
    grid.innerHTML = list.slice(0, 8).map(a => `
      <div class="col-md-6 col-lg-3">
        <article class="property-card">
          <div class="thumb">
            <img src="${escapeHTML((a.photos && a.photos[0]) || '')}" alt="${escapeHTML(a.titre)}" loading="lazy">
            <span class="tag">${escapeHTML(a.type)}</span>
            <div class="watermark">${escapeHTML(a.proprietaire_nom || '')}${a.adresse ? ' - ' + escapeHTML(a.adresse) : ''}</div>
          </div>
          <div class="body">
            <h3 class="title">${escapeHTML(a.titre)}</h3>
            <div class="meta"><span>${escapeHTML(a.adresse || '')}</span></div>
          </div>
        </article>
      </div>
    `).join('');
  } catch (e) {
    grid.innerHTML = '<p class="section-desc">Erè chajman.</p>';
  }
}

/* ---------- Init ---------- */

document.addEventListener('DOMContentLoaded', () => {
  updateNavAuth();
  loadHomeListings();
  initHomeSearch();
  initNewsletter();
  initAnnoncesPage();
  initPublierPage();
  initPortfolioPage();
});
