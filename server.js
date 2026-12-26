/* ============================================
   KAY PAM - Server Express
   ============================================ */

require('dotenv').config();
const express = require('express');
const path = require('path');
const cors = require('cors');
const helmet = require('helmet');
const bcrypt = require('bcryptjs');
const jwt = require('jsonwebtoken');
const multer = require('multer');
const { Pool } = require('pg');
const rateLimit = require('express-rate-limit');

const app = express();
const PORT = process.env.PORT || 3000;
const JWT_SECRET = process.env.JWT_SECRET || 'dev_secret_change_me';

const pool = new Pool({
  connectionString: process.env.DATABASE_URL,
  ssl: process.env.DATABASE_URL && process.env.DATABASE_URL.includes('render.com') === false
    ? { rejectUnauthorized: false }
    : (process.env.DATABASE_URL ? { rejectUnauthorized: false } : false)
});

const { S3Client, PutObjectCommand, GetObjectCommand } = require('@aws-sdk/client-s3');
const { getSignedUrl } = require('@aws-sdk/s3-request-presigner');
const crypto = require('crypto');

const s3 = new S3Client({
  region: process.env.AWS_REGION,
  endpoint: process.env.AWS_ENDPOINT_URL_S3,
  credentials: {
    accessKeyId: process.env.AWS_ACCESS_KEY_ID,
    secretAccessKey: process.env.AWS_SECRET_ACCESS_KEY
  },
  forcePathStyle: true
});

const S3_BUCKET = process.env.S3_BUCKET || 'kay-pam-uploads';

async function uploadToNeon(buffer, contentType, folder) {
  const key = `${folder}/${crypto.randomUUID()}`;
  await s3.send(new PutObjectCommand({
    Bucket: S3_BUCKET,
    Key: key,
    Body: buffer,
    ContentType: contentType
  }));
  return key;
}

async function getFileUrl(key) {
  if (!key) return null;
  if (key.startsWith('http')) return key;
  const url = await getSignedUrl(s3, new GetObjectCommand({
    Bucket: S3_BUCKET,
    Key: key
  }), { expiresIn: 3600 });
  return url;
}


app.use(helmet({ contentSecurityPolicy: false }));
app.use(cors());
app.use(express.json({ limit: '10mb' }));
app.use(express.urlencoded({ extended: true }));
app.use(express.static(path.join(__dirname, 'public')));

const upload = multer({ storage: multer.memoryStorage(), limits: { fileSize: 50 * 1024 * 1024 } });

const authLimiter = rateLimit({ windowMs: 15 * 60 * 1000, max: 30 });

/* ---------- Helpers ---------- */

function authMiddleware(req, res, next) {
  const header = req.headers.authorization || '';
  const token = header.startsWith('Bearer ') ? header.slice(7) : null;
  if (!token) return res.status(401).json({ error: 'Token manke' });
  try {
    req.user = jwt.verify(token, JWT_SECRET);
    next();
  } catch (e) {
    return res.status(401).json({ error: 'Token envalid' });
  }
}

function adminMiddleware(req, res, next) {
  if (!req.user || req.user.role !== 'admin') {
    return res.status(403).json({ error: 'Aksè refize' });
  }
  next();
}

async function uploadToCloudinary(buffer, resourceType, folder) {
  const contentType = resourceType === 'video' ? 'video/mp4' : 'image/jpeg';
  const key = await uploadToNeon(buffer, contentType, folder);
  return { secure_url: key };
}

function abonnementValide(user) {
  if (user.role === 'admin') return true;
  if (!user.subscription_expires_at) return false;
  return new Date(user.subscription_expires_at) > new Date();
}

/* ---------- Auth ---------- */

