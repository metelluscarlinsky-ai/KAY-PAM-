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
