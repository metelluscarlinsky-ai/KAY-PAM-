require('dotenv').config();
const fs = require('fs');
const { Pool } = require('pg');

const pool = new Pool({
  connectionString: process.env.DATABASE_URL,
  ssl: process.env.DATABASE_URL ? { rejectUnauthorized: false } : false
});

(async () => {
  try {
    const sql = fs.readFileSync('./db/schema.sql', 'utf8');
    await pool.query(sql);
    console.log('Tout tab yo kreye avèk siksè nan Neon.');
    process.exit(0);
  } catch (e) {
    console.error('Erè:', e.message);
    process.exit(1);
  }
})();