app.post('/api/auth/register', authLimiter, async (req, res) => {
  try {
    const { nom, email, telephone, password, role } = req.body;
    if (!nom || !email || !telephone || !password) {
      return res.status(400).json({ error: 'Tout chan obligatwa' });
    }
    const existing = await pool.query('SELECT id FROM users WHERE email=$1', [email]);
    if (existing.rows.length) return res.status(409).json({ error: 'Imèl deja itilize' });

    const hash = await bcrypt.hash(password, 10);
    const userRole = role === 'proprietaire' ? 'proprietaire' : 'locataire';

    const trialExpiry = new Date();
    trialExpiry.setMonth(trialExpiry.getMonth() + 1);

    const result = await pool.query(
      `INSERT INTO users (nom, email, telephone, password_hash, role, subscription_expires_at)
       VALUES ($1,$2,$3,$4,$5,$6) RETURNING id, nom, email, telephone, role, subscription_expires_at`,
      [nom, email, telephone, hash, userRole, trialExpiry]
    );
    const user = result.rows[0];
    const token = jwt.sign({ id: user.id, role: user.role, email: user.email }, JWT_SECRET, { expiresIn: '30d' });
    res.json({ user, token });
  } catch (e) {
    console.error(e);
    res.status(500).json({ error: 'Erè sèvè' });
  }
});

app.post('/api/auth/login', authLimiter, async (req, res) => {
  try {
    const { email, password } = req.body;
    const result = await pool.query('SELECT * FROM users WHERE email=$1', [email]);
    if (!result.rows.length) return res.status(401).json({ error: 'Kredans envalid' });
    const user = result.rows[0];
    const ok = await bcrypt.compare(password, user.password_hash);
    if (!ok) return res.status(401).json({ error: 'Kredans envalid' });
    const token = jwt.sign({ id: user.id, role: user.role, email: user.email }, JWT_SECRET, { expiresIn: '30d' });
    delete user.password_hash;
    res.json({ user, token });
  } catch (e) {
    console.error(e);
    res.status(500).json({ error: 'Erè sèvè' });
  }
});

app.get('/api/auth/me', authMiddleware, async (req, res) => {
  const result = await pool.query(
    'SELECT id, nom, email, telephone, role, subscription_expires_at, trial_started_at FROM users WHERE id=$1',
    [req.user.id]
  );
  res.json(result.rows[0] || null);
});

/* ---------- Annonces ---------- */

app.get('/api/annonces', async (req, res) => {
  try {
    const { type, categorie, katye, prixMin, prixMax, q } = req.query;
    let sql = `SELECT a.*, u.nom AS proprietaire_nom, u.telephone AS proprietaire_tel
               FROM annonces a JOIN users u ON a.user_id=u.id
               WHERE a.active=TRUE`;
    const params = [];
    if (type) { params.push(type); sql += ` AND a.type=$${params.length}`; }
    if (categorie) { params.push(categorie); sql += ` AND a.categorie=$${params.length}`; }
    if (katye) { params.push('%' + katye + '%'); sql += ` AND a.adresse ILIKE $${params.length}`; }
    if (prixMin) { params.push(prixMin); sql += ` AND a.prix >= $${params.length}`; }
    if (prixMax) { params.push(prixMax); sql += ` AND a.prix <= $${params.length}`; }
    if (q) { params.push('%' + q + '%'); sql += ` AND (a.titre ILIKE $${params.length} OR a.description ILIKE $${params.length})`; }
    sql += ' ORDER BY a.vip DESC, a.created_at DESC LIMIT 100';
    const result = await pool.query(sql, params);
    const rows = await Promise.all(result.rows.map(async (r) => {
      const photos = Array.isArray(r.photos) ? r.photos : [];
      const urls = await Promise.all(photos.map(async (p) => {
        try { return await getFileUrl(p); } catch (e) { return p; }
      }));
      r.photos = urls;
      if (r.video_url) { try { r.video_url = await getFileUrl(r.video_url); } catch (e) {} }
      return r;
    }));
    res.json(rows);
  } catch (e) {
    console.error(e);
    res.status(500).json({ error: 'Erè sèvè' });
  }
});

app.get('/api/annonces/:id', async (req, res) => {
  const result = await pool.query(
    `SELECT a.*, u.nom AS proprietaire_nom, u.telephone AS proprietaire_tel
     FROM annonces a JOIN users u ON a.user_id=u.id WHERE a.id=$1`,
    [req.params.id]
  );
  if (!result.rows.length) return res.status(404).json({ error: 'Pa jwenn' });
  const r = result.rows[0];
  const photos = Array.isArray(r.photos) ? r.photos : [];
  r.photos = await Promise.all(photos.map(async (p) => {
    try { return await getFileUrl(p); } catch (e) { return p; }
  }));
  if (r.video_url) { try { r.video_url = await getFileUrl(r.video_url); } catch (e) {} }
  res.json(r);
});

