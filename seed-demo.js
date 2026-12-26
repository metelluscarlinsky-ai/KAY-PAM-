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
