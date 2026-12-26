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
