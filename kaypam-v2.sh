#!/usr/bin/env bash
# KAY PAM v2 - lanse sa a andedan dosye pwojè a: bash kaypam-v2.sh
set -e
[ -f server.js ] && [ -d public ] || { echo "Antre nan dosye KAY PAM lan anvan."; exit 1; }
BK="../kaypam-sovgad-$(date +%Y%m%d-%H%M%S)"
mkdir -p "$BK"
cp -r server.js package.json db public README.md render.yaml init-db.js seed-demo.js .env.example "$BK"/
echo "Sovgad: $BK"
mkdir -p db public/css public/js

cat > package.json << 'EOF'
{
  "name": "kay-pam",
  "version": "2.0.0",
  "description": "KAY PAM - Platfòm imobilye Gonaïves",
  "main": "server.js",
  "scripts": {
    "start": "node server.js",
    "dev": "node server.js"
  },
  "engines": {
    "node": ">=18"
  },
  "dependencies": {
    "@aws-sdk/client-s3": "^3.1197.0",
    "@aws-sdk/s3-request-presigner": "^3.1197.0",
    "bcryptjs": "^2.4.3",
    "cloudinary": "^1.41.3",
    "cors": "^2.8.5",
    "dotenv": "^16.4.5",
    "express": "^4.19.2",
    "express-rate-limit": "^7.2.0",
    "helmet": "^7.1.0",
    "jsonwebtoken": "^9.0.2",
    "multer": "^1.4.5-lts.1",
    "pg": "^8.11.5"
  }
}
EOF

cat > render.yaml << 'EOF'
services:
  - type: web
    name: kay-pam
    env: node
    plan: free
    region: ohio
    buildCommand: npm install
    startCommand: node server.js
    envVars:
      - key: NODE_VERSION
        value: 20.11.0
      - key: DATABASE_URL
        sync: false
      - key: JWT_SECRET
        sync: false
      - key: ADMIN_EMAIL
        value: ogsunentreprise@gmail.com
      - key: ADMIN_PASSWORD
        sync: false
      - key: AWS_ENDPOINT_URL_S3
        value: https://br-rough-flower-bonqrxp3.storage.c-11.us-east-2.aws.neon.tech
      - key: AWS_ACCESS_KEY_ID
        sync: false
      - key: AWS_SECRET_ACCESS_KEY
        sync: false
      - key: AWS_REGION
        value: us-east-2
      - key: S3_BUCKET
        value: kay-pam-uploads
EOF

cat > .env.example << 'EOF'
PORT=3000
DATABASE_URL=postgresql://user:pass@host/db?sslmode=require
JWT_SECRET=chanje_sa_ak_yon_stren_long_ak_o_aza
ADMIN_EMAIL=ogsunentreprise@gmail.com
ADMIN_PASSWORD=mete_yon_modpas_ki_solid
AWS_ENDPOINT_URL_S3=https://your-neon-storage-endpoint
AWS_ACCESS_KEY_ID=your_access_key
AWS_SECRET_ACCESS_KEY=your_secret_key
AWS_REGION=us-east-2
S3_BUCKET=kay-pam-uploads
EOF

cat > README.md << 'EOF'
# KAY PAM - Platfòm imobilye Gonaïves (v2)

Node.js, Express, PostgreSQL (Neon), Neon Object Storage, Render, Bootstrap 5.3.

## Sa ki fèt nan v2
- Sekirite: pèsonn pa ka enskri kòm admin; kont admin an soti sèlman nan ADMIN_EMAIL / ADMIN_PASSWORD
- Filigran (KAY PAM, non propriétè, zòn) ekri andedan chak foto anvan li monte
- Paj detay (annonce.html), galri, videyo, GPS, OpenStreetMap, bouton Kontakte
- Chat an tan reyèl (Server-Sent Events), mesaj ki poko li, repons rapid
- Peyman manyèl Natcash / Moncash: deklarasyon tranzaksyon, validasyon admin
- Panel admin: peyman, anons (VIP, kache, efase), itilizatè
- Retire fo estatistik, fo temwayaj ak fòm nouvèl ki pa t fè anyen

## Varyab obligatwa (Render > Environment)
DATABASE_URL, JWT_SECRET (16 karaktè minimòm), ADMIN_EMAIL, ADMIN_PASSWORD (8 minimòm),
AWS_ENDPOINT_URL_S3, AWS_ACCESS_KEY_ID, AWS_SECRET_ACCESS_KEY, AWS_REGION, S3_BUCKET

Pa janm ekri modpas nan kòd la oswa nan README a. Panel admin: /admin.html

## Lanse
    npm install
    node server.js        # tab yo kreye / mete ajou pou kont yo
    node seed-demo.js     # opsyonèl: anons demonstrasyon

## Limit ou dwe konnen
- Filigran an fèt nan navigatè a. Videyo yo gen sèlman yon filigran sou ekran an.
- Foto ki te monte anvan v2 yo gen sèlman filigran sou ekran an.
- Plan gratis Render dòmi lè pa gen vizit; premye chajman an ka pran tan.

## Sa ki rete
- Modifye yon anons ki deja pibliye
- Reyinisyalize modpas
- Notifikasyon lè aplikasyon an fèmen
EOF

cat > server.js << 'EOF'
/* KAY PAM - Server Express */
require('dotenv').config();
const express = require('express');
const path = require('path');
const crypto = require('crypto');
const helmet = require('helmet');
const bcrypt = require('bcryptjs');
const jwt = require('jsonwebtoken');
const multer = require('multer');
const { Pool } = require('pg');
const rateLimit = require('express-rate-limit');
const { S3Client, PutObjectCommand, GetObjectCommand, DeleteObjectCommand } = require('@aws-sdk/client-s3');
const { getSignedUrl } = require('@aws-sdk/s3-request-presigner');

const PORT = process.env.PORT || 3000;
const JWT_SECRET = process.env.JWT_SECRET;
if (!JWT_SECRET || JWT_SECRET.length < 16) {
  console.error('JWT_SECRET manke oswa li two kout (16 karaktè minimòm).');
  process.exit(1);
}

const PRI_ABONMAN = 1000;
const TIP = ['Vann', 'Lwe'];
const KATEGORI = ['Kay', 'Apartman', 'Teren', 'Komèsyal', 'Depo'];
const FOTO_MAX = 8 * 1024 * 1024;
const VIDEYO_MAX = 30 * 1024 * 1024;

const app = express();
app.set('trust proxy', 1); // Render mete yon proxy devan server a

/* ---------- Baz done ---------- */
const pool = new Pool({
  connectionString: process.env.DATABASE_URL,
  ssl: /localhost|127\.0\.0\.1/.test(process.env.DATABASE_URL || '') ? false : { rejectUnauthorized: false }
});
pool.on('error', e => console.error('Erè pool:', e.message));
const q = (sql, params) => pool.query(sql, params);

async function initDB() {
  const fs = require('fs');
  await q(fs.readFileSync(path.join(__dirname, 'db', 'schema.sql'), 'utf8'));
  await seedAdmin();
  console.log('Baz done a pare');
}

async function seedAdmin() {
  const email = (process.env.ADMIN_EMAIL || '').trim().toLowerCase();
  const password = process.env.ADMIN_PASSWORD || '';
  if (!email || password.length < 8) {
    console.warn('Panel admin an pa konfigire: mete ADMIN_EMAIL ak ADMIN_PASSWORD (8 karaktè minimòm).');
    return;
  }
  if (password === 'admin2026') console.warn('ATANSYON: chanje ADMIN_PASSWORD, ansyen modpas la te ekri nan kòd la.');
  const hash = await bcrypt.hash(password, 10);
  const found = await q('SELECT id FROM users WHERE lower(email)=$1', [email]);
  if (found.rows.length) {
    await q("UPDATE users SET role='admin', password_hash=$1 WHERE id=$2", [hash, found.rows[0].id]);
  } else {
    await q("INSERT INTO users (nom,email,telephone,password_hash,role) VALUES ('Admin KAY PAM',$1,'32924776',$2,'admin')", [email, hash]);
  }
  // Ansyen vèsyon an te kite nenpòt moun enskri kòm admin
  const r = await q("UPDATE users SET role='locataire' WHERE role='admin' AND lower(email)<>$1", [email]);
  if (r.rowCount) console.warn(r.rowCount + ' kont admin ki pa otorize retounen lokatè.');
}

/* ---------- Depo fichye (Neon Object Storage) ---------- */
const s3 = new S3Client({
  region: process.env.AWS_REGION,
  endpoint: process.env.AWS_ENDPOINT_URL_S3,
  credentials: {
    accessKeyId: process.env.AWS_ACCESS_KEY_ID,
    secretAccessKey: process.env.AWS_SECRET_ACCESS_KEY
  },
  forcePathStyle: true
});
const BUCKET = process.env.S3_BUCKET || 'kay-pam-uploads';
const isUrl = v => v.startsWith('/') || v.startsWith('http://') || v.startsWith('https://');

async function uploadFile(file, folder) {
  const key = `kay-pam/${folder}/${crypto.randomUUID()}`;
  await s3.send(new PutObjectCommand({ Bucket: BUCKET, Key: key, Body: file.buffer, ContentType: file.mimetype }));
  return key;
}
async function fileUrl(key) {
  if (!key || isUrl(key)) return key;
  try {
    return await getSignedUrl(s3, new GetObjectCommand({ Bucket: BUCKET, Key: key }), { expiresIn: 3600 });
  } catch (e) {
    console.error('Signed URL:', e.message);
    return null;
  }
}
async function deleteFiles(keys) {
  for (const key of keys.filter(k => k && !isUrl(k))) {
    try { await s3.send(new DeleteObjectCommand({ Bucket: BUCKET, Key: key })); }
    catch (e) { console.error('Efase fichye:', e.message); }
  }
}
async function mapMedia(rows) {
  return Promise.all(rows.map(async r => {
    const photos = Array.isArray(r.photos) ? r.photos : [];
    r.photos = (await Promise.all(photos.map(fileUrl))).filter(Boolean);
    r.video_url = r.video_url ? await fileUrl(r.video_url) : null;
    return r;
  }));
}

/* ---------- Middlewares ---------- */
app.use(helmet({ contentSecurityPolicy: false, crossOriginEmbedderPolicy: false, referrerPolicy: { policy: 'strict-origin-when-cross-origin' } }));
app.use(express.json({ limit: '100kb' }));
app.use(express.static(path.join(__dirname, 'public')));

const limiter = (max, minutes) => rateLimit({
  windowMs: minutes * 60 * 1000, max,
  message: { error: 'Twòp demann. Tann kèk minit.' }
});
const authLimiter = limiter(30, 15);
const messageLimiter = limiter(60, 1);

const upload = multer({
  storage: multer.memoryStorage(),
  limits: { fileSize: VIDEYO_MAX, files: 6 },
  fileFilter: (req, file, cb) => {
    const ok = file.fieldname === 'photos'
      ? /^image\/(jpeg|png|webp)$/.test(file.mimetype)
      : /^video\/(mp4|webm|quicktime|3gpp)$/.test(file.mimetype);
    cb(ok ? null : Object.assign(new Error('Fòma fichye a pa aksepte.'), { status: 400 }), ok);
  }
}).fields([{ name: 'photos', maxCount: 5 }, { name: 'video', maxCount: 1 }]);

// Atrape erè nan tout wout async
const h = fn => (req, res, next) => fn(req, res, next).catch(next);
const fail = (res, code, error) => res.status(code).json({ error });
const validId = v => /^\d{1,9}$/.test(String(v));
const text = (v, max) => String(v == null ? '' : v).trim().slice(0, max);

app.param('id', (req, res, next, id) => (validId(id) ? next() : fail(res, 404, 'Pa jwenn')));

async function userFromToken(token) {
  try {
    const data = jwt.verify(token, JWT_SECRET);
    if (data.purpose) return null;
    // Wòl la toujou soti nan baz done a, pa nan token an
    const r = await q('SELECT id, nom, email, telephone, role, subscription_expires_at, trial_started_at FROM users WHERE id=$1', [data.id]);
    return r.rows[0] || null;
  } catch (e) { return null; }
}
const bearer = req => (req.headers.authorization || '').replace(/^Bearer /, '');

const auth = h(async (req, res, next) => {
  req.user = await userFromToken(bearer(req));
  if (!req.user) return fail(res, 401, 'Ou dwe konekte.');
  next();
});
const admin = (req, res, next) => (req.user.role === 'admin' ? next() : fail(res, 403, 'Aksè refize'));

const subscriptionOk = u => u.role === 'admin' ||
  (u.subscription_expires_at && new Date(u.subscription_expires_at) > new Date());

/* ---------- Jeneral ---------- */
app.get('/api/health', h(async (req, res) => {
  await q('SELECT 1');
  res.json({ ok: true });
}));

app.get('/api/stats', h(async (req, res) => {
  const r = await q(`SELECT COUNT(*) FILTER (WHERE type='Vann')::int AS vann,
    COUNT(*) FILTER (WHERE type='Lwe')::int AS lwe,
    COUNT(DISTINCT adresse)::int AS zones FROM annonces WHERE active`);
  res.json(r.rows[0]);
}));

