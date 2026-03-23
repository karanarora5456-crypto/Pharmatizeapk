-- ================================================================
-- STOCKPHARM360 — COMPLETE DATABASE SCHEMA
-- Run this ONCE in Supabase SQL Editor
-- ================================================================

-- Enable UUID extension
CREATE EXTENSION IF NOT EXISTS "uuid-ossp";

-- ================================================================
-- 1. USER PROFILES
-- ================================================================
CREATE TABLE IF NOT EXISTS user_profiles (
  id                    UUID PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  email                 TEXT NOT NULL,
  owner_name            TEXT DEFAULT '',
  pharmacy_name         TEXT DEFAULT '',
  phone                 TEXT DEFAULT '',
  address               TEXT DEFAULT '',
  gst_number            TEXT DEFAULT '',
  drug_license_number   TEXT DEFAULT '',
  drug_license_image    TEXT DEFAULT '',
  drug_license_status   TEXT DEFAULT 'pending'  CHECK (drug_license_status IN ('pending','verified','mismatch','exempt')),
  plan                  TEXT DEFAULT 'free'      CHECK (plan IN ('free','pro','unlimited')),
  subscription_status   TEXT DEFAULT 'inactive' CHECK (subscription_status IN ('active','inactive','cancelled','expired')),
  subscription_end      TIMESTAMPTZ,
  invoice_count_month   INTEGER DEFAULT 0,
  invoice_reset_date    DATE DEFAULT CURRENT_DATE,
  role                  TEXT DEFAULT 'user'      CHECK (role IN ('user','admin')),
  created_at            TIMESTAMPTZ DEFAULT NOW(),
  updated_at            TIMESTAMPTZ DEFAULT NOW()
);

-- ================================================================
-- 2. SUBSCRIPTIONS
-- ================================================================
CREATE TABLE IF NOT EXISTS subscriptions (
  id          UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  user_id     UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  plan_type   TEXT NOT NULL,
  start_date  TIMESTAMPTZ DEFAULT NOW(),
  end_date    TIMESTAMPTZ,
  status      TEXT DEFAULT 'active',
  created_at  TIMESTAMPTZ DEFAULT NOW()
);

-- ================================================================
-- 3. AI CREDITS
-- ================================================================
CREATE TABLE IF NOT EXISTS ai_credits (
  id             UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  user_id        UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  total_credits  INTEGER DEFAULT 0,
  used_credits   INTEGER DEFAULT 0,
  expiry_date    TIMESTAMPTZ,
  pack_name      TEXT DEFAULT '',
  created_at     TIMESTAMPTZ DEFAULT NOW()
);

-- ================================================================
-- 4. AI USAGE LOG
-- ================================================================
CREATE TABLE IF NOT EXISTS ai_usage_log (
  id            UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  user_id       UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  invoice_id    UUID,
  image_hash    TEXT DEFAULT '',
  status        TEXT DEFAULT 'success',
  credits_used  INTEGER DEFAULT 0,
  created_at    TIMESTAMPTZ DEFAULT NOW()
);

-- ================================================================
-- 5. PAYMENTS
-- ================================================================
CREATE TABLE IF NOT EXISTS payments (
  id                   UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  user_id              UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  amount               NUMERIC(10,2) DEFAULT 0,
  plan                 TEXT DEFAULT '',
  ai_pack              TEXT DEFAULT '',
  status               TEXT DEFAULT 'pending' CHECK (status IN ('pending','success','failed','refunded')),
  razorpay_payment_id  TEXT DEFAULT '',
  razorpay_order_id    TEXT DEFAULT '',
  razorpay_signature   TEXT DEFAULT '',
  promo_code           TEXT DEFAULT '',
  created_at           TIMESTAMPTZ DEFAULT NOW()
);

-- ================================================================
-- 6. PROMO CODES
-- ================================================================
CREATE TABLE IF NOT EXISTS promo_codes (
  id               UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  code             TEXT UNIQUE NOT NULL,
  plan_type        TEXT DEFAULT '',
  discount_percent INTEGER DEFAULT 0,
  max_usage        INTEGER DEFAULT 1,
  current_usage    INTEGER DEFAULT 0,
  active           BOOLEAN DEFAULT true,
  expiry_date      TIMESTAMPTZ,
  created_at       TIMESTAMPTZ DEFAULT NOW()
);