app.post('/api/annonces', authMiddleware, upload.fields([{ name: 'photos', maxCount: 5 }, { name: 'video', maxCount: 1 }]), async (req, res) => {
  try {
    const userRes = await pool.query('SELECT * FROM users WHERE id=$1', [req.user.id]);
    const user = userRes.rows[0];
    if (!user) return res.status(401).json({ error: 'Itilizatè pa jwenn' });

    if (user.role === 'proprietaire' && !abonnementValide(user)) {
      return res.status(403).json({ error: 'Abònman ekspire. Peye 1000 GDES pou kontinye.' });
    }

    const { titre, type, categorie, description, prix, chambres, sdb, surface, adresse, latitude, longitude } = req.body;
    if (!titre || !type || !categorie || !prix) {
      return res.status(400).json({ error: 'Chan obligatwa manke' });
    }

    const photos = [];
    if (req.files && req.files.photos) {
      for (const file of req.files.photos) {
        const result = await uploadToCloudinary(file.buffer, 'image', 'kay-pam/photos');
        photos.push(result.secure_url);
      }
    }

    let videoUrl = null;
    if (req.files && req.files.video && req.files.video[0]) {
      const result = await uploadToCloudinary(req.files.video[0].buffer, 'video', 'kay-pam/videos');
      videoUrl = result.secure_url;
    }

    const insert = await pool.query(
      `INSERT INTO annonces (user_id, titre, type, categorie, description, prix, chambres, sdb, surface, adresse, latitude, longitude, photos, video_url)
       VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14) RETURNING *`,
      [user.id, titre, type, categorie, description || '', prix, chambres || 0, sdb || 0, surface || 0,
       adresse || '', latitude || null, longitude || null, JSON.stringify(photos), videoUrl]
    );
    res.json(insert.rows[0]);
  } catch (e) {
    console.error(e);
    res.status(500).json({ error: 'Erè sèvè' });
  }
});

app.get('/api/mes-annonces', authMiddleware, async (req, res) => {
  const result = await pool.query('SELECT * FROM annonces WHERE user_id=$1 ORDER BY created_at DESC', [req.user.id]);
  const rows = await Promise.all(result.rows.map(async (r) => {
    const photos = Array.isArray(r.photos) ? r.photos : [];
    r.photos = await Promise.all(photos.map(async (p) => {
      try { return await getFileUrl(p); } catch (e) { return p; }
    }));
    if (r.video_url) { try { r.video_url = await getFileUrl(r.video_url); } catch (e) {} }
    return r;
  }));
  res.json(rows);
});

app.delete('/api/annonces/:id', authMiddleware, async (req, res) => {
  const ann = await pool.query('SELECT user_id FROM annonces WHERE id=$1', [req.params.id]);
  if (!ann.rows.length) return res.status(404).json({ error: 'Pa jwenn' });
  if (ann.rows[0].user_id !== req.user.id && req.user.role !== 'admin') {
    return res.status(403).json({ error: 'Aksè refize' });
  }
  await pool.query('DELETE FROM annonces WHERE id=$1', [req.params.id]);
  res.json({ ok: true });
});

/* ---------- Admin ---------- */

app.get('/api/admin/annonces', authMiddleware, adminMiddleware, async (req, res) => {
  const result = await pool.query(
    `SELECT a.*, u.nom AS proprietaire_nom, u.email AS proprietaire_email, u.telephone AS proprietaire_tel
     FROM annonces a JOIN users u ON a.user_id=u.id ORDER BY a.created_at DESC`
  );
  const rows = await Promise.all(result.rows.map(async (r) => {
    const photos = Array.isArray(r.photos) ? r.photos : [];
    r.photos = await Promise.all(photos.map(async (p) => {
      try { return await getFileUrl(p); } catch (e) { return p; }
    }));
    if (r.video_url) { try { r.video_url = await getFileUrl(r.video_url); } catch (e) {} }
    return r;
  }));
  res.json(rows);
});

app.patch('/api/admin/annonces/:id/vip', authMiddleware, adminMiddleware, async (req, res) => {
  const result = await pool.query('UPDATE annonces SET vip = NOT vip WHERE id=$1 RETURNING *', [req.params.id]);
  res.json(result.rows[0]);
});