/* ---------- Kont ---------- */
const sign = u => jwt.sign({ id: u.id }, JWT_SECRET, { expiresIn: '30d' });
const publicUser = u => { const { password_hash, ...rest } = u; return rest; };

app.post('/api/auth/register', authLimiter, h(async (req, res) => {
  const nom = text(req.body.nom, 120);
  const email = text(req.body.email, 180).toLowerCase();
  const telephone = text(req.body.telephone, 30);
  const password = String(req.body.password || '');
  if (!nom || !/^\S+@\S+\.\S+$/.test(email) || telephone.replace(/\D/g, '').length < 8) {
    return fail(res, 400, 'Verifye non, imèl ak telefòn ou.');
  }
  if (password.length < 6) return fail(res, 400, 'Modpas la dwe gen 6 karaktè omwen.');
  if (email === (process.env.ADMIN_EMAIL || '').toLowerCase()) return fail(res, 409, 'Imèl deja itilize');
  if ((await q('SELECT 1 FROM users WHERE lower(email)=$1', [email])).rows.length) return fail(res, 409, 'Imèl deja itilize');

  const role = req.body.role === 'proprietaire' ? 'proprietaire' : 'locataire';
  const r = await q(
    `INSERT INTO users (nom,email,telephone,password_hash,role,subscription_expires_at)
     VALUES ($1,$2,$3,$4,$5, NOW() + INTERVAL '1 month') RETURNING *`,
    [nom, email, telephone, await bcrypt.hash(password, 10), role]);
  res.json({ user: publicUser(r.rows[0]), token: sign(r.rows[0]) });
}));

app.post('/api/auth/login', authLimiter, h(async (req, res) => {
  const email = text(req.body.email, 180).toLowerCase();
  const r = await q('SELECT * FROM users WHERE lower(email)=$1', [email]);
  const user = r.rows[0];
  if (!user || !(await bcrypt.compare(String(req.body.password || ''), user.password_hash))) {
    return fail(res, 401, 'Imèl oswa modpas pa bon.');
  }
  res.json({ user: publicUser(user), token: sign(user) });
}));

app.get('/api/auth/me', auth, (req, res) => res.json(req.user));

// Yon lokatè ki vle pibliye vin propriétè; mwa gratis la konte depi enskripsyon an
app.post('/api/auth/devenir-proprietaire', auth, h(async (req, res) => {
  if (req.user.role === 'locataire') {
    await q(`UPDATE users SET role='proprietaire',
      subscription_expires_at = COALESCE(trial_started_at, created_at, NOW()) + INTERVAL '1 month' WHERE id=$1`, [req.user.id]);
  }
  res.json(await userFromToken(bearer(req)));
}));

/* ---------- Anons ---------- */
const SELECT_ANN = `SELECT a.*, u.nom AS proprietaire_nom, u.telephone AS proprietaire_tel
  FROM annonces a JOIN users u ON a.user_id=u.id`;

app.get('/api/annonces', h(async (req, res) => {
  const { type, categorie, katye, prixMin, prixMax, tri } = req.query;
  const where = ['a.active'];
  const params = [];
  const add = (clause, value) => { params.push(value); where.push(clause.replace(/\?/g, '$' + params.length)); };
  if (type) add('a.type=?', text(type, 20));
  if (categorie) add('a.categorie=?', text(categorie, 40));
  if (katye) add('a.adresse ILIKE ?', '%' + text(katye, 80) + '%');
  if (Number(prixMin) > 0) add('a.prix >= ?', Number(prixMin));
  if (Number(prixMax) > 0) add('a.prix <= ?', Number(prixMax));
  if (req.query.q) add('(a.titre ILIKE ? OR a.description ILIKE ? OR a.adresse ILIKE ?)', '%' + text(req.query.q, 80) + '%');
  const order = { 'pri-asc': 'a.prix ASC', 'pri-desc': 'a.prix DESC' }[tri] || 'a.vip DESC, a.created_at DESC';
  const r = await q(`${SELECT_ANN} WHERE ${where.join(' AND ')} ORDER BY ${order} LIMIT 100`, params);
  res.json(await mapMedia(r.rows));
}));

app.get('/api/annonces/:id', h(async (req, res) => {
  const r = await q(`${SELECT_ANN} WHERE a.id=$1`, [req.params.id]);
  const a = r.rows[0];
  if (!a) return fail(res, 404, 'Anons sa a pa egziste.');
  if (!a.active) {
    const user = await userFromToken(bearer(req));
    if (!user || (user.id !== a.user_id && user.role !== 'admin')) return fail(res, 404, 'Anons sa a pa disponib.');
  }
  res.json((await mapMedia([a]))[0]);
}));

const canPublish = (req, res, next) => {
  if (req.user.role === 'locataire') return fail(res, 403, 'Pase sou kont propriétè pou pibliye.');
  if (!subscriptionOk(req.user)) return fail(res, 403, 'Abònman ekspire. Peye 1000 GDES pou kontinye.');
  next();
};

app.post('/api/annonces', auth, canPublish, limiter(20, 60), upload, h(async (req, res) => {
  const b = req.body;
  const titre = text(b.titre, 200);
  const adresse = text(b.adresse, 200);
  const prix = Number(b.prix);
  if (!titre || !adresse || !TIP.includes(b.type) || !KATEGORI.includes(b.categorie) || !(prix > 0 && prix < 1e11)) {
    return fail(res, 400, 'Verifye tit, tip, kategori, adrès ak pri a.');
  }
  const count = v => Math.min(Math.max(parseInt(v, 10) || 0, 0), 1000000);
  const coord = (v, max) => (v !== '' && v != null && Math.abs(Number(v)) <= max ? Number(v) : null);
  const photoFiles = (req.files && req.files.photos) || [];
  const videoFile = req.files && req.files.video && req.files.video[0];
  if (photoFiles.some(f => f.size > FOTO_MAX)) return fail(res, 400, 'Chak foto dwe mwens pase 8 Mo.');

  const photos = [];
  let video = null;
  try {
    for (const f of photoFiles) photos.push(await uploadFile(f, 'photos'));
    if (videoFile) video = await uploadFile(videoFile, 'videos');
    const r = await q(
      `INSERT INTO annonces (user_id,titre,type,categorie,description,prix,chambres,sdb,surface,adresse,latitude,longitude,photos,video_url,stamped)
       VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14,$15) RETURNING *`,
      [req.user.id, titre, b.type, b.categorie, text(b.description, 4000), prix, count(b.chambres), count(b.sdb), count(b.surface),
       adresse, coord(b.latitude, 90), coord(b.longitude, 180), JSON.stringify(photos), video, b.stamped === '1']);
    res.json(r.rows[0]);
  } catch (e) {
    await deleteFiles([...photos, video]);
    throw e;
  }
}));

app.get('/api/mes-annonces', auth, h(async (req, res) => {
  const r = await q(`${SELECT_ANN} WHERE a.user_id=$1 ORDER BY a.created_at DESC`, [req.user.id]);
  res.json(await mapMedia(r.rows));
}));

async function ownAnnonce(req, res) {
  const r = await q('SELECT * FROM annonces WHERE id=$1', [req.params.id]);
  const a = r.rows[0];
  if (!a) { fail(res, 404, 'Pa jwenn'); return null; }
  if (a.user_id !== req.user.id && req.user.role !== 'admin') { fail(res, 403, 'Aksè refize'); return null; }
  return a;
}

app.patch('/api/annonces/:id/active', auth, h(async (req, res) => {
  if (!(await ownAnnonce(req, res))) return;
  const r = await q('UPDATE annonces SET active = NOT active WHERE id=$1 RETURNING id, active', [req.params.id]);
  res.json(r.rows[0]);
}));

app.delete('/api/annonces/:id', auth, h(async (req, res) => {
  const a = await ownAnnonce(req, res);
  if (!a) return;
  await q('DELETE FROM annonces WHERE id=$1', [a.id]);
  await deleteFiles([...(a.photos || []), a.video_url]);
  res.json({ ok: true });
}));

/* ---------- Peyman manyèl ---------- */
app.post('/api/paiements', auth, limiter(10, 60), h(async (req, res) => {
  const methode = req.body.methode;
  const reference = text(req.body.reference, 60).toUpperCase();
  const mois = Number(req.body.mois);
  if (!['Natcash', 'Moncash'].includes(methode)) return fail(res, 400, 'Chwazi Natcash oswa Moncash.');
  if (!/^[A-Z0-9._-]{5,60}$/.test(reference)) return fail(res, 400, 'Antre nimewo tranzaksyon an jan li ye sou resi a.');
  if (!Number.isInteger(mois) || mois < 1 || mois > 12) return fail(res, 400, 'Chwazi ant 1 ak 12 mwa.');
  if (req.user.role !== 'proprietaire') return fail(res, 400, 'Se sèlman propriétè yo ki peye abònman.');
  const dup = await q("SELECT 1 FROM paiements WHERE upper(reference)=$1 AND statut<>'rejte'", [reference]);
  if (dup.rows.length) return fail(res, 409, 'Nimewo tranzaksyon sa a deja anrejistre.');
  const r = await q(
    'INSERT INTO paiements (user_id,montant,methode,reference,mois) VALUES ($1,$2,$3,$4,$5) RETURNING *',
    [req.user.id, mois * PRI_ABONMAN, methode, reference, mois]);
  res.json(r.rows[0]);
}));

app.get('/api/paiements', auth, h(async (req, res) => {
  const r = await q('SELECT * FROM paiements WHERE user_id=$1 ORDER BY created_at DESC LIMIT 50', [req.user.id]);
  res.json(r.rows);
}));

/* ---------- Admin ---------- */
app.get('/api/admin/annonces', auth, admin, h(async (req, res) => {
  const r = await q(`SELECT a.*, u.nom AS proprietaire_nom, u.email AS proprietaire_email, u.telephone AS proprietaire_tel
    FROM annonces a JOIN users u ON a.user_id=u.id ORDER BY a.created_at DESC`);
  res.json(await mapMedia(r.rows));
}));

app.patch('/api/admin/annonces/:id/vip', auth, admin, h(async (req, res) => {
  const r = await q('UPDATE annonces SET vip = NOT vip WHERE id=$1 RETURNING id, vip', [req.params.id]);
  r.rows[0] ? res.json(r.rows[0]) : fail(res, 404, 'Pa jwenn');
}));

app.get('/api/admin/users', auth, admin, h(async (req, res) => {
  const r = await q('SELECT id, nom, email, telephone, role, subscription_expires_at, created_at FROM users ORDER BY created_at DESC');
  res.json(r.rows);
}));

const extend = (db, userId, mois) => db.query(
  `UPDATE users SET subscription_expires_at = GREATEST(COALESCE(subscription_expires_at, NOW()), NOW()) + make_interval(months => $1)
   WHERE id=$2 RETURNING id, subscription_expires_at`, [mois, userId]);

app.patch('/api/admin/users/:id/abonnement', auth, admin, h(async (req, res) => {
  const mois = Math.min(Math.max(parseInt(req.body.mois, 10) || 1, 1), 12);
  const r = await extend(pool, req.params.id, mois);
  r.rows[0] ? res.json(r.rows[0]) : fail(res, 404, 'Pa jwenn');
}));

app.get('/api/admin/paiements', auth, admin, h(async (req, res) => {
  const r = await q(`SELECT p.*, u.nom, u.email, u.telephone FROM paiements p JOIN users u ON u.id=p.user_id
    ORDER BY (p.statut='en_attente') DESC, p.created_at DESC LIMIT 200`);
  res.json(r.rows);
}));

app.patch('/api/admin/paiements/:id', auth, admin, h(async (req, res) => {
  const statut = req.body.statut;
  if (!['valide', 'rejte'].includes(statut)) return fail(res, 400, 'Estati pa bon.');
  const client = await pool.connect();
  try {
    await client.query('BEGIN');
    // Kondisyon an_attant lan anpeche yo valide menm peyman an de fwa
    const r = await client.query("UPDATE paiements SET statut=$1 WHERE id=$2 AND statut='en_attente' RETURNING *", [statut, req.params.id]);
    if (!r.rows[0]) { await client.query('ROLLBACK'); return fail(res, 409, 'Peyman sa a deja trete.'); }
    if (statut === 'valide') await extend(client, r.rows[0].user_id, r.rows[0].mois);
    await client.query('COMMIT');
    res.json(r.rows[0]);
  } catch (e) {
    await client.query('ROLLBACK');
    throw e;
  } finally {
    client.release();
  }
}));

/* ---------- Chat an tan reyèl (Server-Sent Events) ---------- */
const streams = new Map(); // userId -> Set de koneksyon
function push(userId, data) {
  for (const res of streams.get(userId) || []) res.write(`data: ${JSON.stringify(data)}\n\n`);
}

// EventSource pa ka voye header, donk li itilize yon tikè ki dire 1 minit
app.post('/api/chat/ticket', auth, (req, res) => {
  res.json({ ticket: jwt.sign({ id: req.user.id, purpose: 'sse' }, JWT_SECRET, { expiresIn: '1m' }) });
});

