-- ════════════════════════════════════════════════════════════════
-- StockPharm360 — Subscription & Payments Schema
-- Run AFTER the base schema (supabase_schema.sql)
-- ════════════════════════════════════════════════════════════════

-- ── 1. EXTEND users profile table ────────────────────────────
create table if not exists user_profiles (
  id                   uuid primary key references auth.users(id) on delete cascade,
  pharmacy_name        text,
  owner_name           text,
  email                text unique,
  drug_license_number  text,
  drug_license_image   text,
  drug_license_status  text default 'pending' check (drug_license_status in ('pending','verified','mismatch','exempt')),
  plan                 text default 'free' check (plan in ('free','pro','unlimited')),
  subscription_status  text default 'inactive' check (subscription_status in ('active','inactive','expired','cancelled')),
  subscription_end     timestamptz,
  role                 text default 'user' check (role in ('user','admin')),
  invoice_count_month  int  default 0,
  invoice_reset_date   date default current_date,
  created_at           timestamptz default now(),
  updated_at           timestamptz default now()
);

-- ── 2. SUBSCRIPTIONS ─────────────────────────────────────────
create table if not exists subscriptions (
  id         uuid primary key default gen_random_uuid(),
  user_id    uuid not null references auth.users(id) on delete cascade,
  plan_type  text not null check (plan_type in ('free','pro','unlimited')),
  start_date timestamptz default now(),
  end_date   timestamptz,
  status     text default 'active' check (status in ('active','expired','cancelled')),
  created_at timestamptz default now()
);

-- ── 3. AI CREDITS ─────────────────────────────────────────────
create table if not exists ai_credits (
  id            uuid primary key default gen_random_uuid(),
  user_id       uuid not null references auth.users(id) on delete cascade,
  total_credits int  default 0,
  used_credits  int  default 0,
  expiry_date   timestamptz,
  pack_name     text,
  created_at    timestamptz default now()
);

-- ── 4. AI USAGE LOG ───────────────────────────────────────────
create table if not exists ai_usage_log (
  id           uuid primary key default gen_random_uuid(),
  user_id      uuid not null references auth.users(id) on delete cascade,
  invoice_id   uuid,
  image_hash   text,
  status       text check (status in ('success','failed','duplicate','rate_limited')),
  credits_used int  default 1,
  created_at   timestamptz default now()
);

-- ── 5. PAYMENTS ───────────────────────────────────────────────
create table if not exists payments (
  id                   uuid primary key default gen_random_uuid(),
  user_id              uuid not null references auth.users(id) on delete cascade,
  amount               numeric(10,2) not null,
  plan                 text,
  ai_pack              text,
  status               text default 'pending' check (status in ('pending','success','failed','refunded')),
  razorpay_order_id    text,
  razorpay_payment_id  text,
  razorpay_signature   text,
  promo_code           text,
  discount_amount      numeric(10,2) default 0,
  created_at           timestamptz default now()
);

-- ── 6. PROMO CODES ────────────────────────────────────────────
create table if not exists promo_codes (
  id               uuid primary key default gen_random_uuid(),
  code             text unique not null,
  plan_type        text,
  discount_percent int  not null check (discount_percent between 1 and 100),
  max_usage        int  default 1,
  current_usage    int  default 0,
  expiry_date      timestamptz,
  active           boolean default true,
  created_at       timestamptz default now()
);

-- ── 7. PROMO USAGE (one-use-per-user enforcement) ─────────────
create table if not exists promo_usage (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null references auth.users(id) on delete cascade,
  promo_code  text not null references promo_codes(code) on delete cascade,
  used_at     timestamptz default now(),
  unique(user_id, promo_code)
);

-- ── 8. MEDICINE ALIAS ─────────────────────────────────────────
create table if not exists medicine_alias (
  id             uuid primary key default gen_random_uuid(),
  canonical_name text not null,
  alias_name     text not null unique,
  created_at     timestamptz default now()
);

-- ── 9. MIGRATION JOBS ─────────────────────────────────────────
create table if not exists migration_jobs (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null references auth.users(id) on delete cascade,
  source_type text,
  file_url    text,
  status      text default 'pending' check (status in ('pending','processing','done','failed')),
  created_at  timestamptz default now()
);

-- ── 10. AI RATE LIMIT TABLE ───────────────────────────────────
create table if not exists ai_rate_limits (
  user_id      uuid primary key references auth.users(id) on delete cascade,
  hourly_count int  default 0,
  window_start timestamptz default now()
);

-- ── INDEXES ───────────────────────────────────────────────────
create index if not exists idx_user_profiles_email   on user_profiles(email);
create index if not exists idx_user_profiles_plan    on user_profiles(plan);
create index if not exists idx_subscriptions_user    on subscriptions(user_id);
create index if not exists idx_ai_credits_user       on ai_credits(user_id);
create index if not exists idx_ai_usage_user         on ai_usage_log(user_id);
create index if not exists idx_ai_usage_hash         on ai_usage_log(image_hash);
create index if not exists idx_payments_user         on payments(user_id);
create index if not exists idx_promo_code            on promo_codes(code);
create index if not exists idx_medicine_alias_name   on medicine_alias(alias_name);
create index if not exists idx_medicine_canonical    on medicine_alias(canonical_name);

