require('dotenv').config();
const { Pool } = require('pg');
const bcrypt = require('bcryptjs');

const pool = new Pool({
  connectionString: process.env.DATABASE_URL,
  ssl: process.env.DATABASE_URL ? { rejectUnauthorized: false } : false
});

(async () => {
  try {
    // 1. Kreye yon propriétè demo
    const hash = await bcrypt.hash('demo1234', 10);
    const prop = await pool.query(
      `INSERT INTO users (nom, email, telephone, password_hash, role, subscription_expires_at)
       VALUES ('Demo Propriétè', 'demo@kaypam.ht', '32924776', $1, 'proprietaire', NOW() + INTERVAL '1 year')
       ON CONFLICT (email) DO UPDATE SET nom = EXCLUDED.nom
       RETURNING id`,
      [hash]
    );
    const userId = prop.rows[0].id;

    const demos = [
      {
        titre: 'Villa modèn ak pisin - Gatro',
        type: 'Vann', categorie: 'Kay', prix: 4500000,
        chambres: 4, sdb: 3, surface: 2800,
        adresse: 'Gatro, Gonaïves',
        description: 'Villa kontanporen ak gwo lakou, pisin prive, garaj doub. Katye kalm ak sekirize.',
        photo: '/images/demo/kay1.jpg', lat: 19.4512, lng: -72.6895, vip: true
      },
      {
        titre: 'Apartman 3 chanm - Parc Vincent',
        type: 'Lwe', categorie: 'Apartman', prix: 18000,
        chambres: 3, sdb: 2, surface: 1400,
        adresse: 'Parc Vincent, Gonaïves',
        description: 'Apartman ki fèk renove, pre lekòl ak mache. Dlo ak kouran regilye.',
        photo: '/images/demo/kay2.jpg', lat: 19.4485, lng: -72.6820, vip: false
      },
      {
        titre: 'Kay familyal - Bretagne',
        type: 'Vann', categorie: 'Kay', prix: 2800000,
        chambres: 3, sdb: 2, surface: 2200,
        adresse: 'Bretagne, Gonaïves',
        description: 'Kay familyal ak lakou kouti, bon pou fanmi. Wout aksè fasil.',
        photo: '/images/demo/kay3.jpg', lat: 19.4600, lng: -72.6750, vip: true
      },
      {
        titre: 'Villa bò kote - K-Soley',
        type: 'Lwe', categorie: 'Kay', prix: 45000,
        chambres: 5, sdb: 4, surface: 3200,
        adresse: 'K-Soley, Gonaïves',
        description: 'Vila ak gwo teras, bèl vi, ideyal pou rezidans oswa lokasyon long tèm.',
        photo: '/images/demo/kay4.jpg', lat: 19.4550, lng: -72.6910, vip: false
      },
      {
        titre: 'Espas komèsyal - Route Datte',
        type: 'Vann', categorie: 'Komèsyal', prix: 3500000,
        chambres: 0, sdb: 2, surface: 2000,
        adresse: 'Route Datte, Gonaïves',
        description: 'Espas komèsyal sou wout prensipal, bon pou boutik, biwo oswa depo.',
        photo: '/images/demo/kay5.jpg', lat: 19.4430, lng: -72.6850, vip: false
      }
    ];

    for (const d of demos) {
      await pool.query(
        `INSERT INTO annonces (user_id, titre, type, categorie, description, prix, chambres, sdb, surface, adresse, latitude, longitude, photos, vip, active)
         VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14,TRUE)`,
        [userId, d.titre, d.type, d.categorie, d.description, d.prix, d.chambres, d.sdb, d.surface,
         d.adresse, d.lat, d.lng, JSON.stringify([d.photo]), d.vip]
      );
    }

    console.log('5 kay demo antre nan baz done a avèk siksè.');
    process.exit(0);
  } catch (e) {
    console.error('Erè:', e.message);
    process.exit(1);
  }
})();
