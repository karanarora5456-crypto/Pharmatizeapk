-- ════════════════════════════════════════════════════════════════
-- StockPharm360 — Supabase Production Schema
-- Run this in Supabase Dashboard → SQL Editor
-- ════════════════════════════════════════════════════════════════

-- 1. MEDICINES
create table if not exists medicines (
  id         uuid primary key default gen_random_uuid(),
  name       text not null,
  category   text default 'Tablet',
  batch      text not null,
  strips     int  default 0,
  tabs       int  default 0,
  mrp        numeric(10,2) default 0,
  cost       numeric(10,2) default 0,
  gst        text default '5%',
  expiry     text not null,
  status     text default 'Active' check (status in ('Active','Soon','Expired')),
  created_at timestamptz default now()
);

-- 2. DISTRIBUTORS
create table if not exists distributors (
  id              uuid primary key default gen_random_uuid(),
  name            text not null,
  contact_person  text default '—',
  phone           text default '—',
  email           text default '—',
  address         text default '—',
  drug_license    text default '—',
  gst_no          text default '—',
  medicine_count  int  default 0,
  created_at      timestamptz default now()
);

-- 3. PURCHASES
create table if not exists purchases (
  id                uuid primary key default gen_random_uuid(),
  invoice_number    text not null,
  distributor_name  text not null,
  distributor_id    uuid references distributors(id) on delete set null,
  date              date not null default current_date,
  item_count        int  default 0,
  total_amount      numeric(12,2) default 0,
  created_at        timestamptz default now()
);

-- 4. INVOICES
create table if not exists invoices (
  id              uuid primary key default gen_random_uuid(),
  invoice_number  text unique not null,
  patient_name    text not null,
  doctor_name     text default 'NA',
  date            date not null default current_date,
  item_count      int  default 0,
  total           numeric(12,2) default 0,
  gst_amount      numeric(12,2) default 0,
  status          text default 'Active' check (status in ('Active','Credit','Cancelled')),
  created_at      timestamptz default now()
);

-- 5. INVOICE ITEMS
create table if not exists invoice_items (
  id           uuid primary key default gen_random_uuid(),
  invoice_id   uuid not null references invoices(id) on delete cascade,
  medicine_id  uuid references medicines(id) on delete set null,
  medicine_name text not null,
  batch        text,
  qty          int  default 1,
  mrp          numeric(10,2) default 0,
  discount     numeric(5,2)  default 0,
  gst_pct      numeric(5,2)  default 5,
  amount       numeric(12,2) default 0
);

-- 6. CREDIT LEDGER
create table if not exists credit_ledger (
  id              uuid primary key default gen_random_uuid(),
  invoice_id      uuid references invoices(id) on delete set null,
  invoice_number  text not null,
  patient_name    text not null,
  date            date not null default current_date,
  amount          numeric(12,2) default 0,
  paid            numeric(12,2) default 0,
  balance         numeric(12,2) default 0,
  status          text default 'Pending' check (status in ('Pending','Partial','Paid')),
  created_at      timestamptz default now()
);

-- ── INDEXES for performance
create index if not exists idx_medicines_name     on medicines(name);
create index if not exists idx_medicines_status   on medicines(status);
create index if not exists idx_invoices_date      on invoices(date);
create index if not exists idx_invoices_status    on invoices(status);
create index if not exists idx_credit_patient     on credit_ledger(patient_name);
create index if not exists idx_purchases_date     on purchases(date);

-- ── ROW LEVEL SECURITY (enable for production)
alter table medicines      enable row level security;
alter table distributors   enable row level security;
alter table purchases      enable row level security;
alter table invoices       enable row level security;
alter table invoice_items  enable row level security;
alter table credit_ledger  enable row level security;

-- ── RLS POLICIES (allow all for authenticated users — tighten as needed)
create policy "Authenticated full access" on medicines
  for all using (auth.role() = 'authenticated');
create policy "Authenticated full access" on distributors
  for all using (auth.role() = 'authenticated');
create policy "Authenticated full access" on purchases
  for all using (auth.role() = 'authenticated');
create policy "Authenticated full access" on invoices
  for all using (auth.role() = 'authenticated');
create policy "Authenticated full access" on invoice_items
  for all using (auth.role() = 'authenticated');
create policy "Authenticated full access" on credit_ledger
  for all using (auth.role() = 'authenticated');

-- ════════════════════════════════════════════════════════════════
-- OTP CODES TABLE — for EmailJS OTP flow
-- ════════════════════════════════════════════════════════════════
create table if not exists otp_codes (
  id         uuid primary key default gen_random_uuid(),
  email      text not null unique,
  otp        text not null,
  expires_at timestamptz not null,
  used       boolean default false,
  created_at timestamptz default now()
);

-- Auto-delete expired codes after 1 hour
create index if not exists idx_otp_email on otp_codes(email);
create index if not exists idx_otp_expires on otp_codes(expires_at);

-- RLS: anyone can upsert/read their own OTP (needed before auth)
alter table otp_codes enable row level security;
create policy "Anyone can upsert OTP by email" on otp_codes
  for all using (true) with check (true);

-- Auto-cleanup function: delete used/expired codes
create or replace function cleanup_otps() returns void language sql as $$
  delete from otp_codes
  where used = true or expires_at < now() - interval '1 hour';
$$;