-- ── RLS ───────────────────────────────────────────────────────
alter table user_profiles    enable row level security;
alter table subscriptions    enable row level security;
alter table ai_credits       enable row level security;
alter table ai_usage_log     enable row level security;
alter table payments         enable row level security;
alter table promo_codes      enable row level security;
alter table promo_usage      enable row level security;
alter table medicine_alias   enable row level security;
alter table migration_jobs   enable row level security;
alter table ai_rate_limits   enable row level security;

-- User can only see/edit their own data
create policy "own_profile"       on user_profiles  for all using (auth.uid() = id);
create policy "own_subscriptions" on subscriptions  for all using (auth.uid() = user_id);
create policy "own_credits"       on ai_credits     for all using (auth.uid() = user_id);
create policy "own_ai_usage"      on ai_usage_log   for all using (auth.uid() = user_id);
create policy "own_payments"      on payments       for all using (auth.uid() = user_id);
create policy "own_migrations"    on migration_jobs for all using (auth.uid() = user_id);
create policy "own_rate_limit"    on ai_rate_limits for all using (auth.uid() = user_id);
-- Promo codes are public readable, usage is own-only
create policy "read_promos"       on promo_codes    for select using (true);
create policy "own_promo_usage"   on promo_usage    for all using (auth.uid() = user_id);
-- Medicine alias is public readable
create policy "read_aliases"      on medicine_alias for select using (true);

-- ── SEED: Default promo codes ─────────────────────────────────
insert into promo_codes (code, plan_type, discount_percent, max_usage, expiry_date) values
  ('LAUNCH50',  'pro',  50, 100, now() + interval '90 days'),
  ('FIRST100',  'pro', 100,  50, now() + interval '30 days'),
  ('AI25',      null,   25, 200, now() + interval '60 days')
on conflict (code) do nothing;

-- ── SEED: Common medicine aliases ─────────────────────────────
insert into medicine_alias (canonical_name, alias_name) values
  ('DOLO 650',         'DOLO650'),
  ('DOLO 650',         'DOLO-650'),
  ('DOLO 650',         'DOLO 650MG'),
  ('DOLO 650',         'DOLIPRANE 650'),
  ('PARACETAMOL 500',  'PCM 500'),
  ('PARACETAMOL 500',  'CALPOL 500'),
  ('PARACETAMOL 500',  'PARA 500'),
  ('AZITHROMYCIN 500', 'AZEE 500'),
  ('AZITHROMYCIN 500', 'AZITHRAL 500'),
  ('AZITHROMYCIN 500', 'ZITHROMAX 500'),
  ('AMOXICILLIN 500',  'AMOX 500'),
  ('AMOXICILLIN 500',  'MOXIKIND 500'),
  ('CETIRIZINE 10',    'CETZINE 10'),
  ('CETIRIZINE 10',    'CTZ 10'),
  ('OMEPRAZOLE 20',    'OMEZ 20'),
  ('OMEPRAZOLE 20',    'PRILOSEC 20'),
  ('METFORMIN 500',    'GLUCOPHAGE 500'),
  ('METFORMIN 500',    'GLYCOMET 500'),
  ('ATORVASTATIN 10',  'ATORVA 10'),
  ('ATORVASTATIN 10',  'LIPITOR 10')
on conflict (alias_name) do nothing;

-- ── EXEMPT ACCOUNT: karanarora5456@gmail.com ──────────────────
-- This runs after auth user exists. Re-run manually after first login.
-- UPDATE user_profiles SET plan='unlimited', subscription_status='active',
-- subscription_end='2099-12-31', drug_license_status='exempt', role='admin'
-- WHERE email='karanarora5456@gmail.com';

-- ── FUNCTION: Auto-create profile on signup ───────────────────
create or replace function handle_new_user()
returns trigger language plpgsql security definer as $$
begin
  insert into user_profiles (id, email, plan, subscription_status)
  values (
    new.id,
    new.email,
    case when new.email = 'karanarora5456@gmail.com' then 'unlimited' else 'free' end,
    case when new.email = 'karanarora5456@gmail.com' then 'active' else 'inactive' end
  )
  on conflict (id) do nothing;
  return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row execute procedure handle_new_user();

-- ── FUNCTION: Check & reset monthly invoice count ─────────────
create or replace function check_invoice_limit(p_user_id uuid)
returns boolean language plpgsql security definer as $$
declare
  v_plan text;
  v_count int;
  v_reset date;
  v_limit int := 30;
begin
  select plan, invoice_count_month, invoice_reset_date
  into v_plan, v_count, v_reset
  from user_profiles where id = p_user_id;

  -- Reset counter monthly
  if v_reset < date_trunc('month', current_date) then
    update user_profiles set invoice_count_month=0, invoice_reset_date=current_date where id=p_user_id;
    v_count := 0;
  end if;

  -- Unlimited and pro have no invoice limit
  if v_plan in ('pro','unlimited') then return true; end if;

  -- Free: max 30/month
  return v_count < v_limit;