app.get('/api/chat/stream', (req, res) => {
  let data;
  try { data = jwt.verify(String(req.query.ticket || ''), JWT_SECRET); } catch (e) { return fail(res, 401, 'Tikè pa bon'); }
  if (data.purpose !== 'sse') return fail(res, 401, 'Tikè pa bon');
  res.writeHead(200, { 'Content-Type': 'text/event-stream', 'Cache-Control': 'no-cache, no-transform', 'X-Accel-Buffering': 'no' });
  res.write('retry: 3000\n\n');
  if (!streams.has(data.id)) streams.set(data.id, new Set());
  streams.get(data.id).add(res);
  const ping = setInterval(() => res.write(': ping\n\n'), 25000);
  req.on('close', () => {
    clearInterval(ping);
    const set = streams.get(data.id);
    if (set) { set.delete(res); if (!set.size) streams.delete(data.id); }
  });
});

app.post('/api/conversations', auth, h(async (req, res) => {
  if (!validId(req.body.annonce_id)) return fail(res, 404, 'Anons pa jwenn');
  const ann = await q('SELECT user_id FROM annonces WHERE id=$1 AND active', [req.body.annonce_id]);
  if (!ann.rows.length) return fail(res, 404, 'Anons pa jwenn');
  const owner = ann.rows[0].user_id;
  if (owner === req.user.id) return fail(res, 400, 'Se anons pa ou.');
  const r = await q(
    `INSERT INTO conversations (annonce_id,proprietaire_id,locataire_id) VALUES ($1,$2,$3)
     ON CONFLICT (annonce_id,proprietaire_id,locataire_id) DO UPDATE SET annonce_id=EXCLUDED.annonce_id RETURNING *`,
    [req.body.annonce_id, owner, req.user.id]);
  res.json(r.rows[0]);
}));

app.get('/api/conversations', auth, h(async (req, res) => {
  const r = await q(
    `SELECT c.id, c.annonce_id, a.titre AS annonce_titre,
       o.nom AS other_nom, o.telephone AS other_tel,
       m.contenu AS last_message, COALESCE(m.created_at, c.created_at) AS last_at,
       (SELECT COUNT(*)::int FROM messages x WHERE x.conversation_id=c.id AND x.sender_id<>$1 AND x.read_at IS NULL) AS unread
     FROM conversations c
     JOIN annonces a ON a.id=c.annonce_id
     JOIN users o ON o.id = CASE WHEN c.proprietaire_id=$1 THEN c.locataire_id ELSE c.proprietaire_id END
     LEFT JOIN LATERAL (SELECT contenu, created_at FROM messages WHERE conversation_id=c.id ORDER BY id DESC LIMIT 1) m ON TRUE
     WHERE c.proprietaire_id=$1 OR c.locataire_id=$1
     ORDER BY last_at DESC`, [req.user.id]);
  res.json(r.rows);
}));

async function ownConversation(req, res) {
  const r = await q('SELECT * FROM conversations WHERE id=$1', [req.params.id]);
  const c = r.rows[0];
  if (!c) { fail(res, 404, 'Pa jwenn'); return null; }
  if (c.proprietaire_id !== req.user.id && c.locataire_id !== req.user.id) { fail(res, 403, 'Aksè refize'); return null; }
  c.otherId = c.proprietaire_id === req.user.id ? c.locataire_id : c.proprietaire_id;
  return c;
}

app.get('/api/conversations/:id/messages', auth, h(async (req, res) => {
  const c = await ownConversation(req, res);
  if (!c) return;
  const read = await q('UPDATE messages SET read_at=NOW() WHERE conversation_id=$1 AND sender_id<>$2 AND read_at IS NULL', [c.id, req.user.id]);
  if (read.rowCount) push(c.otherId, { type: 'read', conversation_id: c.id });
  const r = await q('SELECT * FROM (SELECT * FROM messages WHERE conversation_id=$1 ORDER BY id DESC LIMIT 200) t ORDER BY id', [c.id]);
  res.json(r.rows);
}));

app.post('/api/conversations/:id/messages', auth, messageLimiter, h(async (req, res) => {
  const c = await ownConversation(req, res);
  if (!c) return;
  const contenu = text(req.body.contenu, 2000);
  if (!contenu) return fail(res, 400, 'Mesaj vid');
  const r = await q('INSERT INTO messages (conversation_id,sender_id,contenu) VALUES ($1,$2,$3) RETURNING *', [c.id, req.user.id, contenu]);
  const event = { type: 'message', conversation_id: c.id };
  push(c.otherId, event);
  push(req.user.id, event);
  res.json(r.rows[0]);
}));

/* ---------- Erè ak paj ki pa egziste ---------- */
app.use('/api', (req, res) => fail(res, 404, 'Wout pa egziste'));
app.use((req, res) => res.status(404).sendFile(path.join(__dirname, 'public', '404.html')));
app.use((err, req, res, next) => {
  if (err instanceof multer.MulterError) {
    return fail(res, 400, err.code === 'LIMIT_FILE_SIZE' ? 'Fichye a twò gwo (videyo: 30 Mo maksimòm).' : 'Maksimòm 5 foto ak 1 videyo.');
  }
  if (err.status && err.status < 500) return fail(res, err.status, err.status === 400 && err.type ? 'Demann lan pa bon.' : err.message);
  console.error(req.method, req.path, err);
  fail(res, 500, 'Erè sèvè. Eseye ankò.');
});

initDB()
  .then(() => app.listen(PORT, '0.0.0.0', () => console.log('KAY PAM ap kouri sou pò ' + PORT)))
  .catch(e => { console.error('Erè demaraj:', e.message); process.exit(1); });
EOF

cat > init-db.js << 'EOF'
require('dotenv').config();
const fs = require('fs');
const path = require('path');
const { Pool } = require('pg');

const url = process.env.DATABASE_URL || '';
const pool = new Pool({ connectionString: url, ssl: /localhost|127\.0\.0\.1/.test(url) ? false : { rejectUnauthorized: false } });

pool.query(fs.readFileSync(path.join(__dirname, 'db', 'schema.sql'), 'utf8'))
  .then(() => { console.log('Tab yo pare.'); process.exit(0); })
  .catch(e => { console.error('Erè:', e.message); process.exit(1); });
EOF

cat > seed-demo.js << 'EOF'
/* Antre 5 anons demonstrasyon. Efase yo nan panel admin anvan ou lanse sit la pou tout bon. */
require('dotenv').config();
const crypto = require('crypto');
const { Pool } = require('pg');
const bcrypt = require('bcryptjs');

const url = process.env.DATABASE_URL || '';
const pool = new Pool({ connectionString: url, ssl: /localhost|127\.0\.0\.1/.test(url) ? false : { rejectUnauthorized: false } });

const demos = [
  ['Villa modèn ak pisin - Gatro', 'Vann', 'Kay', 4500000, 4, 3, 2800, 'Gatro, Gonaïves', 19.4512, -72.6895, true],
  ['Apartman 3 chanm - Parc Vincent', 'Lwe', 'Apartman', 18000, 3, 2, 1400, 'Parc Vincent, Gonaïves', 19.4485, -72.6820, false],
  ['Kay familyal - Bretagne', 'Vann', 'Kay', 2800000, 3, 2, 2200, 'Bretagne, Gonaïves', 19.4600, -72.6750, true],
  ['Villa ak teras - K-Soley', 'Lwe', 'Kay', 45000, 5, 4, 3200, 'K-Soley, Gonaïves', 19.4550, -72.6910, false],
  ['Espas komèsyal - Route Datte', 'Vann', 'Komèsyal', 3500000, 0, 2, 2000, 'Route Datte, Gonaïves', 19.4430, -72.6850, false]
];

(async () => {
  try {
    // Modpas o aza: pèsonn pa ka konekte sou kont demo a
    const hash = await bcrypt.hash(crypto.randomBytes(24).toString('hex'), 10);
    const prop = await pool.query(
      `INSERT INTO users (nom,email,telephone,password_hash,role,subscription_expires_at)
       VALUES ('Demo KAY PAM','demo@kaypam.ht','32924776',$1,'proprietaire', NOW() + INTERVAL '1 year')
       ON CONFLICT (email) DO UPDATE SET password_hash = EXCLUDED.password_hash RETURNING id`, [hash]);
    const id = prop.rows[0].id;
    const count = await pool.query('SELECT COUNT(*)::int AS n FROM annonces WHERE user_id=$1', [id]);
    if (count.rows[0].n) {
      console.log('Anons demo yo deja la. Anyen pa ajoute.');
    } else {
      for (const [i, d] of demos.entries()) {
        await pool.query(
          `INSERT INTO annonces (user_id,titre,type,categorie,prix,chambres,sdb,surface,adresse,latitude,longitude,vip,description,photos)
           VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14)`,
          [id, ...d, 'Anons demonstrasyon. Kay sa a pa disponib tout bon.', JSON.stringify([`/images/demo/kay${i + 1}.jpg`])]);
      }
      console.log('5 anons demo antre.');
    }
    process.exit(0);
  } catch (e) {
    console.error('Erè:', e.message);
    process.exit(1);
  }
})();
EOF

cat > db/schema.sql << 'EOF'
-- KAY PAM - Schema baz done