-- ================================================================
-- 7. PROMO USAGE
-- ================================================================
CREATE TABLE IF NOT EXISTS promo_usage (
  id          UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  user_id     UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  promo_code  TEXT NOT NULL,
  used_at     TIMESTAMPTZ DEFAULT NOW(),
  UNIQUE(user_id, promo_code)
);

-- ================================================================
-- 8. OTP CODES
-- ================================================================
CREATE TABLE IF NOT EXISTS otp_codes (
  id          UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  email       TEXT NOT NULL,
  otp         TEXT NOT NULL,
  expires_at  TIMESTAMPTZ NOT NULL,
  used        BOOLEAN DEFAULT false,
  created_at  TIMESTAMPTZ DEFAULT NOW(),
  UNIQUE(email)
);

-- ================================================================
-- 9. MEDICINE ALIAS
-- ================================================================
CREATE TABLE IF NOT EXISTS medicine_alias (
  id             UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  canonical_name TEXT NOT NULL,
  alias_name     TEXT NOT NULL UNIQUE,
  created_at     TIMESTAMPTZ DEFAULT NOW()
);

-- ================================================================
-- 10. CORE PHARMACY TABLES
-- ================================================================
CREATE TABLE IF NOT EXISTS medicines (
  id          UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  user_id     UUID REFERENCES auth.users(id) ON DELETE CASCADE,
  name        TEXT NOT NULL,
  category    TEXT DEFAULT 'Tablet',
  batch       TEXT NOT NULL,
  strips      INTEGER DEFAULT 0,
  tabs        INTEGER DEFAULT 0,
  mrp         NUMERIC(10,2) DEFAULT 0,
  cost        NUMERIC(10,2) DEFAULT 0,
  gst         TEXT DEFAULT '5%',
  expiry      TEXT NOT NULL,
  status      TEXT DEFAULT 'Active',
  synced      INTEGER DEFAULT 0,
  created_at  TIMESTAMPTZ DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS invoices (
  id              UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  user_id         UUID REFERENCES auth.users(id) ON DELETE CASCADE,
  invoice_number  TEXT UNIQUE NOT NULL,
  patient_name    TEXT NOT NULL,
  doctor_name     TEXT DEFAULT 'NA',
  date            DATE NOT NULL,
  item_count      INTEGER DEFAULT 0,
  total           NUMERIC(10,2) DEFAULT 0,
  gst_amount      NUMERIC(10,2) DEFAULT 0,
  status          TEXT DEFAULT 'Active',
  synced          INTEGER DEFAULT 0,
  created_at      TIMESTAMPTZ DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS invoice_items (
  id             UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  invoice_id     UUID REFERENCES invoices(id) ON DELETE CASCADE,
  medicine_id    UUID,
  medicine_name  TEXT NOT NULL,
  batch          TEXT DEFAULT '',
  qty            INTEGER DEFAULT 1,
  mrp            NUMERIC(10,2) DEFAULT 0,
  discount       NUMERIC(5,2) DEFAULT 0,
  gst_pct        NUMERIC(5,2) DEFAULT 5,
  amount         NUMERIC(10,2) DEFAULT 0
);

CREATE TABLE IF NOT EXISTS distributors (
  id              UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  user_id         UUID REFERENCES auth.users(id) ON DELETE CASCADE,
  name            TEXT NOT NULL,
  contact_person  TEXT DEFAULT '-',
  phone           TEXT DEFAULT '-',
  email           TEXT DEFAULT '-',
  address         TEXT DEFAULT '-',
  drug_license    TEXT DEFAULT '-',
  gst_no          TEXT DEFAULT '-',
  medicine_count  INTEGER DEFAULT 0,
  synced          INTEGER DEFAULT 0,
  created_at      TIMESTAMPTZ DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS purchases (
  id               UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  user_id          UUID REFERENCES auth.users(id) ON DELETE CASCADE,
  invoice_number   TEXT NOT NULL,
  distributor_name TEXT NOT NULL,
  distributor_id   UUID,
  date             DATE NOT NULL,
  item_count       INTEGER DEFAULT 0,
  total_amount     NUMERIC(10,2) DEFAULT 0,
  synced           INTEGER DEFAULT 0,
  created_at       TIMESTAMPTZ DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS purchase_items (
  id             UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  purchase_id    UUID REFERENCES purchases(id) ON DELETE CASCADE,
  medicine_name  TEXT NOT NULL,
  batch          TEXT DEFAULT '',
  qty            INTEGER DEFAULT 0,
  mrp            NUMERIC(10,2) DEFAULT 0,
  cost           NUMERIC(10,2) DEFAULT 0
);

CREATE TABLE IF NOT EXISTS credit_ledger (
  id              UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  user_id         UUID REFERENCES auth.users(id) ON DELETE CASCADE,
  invoice_id      UUID,
  invoice_number  TEXT NOT NULL,
  patient_name    TEXT NOT NULL,
  phone           TEXT DEFAULT '',
  date            DATE NOT NULL,
  amount          NUMERIC(10,2) DEFAULT 0,
  paid            NUMERIC(10,2) DEFAULT 0,
  balance         NUMERIC(10,2) DEFAULT 0,
  status          TEXT DEFAULT 'Pending' CHECK (status IN ('Pending','Partial','Paid')),
  synced          INTEGER DEFAULT 0,
  created_at      TIMESTAMPTZ DEFAULT NOW()
);

-- ================================================================
-- 11. ROW LEVEL SECURITY
-- ================================================================
ALTER TABLE user_profiles  ENABLE ROW LEVEL SECURITY;
ALTER TABLE subscriptions   ENABLE ROW LEVEL SECURITY;
ALTER TABLE ai_credits      ENABLE ROW LEVEL SECURITY;
ALTER TABLE ai_usage_log    ENABLE ROW LEVEL SECURITY;
ALTER TABLE payments        ENABLE ROW LEVEL SECURITY;
ALTER TABLE promo_codes     ENABLE ROW LEVEL SECURITY;
ALTER TABLE promo_usage     ENABLE ROW LEVEL SECURITY;
ALTER TABLE otp_codes       ENABLE ROW LEVEL SECURITY;
ALTER TABLE medicine_alias  ENABLE ROW LEVEL SECURITY;
ALTER TABLE medicines       ENABLE ROW LEVEL SECURITY;
ALTER TABLE invoices        ENABLE ROW LEVEL SECURITY;
ALTER TABLE invoice_items   ENABLE ROW LEVEL SECURITY;
ALTER TABLE distributors    ENABLE ROW LEVEL SECURITY;
ALTER TABLE purchases       ENABLE ROW LEVEL SECURITY;
ALTER TABLE purchase_items  ENABLE ROW LEVEL SECURITY;
ALTER TABLE credit_ledger   ENABLE ROW LEVEL SECURITY;

-- user_profiles: each user manages their own
DROP POLICY IF EXISTS "user_profiles_select" ON user_profiles;
DROP POLICY IF EXISTS "user_profiles_insert" ON user_profiles;
DROP POLICY IF EXISTS "user_profiles_update" ON user_profiles;
CREATE POLICY "user_profiles_select" ON user_profiles FOR SELECT USING (auth.uid() = id);
CREATE POLICY "user_profiles_insert" ON user_profiles FOR INSERT WITH CHECK (auth.uid() = id);
CREATE POLICY "user_profiles_update" ON user_profiles FOR UPDATE USING (auth.uid() = id);

-- subscriptions
DROP POLICY IF EXISTS "subscriptions_own" ON subscriptions;
CREATE POLICY "subscriptions_own" ON subscriptions USING (auth.uid() = user_id);

-- ai_credits
DROP POLICY IF EXISTS "ai_credits_own" ON ai_credits;
CREATE POLICY "ai_credits_own" ON ai_credits USING (auth.uid() = user_id);

-- ai_usage_log
DROP POLICY IF EXISTS "ai_usage_own" ON ai_usage_log;
CREATE POLICY "ai_usage_own" ON ai_usage_log USING (auth.uid() = user_id);

-- payments
DROP POLICY IF EXISTS "payments_own" ON payments;
CREATE POLICY "payments_own" ON payments USING (auth.uid() = user_id);

-- promo_codes: readable by all authenticated users
DROP POLICY IF EXISTS "promo_codes_read" ON promo_codes;
DROP POLICY IF EXISTS "promo_codes_update" ON promo_codes;
CREATE POLICY "promo_codes_read" ON promo_codes FOR SELECT USING (auth.uid() IS NOT NULL);
CREATE POLICY "promo_codes_update" ON promo_codes FOR UPDATE USING (auth.uid() IS NOT NULL);

-- promo_usage
DROP POLICY IF EXISTS "promo_usage_own" ON promo_usage;
CREATE POLICY "promo_usage_own" ON promo_usage USING (auth.uid() = user_id);

-- otp_codes: public (no auth required for OTP send/verify)
DROP POLICY IF EXISTS "otp_public_insert" ON otp_codes;
DROP POLICY IF EXISTS "otp_public_select" ON otp_codes;
DROP POLICY IF EXISTS "otp_public_update" ON otp_codes;
CREATE POLICY "otp_public_insert" ON otp_codes FOR INSERT WITH CHECK (true);
CREATE POLICY "otp_public_select" ON otp_codes FOR SELECT USING (true);
CREATE POLICY "otp_public_update" ON otp_codes FOR UPDATE USING (true);

-- medicine_alias: readable by all authenticated users
DROP POLICY IF EXISTS "alias_read" ON medicine_alias;
CREATE POLICY "alias_read" ON medicine_alias FOR SELECT USING (auth.uid() IS NOT NULL);

-- medicines, invoices, distributors, purchases, credit_ledger: own data only
DROP POLICY IF EXISTS "medicines_own" ON medicines;
CREATE POLICY "medicines_own" ON medicines USING (auth.uid() = user_id);

DROP POLICY IF EXISTS "invoices_own" ON invoices;
CREATE POLICY "invoices_own" ON invoices USING (auth.uid() = user_id);

DROP POLICY IF EXISTS "invoice_items_own" ON invoice_items;
CREATE POLICY "invoice_items_own" ON invoice_items
  USING (invoice_id IN (SELECT id FROM invoices WHERE user_id = auth.uid()));

DROP POLICY IF EXISTS "distributors_own" ON distributors;
CREATE POLICY "distributors_own" ON distributors USING (auth.uid() = user_id);

DROP POLICY IF EXISTS "purchases_own" ON purchases;
CREATE POLICY "purchases_own" ON purchases USING (auth.uid() = user_id);

DROP POLICY IF EXISTS "purchase_items_own" ON purchase_items;
CREATE POLICY "purchase_items_own" ON purchase_items
  USING (purchase_id IN (SELECT id FROM purchases WHERE user_id = auth.uid()));

DROP POLICY IF EXISTS "credit_ledger_own" ON credit_ledger;
CREATE POLICY "credit_ledger_own" ON credit_ledger USING (auth.uid() = user_id);

-- ================================================================
-- 12. TRIGGER — Auto-create user_profile on signup
-- ================================================================
CREATE OR REPLACE FUNCTION handle_new_user()
RETURNS TRIGGER LANGUAGE PLPGSQL SECURITY DEFINER AS $$
DECLARE
  is_exempt BOOLEAN;
BEGIN
  is_exempt := NEW.email = 'karanarora5456@gmail.com';
  INSERT INTO user_profiles (
    id, email, owner_name, pharmacy_name,
    plan, subscription_status, drug_license_status,
    invoice_count_month, invoice_reset_date
  ) VALUES (
    NEW.id,
    NEW.email,
    COALESCE(NEW.raw_user_meta_data->>'full_name', ''),
    COALESCE(NEW.raw_user_meta_data->>'shop_name', ''),
    CASE WHEN is_exempt THEN 'unlimited' ELSE 'free' END,
    CASE WHEN is_exempt THEN 'active' ELSE 'inactive' END,
    CASE WHEN is_exempt THEN 'exempt' ELSE 'pending' END,
    0,
    CURRENT_DATE
  ) ON CONFLICT (id) DO NOTHING;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS on_auth_user_created ON auth.users;
CREATE TRIGGER on_auth_user_created
  AFTER INSERT ON auth.users
  FOR EACH ROW EXECUTE PROCEDURE handle_new_user();

-- ================================================================
-- 13. FUNCTION — Check invoice limit
-- ================================================================
CREATE OR REPLACE FUNCTION check_invoice_limit(p_user_id UUID)
RETURNS BOOLEAN LANGUAGE PLPGSQL SECURITY DEFINER AS $$
DECLARE
  v_plan   TEXT;
  v_count  INTEGER;
  v_reset  DATE;
BEGIN
  SELECT plan, invoice_count_month, invoice_reset_date
  INTO v_plan, v_count, v_reset
  FROM user_profiles WHERE id = p_user_id;

  IF NOT FOUND THEN RETURN TRUE; END IF;
  IF v_plan IN ('pro','unlimited') THEN RETURN TRUE; END IF;

  -- Reset counter on new month
  IF v_reset IS NULL OR v_reset < DATE_TRUNC('month', CURRENT_DATE) THEN
    UPDATE user_profiles
    SET invoice_count_month = 0, invoice_reset_date = CURRENT_DATE
    WHERE id = p_user_id;
    RETURN TRUE;
  END IF;

  RETURN v_count < 10;
END;
$$;

-- ================================================================
-- 14. FUNCTION — Deduct AI credit (atomic, with rate limit)
-- ================================================================
CREATE OR REPLACE FUNCTION deduct_ai_credit(p_user_id UUID, p_image_hash TEXT)
RETURNS TEXT LANGUAGE PLPGSQL SECURITY DEFINER AS $$
DECLARE
  v_plan     TEXT;
  v_credits  ai_credits%ROWTYPE;
  v_rate     INTEGER;
BEGIN
  SELECT plan INTO v_plan FROM user_profiles WHERE id = p_user_id;
  IF v_plan = 'unlimited' THEN RETURN 'ok'; END IF;

  -- Check duplicate image hash (last 24h)
  IF EXISTS (
    SELECT 1 FROM ai_usage_log
    WHERE user_id = p_user_id AND image_hash = p_image_hash
      AND created_at > NOW() - INTERVAL '24 hours'
      AND status = 'success'
  ) THEN RETURN 'duplicate'; END IF;

  -- Check rate limit (20/hour)
  SELECT COUNT(*) INTO v_rate FROM ai_usage_log
  WHERE user_id = p_user_id
    AND created_at > NOW() - INTERVAL '1 hour'
    AND status = 'success';
  IF v_rate >= 20 THEN RETURN 'rate_limited'; END IF;

  -- Find a pack with remaining credits
  SELECT * INTO v_credits FROM ai_credits
  WHERE user_id = p_user_id
    AND (total_credits - used_credits) > 0
    AND (expiry_date IS NULL OR expiry_date > NOW())
  ORDER BY expiry_date ASC NULLS LAST
  LIMIT 1 FOR UPDATE;

  IF NOT FOUND THEN RETURN 'no_credits'; END IF;

  UPDATE ai_credits
  SET used_credits = used_credits + 1
  WHERE id = v_credits.id;

  RETURN 'ok';
END;
$$;

-- ================================================================
-- 15. SEED PROMO CODES
-- ================================================================
INSERT INTO promo_codes (code, plan_type, discount_percent, max_usage, active, expiry_date)
VALUES
  ('LAUNCH50', 'pro',  50, 100, true, NOW() + INTERVAL '90 days'),
  ('FIRST100', 'pro', 100,  50, true, NOW() + INTERVAL '30 days'),
  ('AI25',     '',    25,  200, true, NOW() + INTERVAL '60 days')
ON CONFLICT (code) DO NOTHING;

-- ================================================================
-- 16. SEED MEDICINE ALIASES
-- ================================================================
INSERT INTO medicine_alias (canonical_name, alias_name) VALUES
  ('DOLO 650',      'DOLO650'),
  ('DOLO 650',      'DOLO-650'),
  ('DOLO 650',      'DOLO 650MG'),
  ('PARACETAMOL',   'PCM'),
  ('PARACETAMOL',   'CROCIN'),
  ('AMOXICILLIN',   'AMOX'),
  ('PANTOPRAZOLE',  'PAN-40'),
  ('PANTOPRAZOLE',  'PANTOP'),
  ('METFORMIN',     'GLYCOMET'),
  ('AZITHROMYCIN',  'AZEE'),
  ('CETIRIZINE',    'CETZINE'),
  ('OMEPRAZOLE',    'OMEZ'),
  ('ATORVASTATIN',  'STORVAS'),
  ('IBUPROFEN',     'BRUFEN'),
  ('ASPIRIN',       'ECOSPRIN')
ON CONFLICT (alias_name) DO NOTHING;

-- ================================================================
-- 17. STORAGE BUCKET (run separately if bucket doesn't exist)
-- ================================================================
-- Go to Supabase Dashboard → Storage → New Bucket
-- Name: drug_licenses  |  Private: YES
--
-- Or uncomment and run:
-- INSERT INTO storage.buckets (id, name, public)
-- VALUES ('drug_licenses', 'drug_licenses', false)
-- ON CONFLICT DO NOTHING;

SELECT 'Schema created successfully ✓' AS status;