app.get('/api/admin/users', authMiddleware, adminMiddleware, async (req, res) => {
  const result = await pool.query(
    'SELECT id, nom, email, telephone, role, subscription_expires_at, created_at FROM users ORDER BY created_at DESC'
  );
  res.json(result.rows);
});

app.patch('/api/admin/users/:id/abonnement', authMiddleware, adminMiddleware, async (req, res) => {
  const { mois } = req.body;
  const m = Number(mois) || 1;
  const result = await pool.query(
    `UPDATE users SET subscription_expires_at = COALESCE(subscription_expires_at, NOW()) + ($1 || ' months')::interval
     WHERE id=$2 RETURNING id, subscription_expires_at`,
    [m, req.params.id]
  );
  res.json(result.rows[0]);
});

/* ---------- Chat ---------- */

app.post('/api/conversations', authMiddleware, async (req, res) => {
  const { annonce_id } = req.body;
  const ann = await pool.query('SELECT user_id FROM annonces WHERE id=$1', [annonce_id]);
  if (!ann.rows.length) return res.status(404).json({ error: 'Anons pa jwenn' });
  const proprietaire_id = ann.rows[0].user_id;
  if (proprietaire_id === req.user.id) return res.status(400).json({ error: 'Ou se propriétè a' });

  const existing = await pool.query(
    'SELECT * FROM conversations WHERE annonce_id=$1 AND proprietaire_id=$2 AND locataire_id=$3',
    [annonce_id, proprietaire_id, req.user.id]
  );
  if (existing.rows.length) return res.json(existing.rows[0]);

  const result = await pool.query(
    'INSERT INTO conversations (annonce_id, proprietaire_id, locataire_id) VALUES ($1,$2,$3) RETURNING *',
    [annonce_id, proprietaire_id, req.user.id]
  );
  res.json(result.rows[0]);
});

app.get('/api/conversations', authMiddleware, async (req, res) => {
  const result = await pool.query(
    `SELECT c.*, a.titre AS annonce_titre,
            p.nom AS proprietaire_nom, l.nom AS locataire_nom
     FROM conversations c
     JOIN annonces a ON c.annonce_id=a.id
     JOIN users p ON c.proprietaire_id=p.id
     JOIN users l ON c.locataire_id=l.id
     WHERE c.proprietaire_id=$1 OR c.locataire_id=$1
     ORDER BY c.created_at DESC`,
    [req.user.id]
  );
  res.json(result.rows);
});

app.get('/api/conversations/:id/messages', authMiddleware, async (req, res) => {
  const conv = await pool.query('SELECT * FROM conversations WHERE id=$1', [req.params.id]);
  if (!conv.rows.length) return res.status(404).json({ error: 'Pa jwenn' });
  const c = conv.rows[0];
  if (c.proprietaire_id !== req.user.id && c.locataire_id !== req.user.id) {
    return res.status(403).json({ error: 'Aksè refize' });
  }
  const result = await pool.query(
    `SELECT m.*, u.nom AS sender_nom FROM messages m JOIN users u ON m.sender_id=u.id
     WHERE m.conversation_id=$1 ORDER BY m.created_at ASC`,
    [req.params.id]
  );
  res.json(result.rows);
});

app.post('/api/conversations/:id/messages', authMiddleware, async (req, res) => {
  const conv = await pool.query('SELECT * FROM conversations WHERE id=$1', [req.params.id]);
  if (!conv.rows.length) return res.status(404).json({ error: 'Pa jwenn' });
  const c = conv.rows[0];
  if (c.proprietaire_id !== req.user.id && c.locataire_id !== req.user.id) {
    return res.status(403).json({ error: 'Aksè refize' });
  }
  const { contenu } = req.body;
  if (!contenu || !contenu.trim()) return res.status(400).json({ error: 'Mesaj vid' });
  const result = await pool.query(
    'INSERT INTO messages (conversation_id, sender_id, contenu) VALUES ($1,$2,$3) RETURNING *',
    [req.params.id, req.user.id, contenu.trim()]
  );
  res.json(result.rows[0]);
});

/* ---------- SPA fallback ---------- */

app.get('*', (req, res) => {
  res.sendFile(path.join(__dirname, 'public', 'index.html'));
});

app.listen(PORT, () => {
  console.log('KAY PAM server ap kouri sou pò ' + PORT);
});