end;
$$;

-- ── FUNCTION: Deduct AI credit (server-side safe) ─────────────
create or replace function deduct_ai_credit(p_user_id uuid, p_image_hash text)
returns text language plpgsql security definer as $$
declare
  v_plan     text;
  v_credits  int;
  v_used     int;
  v_expiry   timestamptz;
  v_credit_id uuid;
  v_hourly   int;
  v_window   timestamptz;
begin
  -- Exempt check
  select plan into v_plan from user_profiles where id = p_user_id;
  if v_plan = 'unlimited' then return 'ok'; end if;

  -- Rate limit: 20/hour
  select hourly_count, window_start into v_hourly, v_window
  from ai_rate_limits where user_id = p_user_id;

  if found then
    if v_window > now() - interval '1 hour' then
      if v_hourly >= 20 then return 'rate_limited'; end if;
      update ai_rate_limits set hourly_count = hourly_count + 1 where user_id = p_user_id;
    else
      update ai_rate_limits set hourly_count=1, window_start=now() where user_id = p_user_id;
    end if;
  else
    insert into ai_rate_limits (user_id, hourly_count, window_start) values (p_user_id, 1, now());
  end if;

  -- Duplicate check
  if exists (select 1 from ai_usage_log where user_id=p_user_id and image_hash=p_image_hash and status='success') then
    return 'duplicate';
  end if;

  -- Find valid credit pack
  select id, total_credits, used_credits, expiry_date into v_credit_id, v_credits, v_used, v_expiry
  from ai_credits
  where user_id=p_user_id and expiry_date > now() and (total_credits - used_credits) > 0
  order by expiry_date asc limit 1;

  if not found then return 'no_credits'; end if;

  -- Deduct
  update ai_credits set used_credits = used_credits + 1 where id = v_credit_id;
  return 'ok';
end;
$$;

-- ── FUNCTION: Increment invoice count ─────────────────────────
create or replace function increment_invoice_count(p_user_id uuid)
returns void language plpgsql security definer as $$
begin
  update user_profiles
  set invoice_count_month = coalesce(invoice_count_month, 0) + 1
  where id = p_user_id;
end;
$$;

-- ── Supabase Storage Bucket for licenses ──────────────────────
-- Run manually in Dashboard → Storage → Create bucket
-- Name: drug_licenses
-- Public: false (private)
-- Allowed MIME: image/jpeg, image/png, image/webp

-- ── Add missing columns to user_profiles (run if upgrading) ──
ALTER TABLE user_profiles ADD COLUMN IF NOT EXISTS invoice_reset_date DATE DEFAULT CURRENT_DATE;
ALTER TABLE user_profiles ADD COLUMN IF NOT EXISTS address TEXT DEFAULT '';
ALTER TABLE user_profiles ADD COLUMN IF NOT EXISTS gst_number TEXT DEFAULT '';
ALTER TABLE user_profiles ADD COLUMN IF NOT EXISTS updated_at TIMESTAMPTZ DEFAULT NOW();

-- ── Fix RLS on otp_codes to allow unauthenticated upsert ──────
DROP POLICY IF EXISTS "Anyone can upsert OTP by email" ON otp_codes;
CREATE POLICY "Public OTP write" ON otp_codes
  FOR INSERT WITH CHECK (true);
CREATE POLICY "Public OTP read by email" ON otp_codes
  FOR SELECT USING (true);
CREATE POLICY "Public OTP update" ON otp_codes
  FOR UPDATE USING (true);

-- ── Ensure user_profiles has open insert for new signups ──────
DROP POLICY IF EXISTS "own_profile" ON user_profiles;
CREATE POLICY "own_profile_select" ON user_profiles
  FOR SELECT USING (auth.uid() = id);
CREATE POLICY "own_profile_insert" ON user_profiles
  FOR INSERT WITH CHECK (auth.uid() = id);
CREATE POLICY "own_profile_update" ON user_profiles
  FOR UPDATE USING (auth.uid() = id);

-- ── Add invoice_reset_date to check_invoice_limit function ────
CREATE OR REPLACE FUNCTION check_invoice_limit(p_user_id UUID)
RETURNS BOOLEAN LANGUAGE PLPGSQL SECURITY DEFINER AS $$
DECLARE
  v_plan TEXT;
  v_count INT;
  v_reset DATE;
BEGIN
  SELECT plan, invoice_count_month, invoice_reset_date
  INTO v_plan, v_count, v_reset
  FROM user_profiles WHERE id = p_user_id;

  IF NOT FOUND THEN RETURN TRUE; END IF;
  IF v_plan IN ('pro','unlimited') THEN RETURN TRUE; END IF;

  -- Reset monthly
  IF v_reset IS NULL OR v_reset < DATE_TRUNC('month', CURRENT_DATE) THEN
    UPDATE user_profiles
    SET invoice_count_month = 0, invoice_reset_date = CURRENT_DATE
    WHERE id = p_user_id;
    RETURN TRUE;
  END IF;

  RETURN v_count < 10;
END;
$$;