CREATE TABLE IF NOT EXISTS users (
  id SERIAL PRIMARY KEY,
  nom VARCHAR(120) NOT NULL,
  email VARCHAR(180) UNIQUE NOT NULL,
  telephone VARCHAR(30) NOT NULL,
  password_hash TEXT NOT NULL,
  role VARCHAR(20) NOT NULL DEFAULT 'locataire',
  trial_started_at TIMESTAMP DEFAULT NOW(),
  subscription_expires_at TIMESTAMP,
  created_at TIMESTAMP DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS annonces (
  id SERIAL PRIMARY KEY,
  user_id INTEGER REFERENCES users(id) ON DELETE CASCADE,
  titre VARCHAR(200) NOT NULL,
  type VARCHAR(20) NOT NULL,
  categorie VARCHAR(40) NOT NULL,
  description TEXT,
  prix NUMERIC(14,2) NOT NULL,
  chambres INTEGER DEFAULT 0,
  sdb INTEGER DEFAULT 0,
  surface INTEGER DEFAULT 0,
  adresse TEXT,
  latitude DOUBLE PRECISION,
  longitude DOUBLE PRECISION,
  photos JSONB DEFAULT '[]'::jsonb,
  video_url TEXT,
  vip BOOLEAN DEFAULT FALSE,
  active BOOLEAN DEFAULT TRUE,
  created_at TIMESTAMP DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS conversations (
  id SERIAL PRIMARY KEY,
  annonce_id INTEGER REFERENCES annonces(id) ON DELETE CASCADE,
  proprietaire_id INTEGER REFERENCES users(id) ON DELETE CASCADE,
  locataire_id INTEGER REFERENCES users(id) ON DELETE CASCADE,
  created_at TIMESTAMP DEFAULT NOW(),
  UNIQUE(annonce_id, proprietaire_id, locataire_id)
);

CREATE TABLE IF NOT EXISTS messages (
  id SERIAL PRIMARY KEY,
  conversation_id INTEGER REFERENCES conversations(id) ON DELETE CASCADE,
  sender_id INTEGER REFERENCES users(id) ON DELETE CASCADE,
  contenu TEXT NOT NULL,
  created_at TIMESTAMP DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS paiements (
  id SERIAL PRIMARY KEY,
  user_id INTEGER REFERENCES users(id) ON DELETE CASCADE,
  montant NUMERIC(10,2) NOT NULL,
  methode VARCHAR(20) NOT NULL,
  reference TEXT,
  statut VARCHAR(20) DEFAULT 'en_attente',
  created_at TIMESTAMP DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_annonces_user ON annonces(user_id);
CREATE INDEX IF NOT EXISTS idx_messages_conv ON messages(conversation_id);

-- Mizajou pou baz done ki te deja egziste
ALTER TABLE messages ADD COLUMN IF NOT EXISTS read_at TIMESTAMP;
ALTER TABLE paiements ADD COLUMN IF NOT EXISTS mois INTEGER NOT NULL DEFAULT 1;
ALTER TABLE annonces ADD COLUMN IF NOT EXISTS stamped BOOLEAN NOT NULL DEFAULT FALSE;
CREATE INDEX IF NOT EXISTS idx_paiements_user ON paiements(user_id);
EOF

cat > public/css/style.css << 'EOF'
:root {
  --bg: #0A0A0A; --bg-2: #111111; --card: #171717;
  --gold: #C9A96E; --gold-2: #E0C58F;
  --text: #F5F5F5; --muted: #A3A3A3;
  --line: rgba(201,169,110,.22); --line-soft: rgba(255,255,255,.08);
  --danger: #E5776B; --ok: #7FBF8E;
  --bs-body-bg: #0A0A0A; --bs-body-color: #F5F5F5; --bs-border-color: rgba(255,255,255,.08);
}
html { scroll-behavior: smooth; }
body { background: var(--bg); color: var(--text); font-family: Inter, system-ui, sans-serif; font-size: 15px; line-height: 1.65; overflow-x: hidden; }
h1, h2, h3, h4, .serif { font-family: 'Playfair Display', Georgia, serif; font-weight: 500; }
a { color: inherit; text-decoration: none; }
a:hover { color: var(--gold); }
:focus-visible { outline: 2px solid var(--gold); outline-offset: 2px; }
.text-gold { color: var(--gold); }
.muted { color: var(--muted); }
.small-2 { font-size: .8rem; }

/* Bouton */
.btn-gold, .btn-line {
  display: inline-flex; align-items: center; justify-content: center; gap: .45rem;
  min-height: 44px; padding: .55rem 1.3rem; border-radius: 2rem; border: 1px solid var(--gold);
  font-size: .85rem; font-weight: 600; letter-spacing: .03em; cursor: pointer; transition: .2s;
}
.btn-gold { background: linear-gradient(135deg, var(--gold-2), var(--gold)); color: #0A0A0A; }
.btn-gold:hover { color: #0A0A0A; filter: brightness(1.08); }
.btn-line { background: transparent; color: var(--gold); }
.btn-line:hover { background: var(--gold); color: #0A0A0A; }
.btn-gold:disabled, .btn-line:disabled { opacity: .5; cursor: default; }
.btn-danger-line { border-color: var(--danger); color: var(--danger); }
.btn-danger-line:hover { background: var(--danger); color: #0A0A0A; }
.btn-sm-kp { min-height: 38px; padding: .35rem .9rem; font-size: .78rem; }

/* Navigasyon */
.nav-kp { position: sticky; top: 0; z-index: 1030; background: rgba(10,10,10,.92); backdrop-filter: blur(12px); border-bottom: 1px solid var(--line); }
.nav-kp .inner { display: flex; align-items: center; justify-content: space-between; gap: 1rem; min-height: 64px; }
.brand { display: inline-flex; align-items: center; gap: .55rem; font-family: 'Playfair Display', serif; font-size: 1.2rem; letter-spacing: .08em; white-space: nowrap; }
.brand svg { color: var(--gold); }
.nav-links { display: none; gap: 1.4rem; font-size: .86rem; color: var(--muted); }
.nav-links a.active { color: var(--gold); }
.nav-actions { display: flex; align-items: center; gap: .5rem; }
.tabbar {
  position: fixed; bottom: 0; left: 0; right: 0; z-index: 1035; display: grid; grid-template-columns: repeat(5, 1fr);
  background: rgba(17,17,17,.97); border-top: 1px solid var(--line); padding-bottom: env(safe-area-inset-bottom);
}
.tabbar a { display: flex; flex-direction: column; align-items: center; gap: 2px; padding: .5rem 0 .4rem; font-size: .66rem; color: var(--muted); position: relative; }
.tabbar a.active { color: var(--gold); }
.tabbar .dot, .badge-count { background: var(--gold); color: #0A0A0A; border-radius: 1rem; font-size: .65rem; font-weight: 700; min-width: 18px; padding: 0 5px; line-height: 18px; text-align: center; }
.tabbar .dot { position: absolute; top: 3px; left: calc(50% + 6px); }
body.has-tabbar { padding-bottom: calc(64px + env(safe-area-inset-bottom)); }
@media (min-width: 992px) {
  .nav-links { display: flex; }
  .tabbar { display: none; }
  body.has-tabbar { padding-bottom: 0; }
}

/* Akèy */
.hero {
  min-height: 74vh; display: flex; align-items: flex-end; padding: 4rem 0 5.5rem;
  background: linear-gradient(180deg, rgba(10,10,10,.35), rgba(10,10,10,.72) 60%, #0A0A0A), url('../images/demo/kay1.jpg') center / cover;
}
.hero h1 { font-size: clamp(2.4rem, 9vw, 4.6rem); line-height: 1.06; }
.eyebrow { color: var(--gold); font-size: .72rem; letter-spacing: .26em; text-transform: uppercase; margin-bottom: .7rem; }
.section { padding: 3.5rem 0; }
.page { padding: 2rem 0 3.5rem; min-height: 70vh; }
.title { font-size: clamp(1.7rem, 5vw, 2.5rem); margin-bottom: .8rem; }
.panel { background: var(--card); border: 1px solid var(--line-soft); border-radius: 1rem; padding: 1.25rem; }
.panel.gold { border-color: var(--line); }
.search-panel { margin-top: -3.5rem; position: relative; z-index: 2; box-shadow: 0 20px 50px rgba(0,0,0,.55); }
.stat-num { font-family: 'Playfair Display', serif; font-size: 2rem; color: var(--gold); line-height: 1.1; }
.step-num { width: 40px; height: 40px; border: 1px solid var(--gold); border-radius: 50%; display: grid; place-items: center; color: var(--gold); font-family: 'Playfair Display', serif; margin-bottom: .8rem; }
.chips { display: flex; gap: .5rem; overflow-x: auto; padding-bottom: .4rem; }
.chips a { flex: 0 0 auto; border: 1px solid var(--line); border-radius: 2rem; padding: .4rem 1rem; font-size: .8rem; color: var(--muted); }

/* Fòm */
label { font-size: .7rem; letter-spacing: .1em; text-transform: uppercase; color: var(--muted); margin-bottom: .3rem; display: block; }
.form-control, .form-select { background-color: #101010; border-color: var(--line-soft); color: var(--text); min-height: 46px; font-size: 16px; border-radius: .6rem; }
.form-control:focus, .form-select:focus { background-color: #101010; color: var(--text); border-color: var(--gold); box-shadow: 0 0 0 .15rem rgba(201,169,110,.2); }
.form-control::placeholder { color: #6b6b6b; }

/* Kat kay */
.pcard { background: var(--card); border: 1px solid var(--line-soft); border-radius: 1rem; overflow: hidden; height: 100%; display: flex; flex-direction: column; transition: .25s; }
.pcard:hover { border-color: var(--gold); transform: translateY(-3px); }
.media { position: relative; display: block; aspect-ratio: 4/3; background: #0f0f0f; overflow: hidden; }
.media img, .media video { width: 100%; height: 100%; object-fit: cover; }
.wm {
  position: absolute; right: .5rem; bottom: .5rem; max-width: calc(100% - 1rem); pointer-events: none; z-index: 2;
  background: rgba(10,10,10,.72); border: 1px solid var(--line); border-radius: .3rem; padding: .2rem .55rem;
  font-size: .66rem; color: var(--text); white-space: nowrap; overflow: hidden; text-overflow: ellipsis;
}
.tag { position: absolute; top: .65rem; left: .65rem; background: var(--gold); color: #0A0A0A; font-size: .66rem; font-weight: 700; letter-spacing: .08em; text-transform: uppercase; padding: .22rem .6rem; border-radius: .25rem; }
.tag.dark { left: auto; right: .65rem; background: rgba(10,10,10,.8); color: var(--gold); border: 1px solid var(--gold); }
.pcard .body { padding: 1rem; display: flex; flex-direction: column; gap: .35rem; flex: 1; }
.price { font-family: 'Playfair Display', serif; font-size: 1.35rem; color: var(--gold); }
.meta { display: flex; flex-wrap: wrap; gap: .2rem .9rem; font-size: .78rem; color: var(--muted); }
.actions { display: flex; gap: .5rem; flex-wrap: wrap; margin-top: auto; padding-top: .6rem; }
.actions > * { flex: 1 1 auto; }
.empty { text-align: center; color: var(--muted); padding: 3rem 1rem; border: 1px dashed var(--line); border-radius: 1rem; }
.skeleton { aspect-ratio: 3/4; border-radius: 1rem; background: linear-gradient(100deg,#151515 30%,#202020 50%,#151515 70%) 0 0/200% 100%; animation: shine 1.2s linear infinite; }
@keyframes shine { to { background-position: -200% 0; } }

/* Detay */
.gallery .media { aspect-ratio: 4/3; border-radius: 1rem; border: 1px solid var(--line-soft); }
.thumbs { display: flex; gap: .5rem; overflow-x: auto; margin-top: .6rem; }
.thumbs button { flex: 0 0 72px; height: 56px; padding: 0; border: 2px solid transparent; border-radius: .5rem; overflow: hidden; background: none; }
.thumbs button.on { border-color: var(--gold); }
.thumbs img { width: 100%; height: 100%; object-fit: cover; }
.map { width: 100%; height: 280px; border: 1px solid var(--line); border-radius: .8rem; }

/* Lis admin / dashboard */
.row-item { padding: .9rem 0; border-bottom: 1px solid var(--line-soft); display: flex; gap: .8rem; flex-wrap: wrap; justify-content: space-between; align-items: center; }
.row-item:last-child { border-bottom: 0; }
.status { font-size: .7rem; font-weight: 700; text-transform: uppercase; letter-spacing: .08em; }
.status.en_attente { color: var(--gold); } .status.valide { color: var(--ok); } .status.rejte { color: var(--danger); }
.tabs-kp { display: flex; gap: .4rem; overflow-x: auto; margin-bottom: 1rem; }
.pay-number { font-family: 'Playfair Display', serif; font-size: 1.9rem; color: var(--gold); letter-spacing: .06em; }

/* Chat */
body.chat-body { overflow: hidden; }
.chat { display: flex; height: calc(100dvh - 65px); }
.chat-side { width: 100%; overflow-y: auto; background: var(--bg-2); border-right: 1px solid var(--line-soft); }
.chat-main { display: none; flex: 1; flex-direction: column; min-width: 0; }
.chat.open .chat-side { display: none; }
.chat.open .chat-main { display: flex; }
.conv { display: flex; gap: .7rem; width: 100%; text-align: left; background: none; border: 0; border-bottom: 1px solid var(--line-soft); color: var(--text); padding: .85rem 1rem; }
.conv.active { background: rgba(201,169,110,.12); }
.conv .txt { flex: 1; min-width: 0; }
.conv .txt div { white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
.avatar { width: 42px; height: 42px; flex: 0 0 42px; border-radius: 50%; display: grid; place-items: center; background: linear-gradient(135deg,var(--gold-2),#8c6d2f); color: #0A0A0A; font-weight: 700; }
.chat-head { display: flex; align-items: center; gap: .6rem; padding: .6rem .8rem; background: var(--bg-2); border-bottom: 1px solid var(--line); }
.chat-msgs { flex: 1; overflow-y: auto; padding: 1rem; display: flex; flex-direction: column; gap: .4rem; }
.bubble { max-width: 80%; padding: .5rem .8rem .3rem; border-radius: 1rem; white-space: pre-wrap; overflow-wrap: anywhere; font-size: .9rem; align-self: flex-start; background: var(--card); border: 1px solid var(--line-soft); }
.bubble.me { align-self: flex-end; background: var(--gold); color: #0A0A0A; border-color: var(--gold); }
.bubble time { display: block; font-size: .62rem; opacity: .7; text-align: right; }
.day { align-self: center; font-size: .68rem; color: var(--muted); border: 1px solid var(--line-soft); border-radius: 1rem; padding: .1rem .7rem; margin: .5rem 0; }
.quick { display: flex; gap: .4rem; overflow-x: auto; padding: .5rem .8rem 0; }
.quick button { flex: 0 0 auto; background: none; border: 1px solid var(--line); color: var(--muted); border-radius: 2rem; padding: .3rem .8rem; font-size: .75rem; }
.chat-form { display: flex; gap: .5rem; padding: .7rem .8rem calc(.7rem + env(safe-area-inset-bottom)); }
.chat-form .form-control { border-radius: 2rem; }
@media (min-width: 768px) {
  .chat-side { width: 340px; flex: 0 0 340px; }
  .chat.open .chat-side { display: block; }
  .chat-main { display: flex; }
  .chat-back { display: none !important; }
}

/* Mesaj sistèm */
.toast-kp { position: fixed; left: 1rem; right: 1rem; bottom: 84px; z-index: 2000; margin: auto; max-width: 440px; background: #1d1d1d; border: 1px solid var(--gold); border-radius: .8rem; padding: .8rem 1rem; box-shadow: 0 10px 30px rgba(0,0,0,.6); }
.toast-kp.err { border-color: var(--danger); }
footer { border-top: 1px solid var(--line); padding: 2.5rem 0 1.5rem; color: var(--muted); font-size: .85rem; }
@media (prefers-reduced-motion: reduce) { * { animation: none !important; transition: none !important; scroll-behavior: auto !important; } }
EOF

cat > public/js/main.js << 'EOF'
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
EOF

cat > public/index.html << 'EOF'
<!DOCTYPE html>
<html lang="ht" data-bs-theme="dark">
<head>
  <meta charset="UTF-8">
  <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
  <meta name="theme-color" content="#0A0A0A">
  <title>KAY PAM - Jwenn plis pase yon kay</title>
  <meta name="description" content="Kay pou lwe ak pou vann nan Gonaïves, Ayiti.">
  <link rel="icon" type="image/svg+xml" href="/favicon.svg">
  <link rel="manifest" href="/manifest.json">
  <link href="https://fonts.googleapis.com/css2?family=Playfair+Display:wght@500;600&family=Inter:wght@400;500;600&display=swap" rel="stylesheet">
  <link href="https://cdn.jsdelivr.net/npm/bootstrap@5.3.3/dist/css/bootstrap.min.css" rel="stylesheet">
  <link rel="stylesheet" href="/css/style.css">
</head>
<body>
<header id="nav"></header>
<main>
  <section class="hero"><div class="container">
    <p class="eyebrow">Imobilye lokal · Gonaïves, Ayiti</p>
    <h1>Jwenn plis pase<br>yon kay.</h1>
    <p class="muted mb-4" style="max-width:440px">Kay pou lwe oswa pou achte nan Gonaïves. Pale dirèk ak propriétè a, san entèmedyè.</p>
    <a class="btn-gold" href="annonces.html">Gade kay yo</a>
  </div></section>

  <div class="container">
    <form class="panel gold search-panel row g-2 mx-0" action="annonces.html">
      <div class="col-6 col-lg-3"><label for="type">Objektif</label><select class="form-select" name="type" id="type"><option value="">Tout</option><option value="Vann">Achte</option><option value="Lwe">Lwe</option></select></div>
      <div class="col-6 col-lg-3"><label for="categorie">Kalite</label><select class="form-select" name="categorie" id="categorie"><option value="">Tout</option><option>Kay</option><option>Apartman</option><option>Teren</option><option>Komèsyal</option><option>Depo</option></select></div>
      <div class="col-12 col-lg-4"><label for="katye">Zòn</label><select class="form-select" name="katye" id="katye"></select></div>
      <div class="col-12 col-lg-2 d-flex align-items-end"><button class="btn-gold w-100">Chache</button></div>
    </form>
  </div>

  <section class="section"><div class="container">
    <p class="eyebrow">Anons resan</p>
    <div class="d-flex justify-content-between align-items-end flex-wrap gap-2 mb-4">
      <h2 class="title mb-0">Dènye kay yo</h2><a class="text-gold" href="annonces.html">Gade tout anons yo</a>
    </div>
    <div class="row g-3" id="latest"></div>
  </div></section>

  <section class="container"><div class="panel gold row mx-0 text-center" id="stats">
    <div class="col-4"><div class="stat-num" data-stat="vann">-</div><div class="small-2 muted">Pou vann</div></div>
    <div class="col-4"><div class="stat-num" data-stat="lwe">-</div><div class="small-2 muted">Pou lwe</div></div>
    <div class="col-4"><div class="stat-num" data-stat="zones">-</div><div class="small-2 muted">Adrès diferan</div></div>
  </div></section>

  <section class="section"><div class="container">
    <p class="eyebrow">Kijan sa mache</p>
    <h2 class="title mb-4">Twa etap</h2>
    <div class="row g-3">
      <div class="col-md-4"><div class="panel h-100"><div class="step-num">1</div><h3 class="h5">Chache</h3><p class="muted mb-0">Filtre pa zòn, kalite ak pri. Gade foto, videyo ak pozisyon sou kat la.</p></div></div>
      <div class="col-md-4"><div class="panel h-100"><div class="step-num">2</div><h3 class="h5">Kontakte</h3><p class="muted mb-0">Ekri propriétè a nan chat la oswa sou WhatsApp.</p></div></div>
      <div class="col-md-4"><div class="panel h-100"><div class="step-num">3</div><h3 class="h5">Vizite anvan ou peye</h3><p class="muted mb-0">Toujou wè kay la ak dokiman yo anvan ou remèt nenpòt lajan.</p></div></div>
    </div>
  </div></section>

  <section class="container mb-5"><p class="eyebrow">Zòn popilè</p><div class="chips" id="chips"></div></section>
</main>
<footer id="foot"></footer>
<script src="/js/zones.js"></script>
<script src="/js/main.js"></script>
<script>
fillZones($('#katye'), 'Tout Gonaïves');
$('#chips').innerHTML = ['Gatro','Bretagne','Route Datte','K-Soley','Biennac','Parc Vincent','Raboto','Praville']
  .map(z => `<a href="annonces.html?katye=${encodeURIComponent(z)}">${esc(z)}</a>`).join('');
loadCards($('#latest'), '/api/annonces', 6, 'Poko gen anons. <a class="text-gold" href="publier.html">Pibliye premye a.</a>');
api('/api/stats').then(s => $$('[data-stat]').forEach(el => el.textContent = s[el.dataset.stat])).catch(() => {});
</script>
</body>
</html>
EOF

cat > public/annonces.html << 'EOF'
<!DOCTYPE html>
<html lang="ht" data-bs-theme="dark">
<head>
  <meta charset="UTF-8">
  <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
  <meta name="theme-color" content="#0A0A0A">
  <title>Kay yo - KAY PAM</title>
  <link rel="icon" type="image/svg+xml" href="/favicon.svg">
  <link rel="manifest" href="/manifest.json">
  <link href="https://fonts.googleapis.com/css2?family=Playfair+Display:wght@500;600&family=Inter:wght@400;500;600&display=swap" rel="stylesheet">
  <link href="https://cdn.jsdelivr.net/npm/bootstrap@5.3.3/dist/css/bootstrap.min.css" rel="stylesheet">
  <link rel="stylesheet" href="/css/style.css">
</head>
<body>
<header id="nav"></header>
<main class="page"><div class="container">
  <p class="eyebrow">Katalòg</p>
  <h1 class="title">Kay nan Gonaïves</h1>
  <form class="panel row g-2 mx-0 mb-3" id="filters">
    <div class="col-12"><input class="form-control" type="search" name="q" placeholder="Chache: tit, zòn, deskripsyon" aria-label="Chache"></div>
    <div class="col-6 col-lg-2"><select class="form-select" name="type" aria-label="Tip"><option value="">Vann ak Lwe</option><option>Vann</option><option>Lwe</option></select></div>
    <div class="col-6 col-lg-2"><select class="form-select" name="categorie" aria-label="Kategori"><option value="">Tout kalite</option><option>Kay</option><option>Apartman</option><option>Teren</option><option>Komèsyal</option><option>Depo</option></select></div>
    <div class="col-12 col-lg-3"><select class="form-select" name="katye" aria-label="Zòn"></select></div>
    <div class="col-6 col-lg-1"><input class="form-control" type="number" name="prixMin" min="0" placeholder="Min" aria-label="Pri minimòm"></div>
    <div class="col-6 col-lg-2"><input class="form-control" type="number" name="prixMax" min="0" placeholder="Pri maks" aria-label="Pri maksimòm"></div>
    <div class="col-12 col-lg-2"><select class="form-select" name="tri" aria-label="Lòd"><option value="">Pi resan</option><option value="pri-asc">Pri: ba an wo</option><option value="pri-desc">Pri: wo an ba</option></select></div>
  </form>
  <p class="muted small-2" id="count" aria-live="polite"></p>
  <div class="row g-3" id="grid"></div>
</div></main>
<footer id="foot"></footer>
<script src="/js/zones.js"></script>
<script src="/js/main.js"></script>
<script>
const form = $('#filters');
fillZones(form.katye, 'Tout zòn yo');
new URLSearchParams(location.search).forEach((v, k) => { if (form.elements[k]) form.elements[k].value = v; });
let timer, seq = 0;
async function apply() {
  const params = new URLSearchParams([...new FormData(form)].filter(([, v]) => v));
  history.replaceState(null, '', params.toString() ? '?' + params : location.pathname);
  const mine = ++seq;
  const tmp = document.createElement('div');
  const list = await loadCards(tmp, '/api/annonces?' + params, 100, 'Pa gen kay ki koresponn ak rechèch ou a.');
  if (mine !== seq) return; // yon rechèch pi resan ap kouri
  $('#grid').innerHTML = tmp.innerHTML;
  $('#count').textContent = list.length + ' anons';
}
form.addEventListener('input', () => { clearTimeout(timer); timer = setTimeout(apply, 300); });
form.addEventListener('submit', e => { e.preventDefault(); apply(); });
apply();
</script>
</body>
</html>
EOF

cat > public/annonce.html << 'EOF'
<!DOCTYPE html>
<html lang="ht" data-bs-theme="dark">
<head>
  <meta charset="UTF-8">
  <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
  <meta name="theme-color" content="#0A0A0A">
  <title>Detay kay la - KAY PAM</title>
  <link rel="icon" type="image/svg+xml" href="/favicon.svg">
  <link rel="manifest" href="/manifest.json">
  <link href="https://fonts.googleapis.com/css2?family=Playfair+Display:wght@500;600&family=Inter:wght@400;500;600&display=swap" rel="stylesheet">
  <link href="https://cdn.jsdelivr.net/npm/bootstrap@5.3.3/dist/css/bootstrap.min.css" rel="stylesheet">
  <link rel="stylesheet" href="/css/style.css">
</head>
<body>
<header id="nav"></header>
<main class="page"><div class="container"><a class="muted small-2" href="annonces.html">Retounen nan lis la</a><div id="detail" class="mt-3"><div class="skeleton" style="aspect-ratio:4/3;max-width:640px"></div></div></div></main>
<footer id="foot"></footer>
<script src="/js/main.js"></script>
<script>
async function show() {
  const box = $('#detail');
  let a;
  try { a = await api('/api/annonces/' + encodeURIComponent(new URLSearchParams(location.search).get('id') || 0)); }
  catch (e) { box.innerHTML = `<div class="empty">${esc(e.message)}</div>`; return; }
  document.title = a.titre + ' - KAY PAM';
  const user = getUser();
  const mine = user && user.id === a.user_id;
  const photos = a.photos || [];
  box.innerHTML = `<div class="row g-4">
    <div class="col-lg-7 gallery">
      ${photos.length ? `<div class="media"><img id="big" src="${esc(photos[0])}" alt="${esc(a.titre)}">${a.stamped ? '' : watermark(a)}</div>` : '<div class="empty">Pa gen foto pou anons sa a.</div>'}
      ${photos.length > 1 ? `<div class="thumbs">${photos.map((p, i) => `<button type="button" class="${i ? '' : 'on'}" data-src="${esc(p)}" aria-label="Foto ${i + 1}"><img src="${esc(p)}" alt=""></button>`).join('')}</div>` : ''}
      ${a.video_url ? `<p class="eyebrow mt-4">Videyo</p><div class="media rounded-4"><video src="${esc(a.video_url)}" controls playsinline preload="metadata" controlslist="nodownload nofullscreen"></video>${watermark(a)}</div>` : ''}
    </div>
    <div class="col-lg-5">
      <p class="eyebrow">${a.type === 'Lwe' ? 'Pou lwe' : 'Pou vann'}${a.vip ? ' · VIP' : ''}${a.active ? '' : ' · Pa disponib'}</p>
      <h1 class="title">${esc(a.titre)}</h1>
      <div class="price mb-2">${prixText(a)}</div>
      ${metaHTML(a)}
      <p class="mt-3" style="white-space:pre-line">${esc(a.description)}</p>
      <div class="panel gold mb-3">
        <p class="eyebrow mb-1">Propriétè</p>
        <p class="mb-1"><strong>${esc(a.proprietaire_nom)}</strong></p>
        <p class="muted mb-2">${esc(a.adresse)}</p>
        ${mine ? '<p class="muted mb-0">Se anons pa ou.</p>' : `<div class="actions">
          <button class="btn-gold" id="chatBtn">Ekri nan chat</button>
          <a class="btn-line" target="_blank" rel="noopener" href="${esc(waLink(a.proprietaire_tel, contactMsg(a)))}">WhatsApp</a>
          <a class="btn-line" href="tel:${esc(a.proprietaire_tel)}">Rele</a></div>`}
      </div>
      <button class="btn-line btn-sm-kp mb-3" id="share">Pataje anons la</button>
      ${mapHTML(a.latitude, a.longitude)}
    </div>
  </div>`;
  $$('.thumbs button').forEach(b => b.addEventListener('click', () => {
    $('#big').src = b.dataset.src;
    $$('.thumbs button').forEach(x => x.classList.toggle('on', x === b));
  }));
  const chat = $('#chatBtn');
  if (chat) chat.addEventListener('click', () => run(chat, async () => {
    if (!getUser()) { location.href = 'login.html?next=' + encodeURIComponent('annonce.html?id=' + a.id); return; }
    const c = await api('/api/conversations', 'POST', { annonce_id: a.id });
    location.href = 'chat.html?c=' + c.id;
  }));
  $('#share').addEventListener('click', async () => {
    if (navigator.share) return navigator.share({ title: a.titre, url: location.href }).catch(() => {});
    try { await navigator.clipboard.writeText(location.href); toast('Lyen an kopye.'); } catch (e) { toast(location.href); }
  });
}
show();
</script>
</body>
</html>
EOF

cat > public/publier.html << 'EOF'
<!DOCTYPE html>
<html lang="ht" data-bs-theme="dark">
<head>
  <meta charset="UTF-8">
  <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
  <meta name="theme-color" content="#0A0A0A">
  <title>Pibliye yon kay - KAY PAM</title>
  <link rel="icon" type="image/svg+xml" href="/favicon.svg">
  <link rel="manifest" href="/manifest.json">
  <link href="https://fonts.googleapis.com/css2?family=Playfair+Display:wght@500;600&family=Inter:wght@400;500;600&display=swap" rel="stylesheet">
  <link href="https://cdn.jsdelivr.net/npm/bootstrap@5.3.3/dist/css/bootstrap.min.css" rel="stylesheet">
  <link rel="stylesheet" href="/css/style.css">
</head>
<body>
<header id="nav"></header>
<main class="page"><div class="container" style="max-width:820px">
  <p class="eyebrow">Pibliye</p>
  <h1 class="title">Mete kay ou a sou KAY PAM</h1>
  <div id="gate"></div>
  <form id="form" class="panel row g-3 mx-0 d-none" novalidate>
    <div class="col-md-8"><label for="titre">Tit anons *</label><input class="form-control" id="titre" name="titre" maxlength="200" required></div>
    <div class="col-md-4"><label for="type">Tip *</label><select class="form-select" id="type" name="type" required><option value="">Chwazi</option><option>Vann</option><option>Lwe</option></select></div>
    <div class="col-md-4"><label for="categorie">Kategori *</label><select class="form-select" id="categorie" name="categorie" required><option value="">Chwazi</option><option>Kay</option><option>Apartman</option><option>Teren</option><option>Komèsyal</option><option>Depo</option></select></div>
    <div class="col-md-8"><label for="prix">Pri an GDES * (pa mwa si se lwe)</label><input class="form-control" id="prix" type="number" name="prix" min="1" inputmode="numeric" required></div>
    <div class="col-4"><label for="chambres">Chanm</label><input class="form-control" id="chambres" type="number" name="chambres" min="0" inputmode="numeric"></div>
    <div class="col-4"><label for="sdb">Sdb</label><input class="form-control" id="sdb" type="number" name="sdb" min="0" inputmode="numeric"></div>
    <div class="col-4"><label for="surface">Pye kare</label><input class="form-control" id="surface" type="number" name="surface" min="0" inputmode="numeric"></div>
    <div class="col-md-5"><label for="zone">Zòn *</label><select class="form-select" id="zone" required></select></div>
    <div class="col-md-7"><label for="rue">Ri oswa repè</label><input class="form-control" id="rue" maxlength="120" placeholder="Eg: dèyè legliz la"></div>
    <div class="col-12"><label for="description">Deskripsyon</label><textarea class="form-control" id="description" name="description" rows="4" maxlength="4000"></textarea></div>
    <div class="col-12"><label>Pozisyon GPS</label>
      <button type="button" class="btn-line" id="gps">Pran pozisyon mwen</button>
      <span class="small-2 muted d-block mt-1" id="gpsStatus">Fè sa lè ou devan kay la.</span>
      <div id="preview" class="mt-2"></div>
      <input type="hidden" name="latitude"><input type="hidden" name="longitude">
    </div>
    <div class="col-12"><label for="photos">Foto (5 maksimòm)</label><input class="form-control" id="photos" type="file" accept="image/*" multiple>
      <span class="small-2 muted">Non ou ak zòn nan ap ekri sou chak foto.</span><div class="thumbs" id="thumbs"></div></div>
    <div class="col-12"><label for="video">Videyo (1, 30 Mo maksimòm)</label><input class="form-control" id="video" type="file" accept="video/mp4,video/webm,video/quicktime,video/3gpp"></div>
    <div class="col-12"><button class="btn-gold w-100" id="submit">Pibliye anons la</button></div>
  </form>
</div></main>
<footer id="foot"></footer>
<script src="/js/zones.js"></script>
<script src="/js/main.js"></script>
<script>
const form = $('#form');
let photos = [];

async function start() {
  const gate = $('#gate');
  if (!getUser()) {
    gate.innerHTML = '<div class="panel"><p>Ou bezwen yon kont propriétè pou pibliye.</p><a class="btn-gold" href="register.html?role=proprietaire">Kreye kont</a> <a class="btn-line" href="login.html?next=publier.html">Konekte</a></div>';
    return;
  }
  const user = await api('/api/auth/me');
  setAuth(user);
  if (user.role === 'locataire') {
    gate.innerHTML = '<div class="panel"><p>Kont ou se yon kont lokatè. Pase sou kont propriétè pou pibliye (premye mwa apre enskripsyon an gratis, apre 1000 GDES/mwa).</p><button class="btn-gold" id="upgrade">Vin propriétè</button></div>';
    $('#upgrade').addEventListener('click', e => run(e.target, async () => { setAuth(await api('/api/auth/devenir-proprietaire', 'POST')); location.reload(); }));
    return;
  }
  if (user.role !== 'admin' && !(new Date(user.subscription_expires_at) > new Date())) {
    gate.innerHTML = '<div class="panel gold"><p>Abònman ou ekspire.</p><a class="btn-gold" href="paiement.html">Renouvle</a></div>';
    return;
  }
  form.classList.remove('d-none');
}
start().catch(e => toast(e.message, true));
fillZones($('#zone'), 'Chwazi zòn nan');

$('#gps').addEventListener('click', () => {
  const status = $('#gpsStatus');
  if (!navigator.geolocation) { status.textContent = 'Telefòn sa a pa sipòte GPS.'; return; }
  status.textContent = 'Ap chèche pozisyon...';
  navigator.geolocation.getCurrentPosition(p => {
    const { latitude, longitude, accuracy } = p.coords;
    form.latitude.value = latitude;
    form.longitude.value = longitude;
    status.textContent = `Pozisyon jwenn (presizyon anviwon ${Math.round(accuracy)} m)`;
    $('#preview').innerHTML = mapHTML(latitude, longitude);
  }, () => { status.textContent = 'Pa ka jwenn pozisyon an. Aktive lokalizasyon an epi eseye ankò.'; }, { enableHighAccuracy: true, timeout: 20000 });
});

const loadImage = file => new Promise((resolve, reject) => {
  const url = URL.createObjectURL(file);
  const img = new Image();
  img.onload = () => { URL.revokeObjectURL(url); resolve(img); };
  img.onerror = () => { URL.revokeObjectURL(url); reject(new Error('Foto sa a pa ka li: ' + file.name)); };
  img.src = url;
});

// Redwi foto a epi ekri filigran an andedan li (piksèl yo)
async function stamp(file, label) {
  const img = await loadImage(file);
  const scale = Math.min(1, 1600 / Math.max(img.width, img.height));
  const canvas = document.createElement('canvas');
  canvas.width = Math.round(img.width * scale);
  canvas.height = Math.round(img.height * scale);
  const g = canvas.getContext('2d');
  const W = canvas.width, H = canvas.height;
  g.drawImage(img, 0, 0, W, H);
  let size = Math.max(14, Math.round(W * 0.028));
  g.font = `600 ${size}px sans-serif`;
  while (size > 9 && g.measureText(label).width > W * 0.9) g.font = `600 ${--size}px sans-serif`;
  const width = g.measureText(label).width;
  g.fillStyle = 'rgba(10,10,10,.7)';
  g.fillRect(W - width - size * 2, H - size * 2.6, width + size * 1.4, size * 1.9);
  g.fillStyle = '#E0C58F';
  g.textBaseline = 'middle';
  g.fillText(label, W - width - size * 1.3, H - size * 1.65);
  g.save();
  g.translate(W / 2, H / 2);
  g.rotate(-Math.PI / 8);
  g.textAlign = 'center';
  g.font = `600 ${Math.round(W * 0.06)}px serif`;
  g.fillStyle = 'rgba(255,255,255,.2)';
  g.fillText('KAY PAM', 0, 0);
  g.restore();
  return new Promise(resolve => canvas.toBlob(resolve, 'image/jpeg', 0.82));
}

$('#photos').addEventListener('change', e => {
  photos = Array.from(e.target.files);
  if (photos.length > 5) { photos = photos.slice(0, 5); toast('Se 5 premye foto yo sèlman ki kenbe.', true); }
  $$('#thumbs img').forEach(i => URL.revokeObjectURL(i.src));
  $('#thumbs').innerHTML = photos.map(f => `<button type="button"><img src="${URL.createObjectURL(f)}" alt=""></button>`).join('');
});

form.addEventListener('submit', e => {
  e.preventDefault();
  const zone = $('#zone').value;
  if (!form.checkValidity() || !zone) { form.classList.add('was-validated'); toast('Ranpli tout chan ki gen * yo.', true); return; }
  const video = $('#video').files[0];
  if (video && video.size > 30 * 1024 * 1024) { toast('Videyo a depase 30 Mo.', true); return; }
  const button = $('#submit');
  run(button, async () => {
    button.textContent = 'Ap prepare foto yo...';
    try {
      const data = new FormData(form);
      const rue = $('#rue').value.trim();
      const adresse = [rue, zone, 'Gonaïves'].filter(Boolean).join(', ');
      data.set('adresse', adresse);
      data.set('stamped', '1'); // filigran an deja andedan foto yo
      const label = `KAY PAM · ${getUser().nom} · ${zone}, Gonaïves`;
      for (const [i, file] of photos.entries()) data.append('photos', await stamp(file, label), `foto${i + 1}.jpg`);
      if (video) data.append('video', video);
      button.textContent = 'Ap voye...';
      const created = await api('/api/annonces', 'POST', data);
      location.href = 'annonce.html?id=' + created.id;
    } finally { button.textContent = 'Pibliye anons la'; }
  });
});
</script>
</body>
</html>
EOF

cat > public/chat.html << 'EOF'
<!DOCTYPE html>
<html lang="ht" data-bs-theme="dark">
<head>
  <meta charset="UTF-8">
  <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
  <meta name="theme-color" content="#0A0A0A">
  <title>Chat - KAY PAM</title>
  <link rel="icon" type="image/svg+xml" href="/favicon.svg">
  <link rel="manifest" href="/manifest.json">
  <link href="https://fonts.googleapis.com/css2?family=Playfair+Display:wght@500;600&family=Inter:wght@400;500;600&display=swap" rel="stylesheet">
  <link href="https://cdn.jsdelivr.net/npm/bootstrap@5.3.3/dist/css/bootstrap.min.css" rel="stylesheet">
  <link rel="stylesheet" href="/css/style.css">
</head>
<body class="chat-body" data-notabs="1">
<header id="nav"></header>
<main class="chat" id="chat">
  <aside class="chat-side" id="list"><p class="muted p-3">Ap chaje...</p></aside>
  <section class="chat-main">
    <div class="chat-head d-none" id="head">
      <button class="btn-line btn-sm-kp chat-back" id="back">Retounen</button>
      <div class="flex-grow-1" style="min-width:0"><div class="fw-semibold text-truncate" id="name"></div><a class="small-2 text-gold d-block text-truncate" id="ann"></a></div>
      <a class="btn-line btn-sm-kp" id="wa" target="_blank" rel="noopener">WhatsApp</a>
    </div>
    <div class="chat-msgs" id="msgs"><p class="muted m-auto text-center">Chwazi yon konvèsasyon.</p></div>
    <div class="d-none" id="composer">
      <div class="quick">
        <button type="button">Bonjou, èske kay la toujou disponib?</button>
        <button type="button">Ki lè mwen ka vizite l?</button>
        <button type="button">Èske pri a negosyab?</button>
      </div>
      <form class="chat-form" id="send">
        <input class="form-control" id="input" maxlength="2000" placeholder="Ekri yon mesaj" autocomplete="off" aria-label="Mesaj">
        <button class="btn-gold">Voye</button>
      </form>
    </div>
  </section>
</main>
<script src="/js/main.js"></script>
<script>
const me = getUser();
let conversations = [], active = null, source = null;

const initials = n => String(n || '?').trim().split(/\s+/).slice(0, 2).map(w => w[0]).join('').toUpperCase();
const hour = d => new Date(d).toLocaleTimeString('fr-FR', { hour: '2-digit', minute: '2-digit' });

async function loadList() {
  conversations = await api('/api/conversations');
  const list = $('#list');
  list.innerHTML = conversations.length ? conversations.map(c => `
    <button class="conv ${c.id === active ? 'active' : ''}" data-id="${c.id}">
      <span class="avatar">${esc(initials(c.other_nom))}</span>
      <span class="txt"><div class="fw-semibold">${esc(c.other_nom)}</div><div class="small-2 text-gold">${esc(c.annonce_titre)}</div><div class="small-2 muted">${esc(c.last_message || 'Poko gen mesaj')}</div></span>
      ${c.unread && c.id !== active ? `<span class="badge-count align-self-center">${c.unread}</span>` : ''}
    </button>`).join('') : '<p class="muted p-3">Poko gen konvèsasyon. Louvri yon anons epi peze "Ekri nan chat".</p>';
  $$('.conv', list).forEach(b => b.addEventListener('click', () => open(Number(b.dataset.id))));
}

async function loadMessages() {
  if (!active) return;
  const id = active;
  const list = await api(`/api/conversations/${id}/messages`);
  if (id !== active) return;
  let day = '';
  const box = $('#msgs');
  box.innerHTML = list.length ? list.map(m => {
    const d = dateFr(m.created_at);
    const sep = d !== day ? `<div class="day">${day = d}</div>` : '';
    const mine = m.sender_id === me.id;
    return `${sep}<div class="bubble ${mine ? 'me' : ''}">${esc(m.contenu)}<time>${hour(m.created_at)}${mine ? (m.read_at ? ' · Li' : ' · Voye') : ''}</time></div>`;
  }).join('') : '<p class="muted m-auto">Ekri premye mesaj la.</p>';
  box.scrollTop = box.scrollHeight;
}

async function open(id) {
  const c = conversations.find(x => x.id === id);
  if (!c) return;
  active = id;
  history.replaceState(null, '', '?c=' + id);
  $('#chat').classList.add('open');
  $('#head').classList.remove('d-none');
  $('#composer').classList.remove('d-none');
  $('#name').textContent = c.other_nom;
  $('#ann').textContent = c.annonce_titre;
  $('#ann').href = 'annonce.html?id=' + c.annonce_id;
  $('#wa').href = waLink(c.other_tel, `Bonjou, se konsènan "${c.annonce_titre}" sou KAY PAM.`);
  await loadMessages();
  await loadList();
}

async function refresh() { await loadMessages(); await loadList(); }

async function connect() {
  if (source) source.close();
  try {
    const { ticket } = await api('/api/chat/ticket', 'POST');
    source = new EventSource('/api/chat/stream?ticket=' + encodeURIComponent(ticket));
    source.onopen = () => refresh().catch(() => {});
    source.onmessage = e => {
      const data = JSON.parse(e.data);
      const job = data.conversation_id === active && !document.hidden ? refresh() : loadList();
      job.catch(() => {});
    };
    source.onerror = () => { source.close(); setTimeout(connect, 4000); };
  } catch (e) { setTimeout(connect, 4000); }
}

async function send(text) {
  if (!text || !active) return;
  await api(`/api/conversations/${active}/messages`, 'POST', { contenu: text });
  await refresh();
}
$('#send').addEventListener('submit', e => {
  e.preventDefault();
  const input = $('#input');
  const text = input.value.trim();
  run(e.submitter, async () => { await send(text); input.value = ''; });
});
$$('.quick button').forEach(b => b.addEventListener('click', () => { $('#input').value = b.textContent; $('#input').focus(); }));
$('#back').addEventListener('click', () => { active = null; $('#chat').classList.remove('open'); history.replaceState(null, '', location.pathname); loadList(); });
document.addEventListener('visibilitychange', () => { if (!document.hidden) refresh().catch(() => {}); });

if (!me) location.href = 'login.html?next=chat.html';
else loadList().then(() => {
  const wanted = Number(new URLSearchParams(location.search).get('c'));
  if (wanted) return open(wanted);
}).then(connect).catch(e => toast(e.message, true));
</script>
</body>
</html>
EOF

cat > public/paiement.html << 'EOF'
<!DOCTYPE html>
<html lang="ht" data-bs-theme="dark">
<head>
  <meta charset="UTF-8">
  <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
  <meta name="theme-color" content="#0A0A0A">
  <title>Peyman - KAY PAM</title>
  <link rel="icon" type="image/svg+xml" href="/favicon.svg">
  <link rel="manifest" href="/manifest.json">
  <link href="https://fonts.googleapis.com/css2?family=Playfair+Display:wght@500;600&family=Inter:wght@400;500;600&display=swap" rel="stylesheet">
  <link href="https://cdn.jsdelivr.net/npm/bootstrap@5.3.3/dist/css/bootstrap.min.css" rel="stylesheet">
  <link rel="stylesheet" href="/css/style.css">
</head>
<body>
<header id="nav"></header>
<main class="page"><div class="container" style="max-width:900px">
  <p class="eyebrow">Peyman manyèl</p>
  <h1 class="title">Abònman propriétè</h1>
  <p class="muted">Premye mwa a gratis. Apre sa, 1000 GDES pa mwa pou propriétè yo. Lokatè ak achtè yo pa peye anyen.</p>
  <div class="row g-3 mb-3"><div class="col-md-6"><div class="panel gold h-100"><p class="eyebrow">Natcash</p><div class="pay-number">32924776</div>
      <button class="btn-line btn-sm-kp" type="button" data-copy="32924776">Kopye nimewo a</button></div></div><div class="col-md-6"><div class="panel gold h-100"><p class="eyebrow">Moncash</p><div class="pay-number">32924776</div>
      <button class="btn-line btn-sm-kp" type="button" data-copy="32924776">Kopye nimewo a</button></div></div></div>
  <ol class="panel ps-5"><li>Voye kantite lajan an sou youn nan nimewo yo.</li><li>Kenbe resi a: li gen yon nimewo tranzaksyon.</li><li>Antre nimewo tranzaksyon an anba a.</li><li>Admin an verifye l, epi abònman ou pwolonje.</li></ol>
  <div id="gate"></div>
  <form class="panel row g-3 mx-0 d-none" id="form">
    <div class="col-md-4"><label for="methode">Metòd</label><select class="form-select" id="methode" name="methode"><option>Natcash</option><option>Moncash</option></select></div>
    <div class="col-md-4"><label for="mois">Konbyen mwa</label><select class="form-select" id="mois" name="mois"><option value="1">1 mwa - 1 000 GDES</option><option value="3">3 mwa - 3 000 GDES</option><option value="6">6 mwa - 6 000 GDES</option><option value="12">12 mwa - 12 000 GDES</option></select></div>
    <div class="col-md-4"><label for="reference">Nimewo tranzaksyon</label><input class="form-control" id="reference" name="reference" minlength="5" maxlength="60" required></div>
    <div class="col-12"><button class="btn-gold">Voye pou verifikasyon</button></div>
  </form>
  <div class="panel mt-3 d-none" id="history"><p class="eyebrow">Peyman ou yo</p><div id="rows"></div></div>
</div></main>
<footer id="foot"></footer>
<script src="/js/main.js"></script>
<script>
$$('[data-copy]').forEach(b => b.addEventListener('click', async () => {
  try { await navigator.clipboard.writeText(b.dataset.copy); toast('Nimewo a kopye.'); } catch (e) { toast(b.dataset.copy); }
}));
const LABEL = { en_attente: 'Ap tann', valide: 'Valide', rejte: 'Rejte' };
async function history_() {
  const list = await api('/api/paiements');
  $('#history').classList.toggle('d-none', !list.length);
  $('#rows').innerHTML = list.map(p => `<div class="row-item"><div>${esc(p.methode)} · ${gdes(p.montant)} · ${p.mois} mwa<div class="small-2 muted">${esc(p.reference)} · ${dateFr(p.created_at)}</div></div><span class="status ${esc(p.statut)}">${LABEL[p.statut] || esc(p.statut)}</span></div>`).join('');
}
async function start() {
  if (!getUser()) { $('#gate').innerHTML = '<a class="btn-gold" href="login.html?next=paiement.html">Konekte pou deklare yon peyman</a>'; return; }
  const user = await api('/api/auth/me');
  if (user.role !== 'proprietaire') { $('#gate').innerHTML = '<p class="muted">Se sèlman kont propriétè yo ki peye abònman.</p>'; return; }
  $('#form').classList.remove('d-none');
  await history_();
}
$('#form').addEventListener('submit', e => {
  e.preventDefault();
  const form = e.target;
  run(e.submitter, async () => {
    await api('/api/paiements', 'POST', Object.fromEntries(new FormData(form)));
    form.reset();
    toast('Peyman an anrejistre. N ap verifye l.');
    await history_();
  });
});
start().catch(e => toast(e.message, true));
</script>
</body>
</html>
EOF

cat > public/dashboard.html << 'EOF'
<!DOCTYPE html>
<html lang="ht" data-bs-theme="dark">
<head>
  <meta charset="UTF-8">
  <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
  <meta name="theme-color" content="#0A0A0A">
  <title>Kont mwen - KAY PAM</title>
  <link rel="icon" type="image/svg+xml" href="/favicon.svg">
  <link rel="manifest" href="/manifest.json">
  <link href="https://fonts.googleapis.com/css2?family=Playfair+Display:wght@500;600&family=Inter:wght@400;500;600&display=swap" rel="stylesheet">
  <link href="https://cdn.jsdelivr.net/npm/bootstrap@5.3.3/dist/css/bootstrap.min.css" rel="stylesheet">
  <link rel="stylesheet" href="/css/style.css">
</head>
<body>
<header id="nav"></header>
<main class="page"><div class="container">
  <p class="eyebrow">Kont mwen</p>
  <h1 class="title" id="hello">Bonjou</h1>
  <div id="sub" class="mb-3"></div>
  <div class="d-flex flex-wrap gap-2 mb-4"><a class="btn-gold" href="publier.html">Pibliye yon kay</a><a class="btn-line" href="chat.html">Mesaj yo</a><a class="btn-line" href="paiement.html">Peyman</a><button class="btn-line btn-danger-line" data-logout>Dekonekte</button></div>
  <h2 class="h4 mb-3">Anons mwen yo</h2>
  <div class="panel" id="mine"></div>
</div></main>
<footer id="foot"></footer>
<script src="/js/main.js"></script>
<script>
async function load() {
  if (!getUser()) { location.href = 'login.html?next=dashboard.html'; return; }
  const user = await api('/api/auth/me');
  setAuth(user);
  $('#hello').textContent = 'Bonjou, ' + user.nom;
  if (user.role === 'proprietaire') {
    const ok = new Date(user.subscription_expires_at) > new Date();
    $('#sub').innerHTML = `<div class="panel gold"><strong class="${ok ? 'text-gold' : ''}">${ok ? 'Abònman aktif' : 'Abònman ekspire'}</strong><div class="small-2 muted">Dat ekspirasyon: ${dateFr(user.subscription_expires_at)}</div></div>`;
  }
  const list = await api('/api/mes-annonces');
  $('#mine').innerHTML = list.length ? list.map(a => `<div class="row-item">
    <div style="flex:1 1 220px"><a href="annonce.html?id=${a.id}"><strong>${esc(a.titre)}</strong></a>
      <div class="small-2 muted">${prixText(a)} · ${esc(a.adresse)} · ${a.active ? 'Vizib' : 'Kache'}</div></div>
    <div class="d-flex gap-2"><button class="btn-line btn-sm-kp" data-toggle="${a.id}">${a.active ? 'Kache' : 'Remete'}</button>
    <button class="btn-line btn-danger-line btn-sm-kp" data-del="${a.id}">Efase</button></div></div>`).join('') : '<p class="muted mb-0">Ou poko gen anons.</p>';
  $$('[data-toggle]').forEach(b => b.addEventListener('click', () => run(b, async () => { await api(`/api/annonces/${b.dataset.toggle}/active`, 'PATCH'); await load(); })));
  $$('[data-del]').forEach(b => b.addEventListener('click', () => {
    if (confirm('Efase anons sa a nèt?')) run(b, async () => { await api('/api/annonces/' + b.dataset.del, 'DELETE'); await load(); });
  }));
}
load().catch(e => toast(e.message, true));
</script>
</body>
</html>
EOF

cat > public/admin.html << 'EOF'
<!DOCTYPE html>
<html lang="ht" data-bs-theme="dark">
<head>
  <meta charset="UTF-8">
  <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
  <meta name="theme-color" content="#0A0A0A">
  <title>Admin - KAY PAM</title>
  <meta name="robots" content="noindex, nofollow">
  <link rel="icon" type="image/svg+xml" href="/favicon.svg">
  <link rel="manifest" href="/manifest.json">
  <link href="https://fonts.googleapis.com/css2?family=Playfair+Display:wght@500;600&family=Inter:wght@400;500;600&display=swap" rel="stylesheet">
  <link href="https://cdn.jsdelivr.net/npm/bootstrap@5.3.3/dist/css/bootstrap.min.css" rel="stylesheet">
  <link rel="stylesheet" href="/css/style.css">
</head>
<body data-notabs="1">
<main class="page"><div class="container" style="max-width:960px">
  <form class="panel gold mx-auto d-none" id="gate" style="max-width:420px">
    <p class="eyebrow">Aksè prive</p><h1 class="h3 mb-3">Panel admin</h1>
    <label for="email">Imèl</label><input class="form-control mb-3" id="email" name="email" type="email" autocomplete="username" required>
    <label for="password">Modpas</label><input class="form-control mb-3" id="password" name="password" type="password" autocomplete="current-password" required>
    <button class="btn-gold w-100">Antre</button>
  </form>
  <div class="d-none" id="panel">
    <div class="d-flex justify-content-between align-items-center mb-3"><h1 class="title mb-0">Jesyon</h1><button class="btn-line btn-danger-line btn-sm-kp" data-logout>Dekonekte</button></div>
    <div class="tabs-kp"><button class="btn-gold btn-sm-kp" data-view="paiements">Peyman</button><button class="btn-line btn-sm-kp" data-view="annonces">Anons</button><button class="btn-line btn-sm-kp" data-view="users">Itilizatè</button></div>
    <input class="form-control mb-3" id="filter" type="search" placeholder="Filtre lis la" aria-label="Filtre">
    <div class="panel" id="rows"></div>
  </div>
</div></main>
<script src="/js/main.js"></script>
<script>
let view = 'paiements';
const LABEL = { en_attente: 'Ap tann', valide: 'Valide', rejte: 'Rejte' };
const btn = (action, id, label, danger) => `<button class="btn-line btn-sm-kp ${danger ? 'btn-danger-line' : ''}" data-action="${action}" data-id="${id}">${label}</button>`;
const RENDER = {
  paiements: p => `<div><strong>${esc(p.nom)}</strong> · ${gdes(p.montant)} (${p.mois} mwa)<div class="small-2 muted">${esc(p.methode)} · ${esc(p.reference)} · ${esc(p.telephone)} · ${dateFr(p.created_at)}</div></div>
    <div class="d-flex gap-2 align-items-center">${p.statut === 'en_attente' ? btn('valide', p.id, 'Valide') + btn('rejte', p.id, 'Rejte', true) : `<span class="status ${esc(p.statut)}">${LABEL[p.statut]}</span>`}</div>`,
  annonces: a => `<div style="flex:1 1 220px"><a href="annonce.html?id=${a.id}"><strong>${esc(a.titre)}</strong></a>${a.vip ? ' <span class="text-gold small-2">VIP</span>' : ''}<div class="small-2 muted">${prixText(a)} · ${esc(a.adresse)} · ${esc(a.proprietaire_nom)} (${esc(a.proprietaire_tel)}) · ${a.active ? 'Vizib' : 'Kache'}</div></div>
    <div class="d-flex gap-2">${btn('vip', a.id, a.vip ? 'Retire VIP' : 'Mete VIP')}${btn('active', a.id, a.active ? 'Kache' : 'Remete')}${btn('delete', a.id, 'Efase', true)}</div>`,
  users: u => `<div><strong>${esc(u.nom)}</strong> <span class="small-2 text-gold">${esc(u.role)}</span><div class="small-2 muted">${esc(u.email)} · ${esc(u.telephone)} · Ekspire: ${dateFr(u.subscription_expires_at)}</div></div>
    ${u.role === 'proprietaire' ? btn('month', u.id, '+1 mwa') : ''}`
};
const ACTIONS = {
  valide: id => api('/api/admin/paiements/' + id, 'PATCH', { statut: 'valide' }),
  rejte: id => api('/api/admin/paiements/' + id, 'PATCH', { statut: 'rejte' }),
  vip: id => api(`/api/admin/annonces/${id}/vip`, 'PATCH'),
  active: id => api(`/api/annonces/${id}/active`, 'PATCH'),
  delete: id => api('/api/annonces/' + id, 'DELETE'),
  month: id => api(`/api/admin/users/${id}/abonnement`, 'PATCH', { mois: 1 })
};
const CONFIRM = { valide: 'Ou verifye lajan an rive? Valide peyman an?', rejte: 'Rejte peyman an?', delete: 'Efase anons sa a nèt?', month: 'Ajoute 1 mwa?' };

async function load() {
  const current = view;
  const list = await api('/api/admin/' + current);
  if (current !== view) return;
  $('#rows').innerHTML = list.length ? list.map(x => `<div class="row-item">${RENDER[current](x)}</div>`).join('') : '<p class="muted mb-0">Lis la vid.</p>';
  filter();
}
function filter() {
  const term = $('#filter').value.toLowerCase();
  $$('#rows .row-item').forEach(r => r.classList.toggle('d-none', !r.textContent.toLowerCase().includes(term)));
}
function start() {
  const isAdmin = getUser() && getUser().role === 'admin';
  $('#gate').classList.toggle('d-none', !!isAdmin);
  $('#panel').classList.toggle('d-none', !isAdmin);
  if (isAdmin) load().catch(e => toast(e.message, true));
}
$('#filter').addEventListener('input', filter);
$$('[data-view]').forEach(b => b.addEventListener('click', () => {
  view = b.dataset.view;
  $$('[data-view]').forEach(x => x.className = (x === b ? 'btn-gold' : 'btn-line') + ' btn-sm-kp');
  load().catch(e => toast(e.message, true));
}));
$('#rows').addEventListener('click', e => {
  const b = e.target.closest('[data-action]');
  if (!b) return;
  const action = b.dataset.action;
  if (CONFIRM[action] && !confirm(CONFIRM[action])) return;
  run(b, async () => { await ACTIONS[action](b.dataset.id); await load(); });
});
$('#gate').addEventListener('submit', e => {
  e.preventDefault();
  run(e.submitter, async () => {
    const data = await api('/api/auth/login', 'POST', Object.fromEntries(new FormData(e.target)));
    if (data.user.role !== 'admin') throw new Error('Kont sa a pa admin.');
    setAuth(data.user, data.token);
    location.reload();
  });
});
start();
</script>
</body>
</html>
EOF

cat > public/login.html << 'EOF'
<!DOCTYPE html>
<html lang="ht" data-bs-theme="dark">
<head>
  <meta charset="UTF-8">
  <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
  <meta name="theme-color" content="#0A0A0A">
  <title>Konekte - KAY PAM</title>
  <link rel="icon" type="image/svg+xml" href="/favicon.svg">
  <link rel="manifest" href="/manifest.json">
  <link href="https://fonts.googleapis.com/css2?family=Playfair+Display:wght@500;600&family=Inter:wght@400;500;600&display=swap" rel="stylesheet">
  <link href="https://cdn.jsdelivr.net/npm/bootstrap@5.3.3/dist/css/bootstrap.min.css" rel="stylesheet">
  <link rel="stylesheet" href="/css/style.css">
</head>
<body>
<header id="nav"></header>
<main class="page"><div class="container" style="max-width:440px">
  <form class="panel gold" id="form">
    <p class="eyebrow">Konekte</p><h1 class="h3 mb-3">Byenvini ankò</h1>
    <label for="email">Imèl</label><input class="form-control mb-3" id="email" name="email" type="email" autocomplete="username" required>
    <label for="password">Modpas</label><input class="form-control mb-3" id="password" name="password" type="password" autocomplete="current-password" required>
    <button class="btn-gold w-100">Konekte</button>
    <p class="muted small-2 mt-3 mb-1">Pa gen kont? <a class="text-gold" href="register.html">Kreye youn</a></p>
    <p class="muted small-2 mb-0">Bliye modpas? <a class="text-gold" href="contact.html">Kontakte admin an</a></p>
  </form>
</div></main>
<footer id="foot"></footer>
<script src="/js/main.js"></script>
<script>
const next = () => { const n = new URLSearchParams(location.search).get('next') || ''; return /^[a-z]+\.html(\?id=\d+)?$/.test(n) ? n : ''; };

$('#form').addEventListener('submit', e => {
  e.preventDefault();
  run(e.submitter, async () => {
    const data = await api('/api/auth/login', 'POST', Object.fromEntries(new FormData(e.target)));
    setAuth(data.user, data.token);
    location.href = next() || (data.user.role === 'admin' ? 'admin.html' : 'dashboard.html');
  });
});
</script>
</body>
</html>
EOF

cat > public/register.html << 'EOF'
<!DOCTYPE html>
<html lang="ht" data-bs-theme="dark">
<head>
  <meta charset="UTF-8">
  <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
  <meta name="theme-color" content="#0A0A0A">
  <title>Enskri - KAY PAM</title>
  <link rel="icon" type="image/svg+xml" href="/favicon.svg">
  <link rel="manifest" href="/manifest.json">
  <link href="https://fonts.googleapis.com/css2?family=Playfair+Display:wght@500;600&family=Inter:wght@400;500;600&display=swap" rel="stylesheet">
  <link href="https://cdn.jsdelivr.net/npm/bootstrap@5.3.3/dist/css/bootstrap.min.css" rel="stylesheet">
  <link rel="stylesheet" href="/css/style.css">
</head>
<body>
<header id="nav"></header>
<main class="page"><div class="container" style="max-width:500px">
  <form class="panel gold" id="form">
    <p class="eyebrow">Enskri</p><h1 class="h3 mb-3">Kreye kont ou</h1>
    <label for="nom">Non konplè</label><input class="form-control mb-3" id="nom" name="nom" autocomplete="name" maxlength="120" required>
    <label for="email">Imèl</label><input class="form-control mb-3" id="email" name="email" type="email" autocomplete="email" required>
    <label for="telephone">Telefòn (WhatsApp)</label><input class="form-control mb-3" id="telephone" name="telephone" type="tel" autocomplete="tel" minlength="8" required>
    <label for="password">Modpas (6 karaktè omwen)</label><input class="form-control mb-3" id="password" name="password" type="password" autocomplete="new-password" minlength="6" required>
    <label for="role">Mwen se</label><select class="form-select mb-3" id="role" name="role"><option value="locataire">Lokatè oswa achtè (gratis)</option><option value="proprietaire">Propriétè (1 mwa gratis, apre 1000 GDES/mwa)</option></select>
    <button class="btn-gold w-100">Kreye kont</button>
    <p class="muted small-2 mt-3 mb-0">Ou gen kont deja? <a class="text-gold" href="login.html">Konekte</a></p>
  </form>
</div></main>
<footer id="foot"></footer>
<script src="/js/main.js"></script>
<script>
if (new URLSearchParams(location.search).get('role') === 'proprietaire') $('#role').value = 'proprietaire';
$('#form').addEventListener('submit', e => {
  e.preventDefault();
  run(e.submitter, async () => {
    const data = await api('/api/auth/register', 'POST', Object.fromEntries(new FormData(e.target)));
    setAuth(data.user, data.token);
    location.href = 'dashboard.html';
  });
});
</script>
</body>
</html>
EOF

cat > public/contact.html << 'EOF'
<!DOCTYPE html>
<html lang="ht" data-bs-theme="dark">
<head>
  <meta charset="UTF-8">
  <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
  <meta name="theme-color" content="#0A0A0A">
  <title>Kontak - KAY PAM</title>
  <link rel="icon" type="image/svg+xml" href="/favicon.svg">
  <link rel="manifest" href="/manifest.json">
  <link href="https://fonts.googleapis.com/css2?family=Playfair+Display:wght@500;600&family=Inter:wght@400;500;600&display=swap" rel="stylesheet">
  <link href="https://cdn.jsdelivr.net/npm/bootstrap@5.3.3/dist/css/bootstrap.min.css" rel="stylesheet">
  <link rel="stylesheet" href="/css/style.css">
</head>
<body>
<header id="nav"></header>
<main class="page"><div class="container" style="max-width:720px">
  <p class="eyebrow">Kontak</p><h1 class="title">Ekri nou</h1>
  <p class="muted">Fòm nan prepare mesaj la; se sou WhatsApp ou voye l.</p>
  <form class="panel row g-3 mx-0" id="form">
    <div class="col-md-6"><label for="nom">Non konplè</label><input class="form-control" id="nom" name="nom" required></div>
    <div class="col-md-6"><label for="sujet">Sijè</label><select class="form-select" id="sujet" name="sujet"><option>Mwen chèche yon kay</option><option>Mwen vle pibliye yon kay</option><option>Abònman oswa peyman</option><option>Modpas bliye</option><option>Siyale yon anons</option><option>Lòt kesyon</option></select></div>
    <div class="col-12"><label for="message">Mesaj</label><textarea class="form-control" id="message" name="message" rows="5" required></textarea></div>
    <div class="col-12 d-flex flex-wrap gap-2"><button class="btn-gold">Voye sou WhatsApp</button><a class="btn-line" href="mailto:ogsunentreprise@gmail.com">Voye yon imèl</a></div>
  </form>
</div></main>
<footer id="foot"></footer>
<script src="/js/main.js"></script>
<script>
$('#form').addEventListener('submit', e => {
  e.preventDefault();
  const f = new FormData(e.target);
  location.href = waLink(ADMIN_TEL, `Bonjou KAY PAM\nNon: ${f.get('nom')}\nSijè: ${f.get('sujet')}\n\n${f.get('message')}`);
});
</script>
</body>
</html>
EOF

cat > public/portfolio.html << 'EOF'
<!DOCTYPE html>
<html lang="ht" data-bs-theme="dark">
<head>
  <meta charset="UTF-8">
  <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
  <meta name="theme-color" content="#0A0A0A">
  <title>Seleksyon VIP - KAY PAM</title>
  <link rel="icon" type="image/svg+xml" href="/favicon.svg">
  <link rel="manifest" href="/manifest.json">
  <link href="https://fonts.googleapis.com/css2?family=Playfair+Display:wght@500;600&family=Inter:wght@400;500;600&display=swap" rel="stylesheet">
  <link href="https://cdn.jsdelivr.net/npm/bootstrap@5.3.3/dist/css/bootstrap.min.css" rel="stylesheet">
  <link rel="stylesheet" href="/css/style.css">
</head>
<body>
<header id="nav"></header>
<main class="page"><div class="container"><p class="eyebrow">Seleksyon</p><h1 class="title mb-4">Anons VIP yo</h1><div class="row g-3" id="grid"></div></div></main>
<footer id="foot"></footer>
<script src="/js/main.js"></script>
<script>
api('/api/annonces').then(list => {
  const vip = list.filter(a => a.vip);
  $('#grid').innerHTML = vip.length ? vip.map(cardHTML).join('') : '<div class="col-12"><div class="empty">Poko gen anons VIP.</div></div>';
}).catch(e => toast(e.message, true));
</script>
</body>
</html>
EOF

cat > public/404.html << 'EOF'
<!DOCTYPE html>
<html lang="ht" data-bs-theme="dark">
<head>
  <meta charset="UTF-8">
  <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
  <meta name="theme-color" content="#0A0A0A">
  <title>Paj pa jwenn - KAY PAM</title>
  <link rel="icon" type="image/svg+xml" href="/favicon.svg">
  <link rel="manifest" href="/manifest.json">
  <link href="https://fonts.googleapis.com/css2?family=Playfair+Display:wght@500;600&family=Inter:wght@400;500;600&display=swap" rel="stylesheet">
  <link href="https://cdn.jsdelivr.net/npm/bootstrap@5.3.3/dist/css/bootstrap.min.css" rel="stylesheet">
  <link rel="stylesheet" href="/css/style.css">
</head>
<body>
<header id="nav"></header>
<main class="page"><div class="container text-center pt-5"><p class="eyebrow">404</p><h1 class="title">Paj sa a pa egziste</h1><a class="btn-gold mt-3" href="/index.html">Retounen lakay</a></div></main>
<script src="/js/main.js"></script>
</body>
</html>
EOF

node --check server.js && echo "KAY PAM v2 enstale. ${BK} gen ansyen vèsyon an."
