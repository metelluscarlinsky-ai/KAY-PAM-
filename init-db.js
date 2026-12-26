require('dotenv').config();
const fs = require('fs');
const path = require('path');
const { Pool } = require('pg');

const url = process.env.DATABASE_URL || '';
const pool = new Pool({ connectionString: url, ssl: /localhost|127\.0\.0\.1/.test(url) ? false : { rejectUnauthorized: false } });

pool.query(fs.readFileSync(path.join(__dirname, 'db', 'schema.sql'), 'utf8'))
  .then(() => { console.log('Tab yo pare.'); process.exit(0); })
  .catch(e => { console.error('Erè:', e.message); process.exit(1); });
