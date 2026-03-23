-- ================================================================
-- FIX FOR EXISTING ACCOUNTS
-- Run this in Supabase SQL Editor if you had accounts before
-- the user_profiles table was created
-- ================================================================

-- Backfill user_profiles for all existing auth.users who don't have a profile yet
INSERT INTO user_profiles (
  id, email, owner_name, pharmacy_name,
  plan, subscription_status, drug_license_status,
  invoice_count_month, invoice_reset_date
)
SELECT
  u.id,
  u.email,
  COALESCE(u.raw_user_meta_data->>'full_name', ''),
  COALESCE(u.raw_user_meta_data->>'shop_name', 'My Pharmacy'),
  CASE WHEN u.email = 'karanarora5456@gmail.com' THEN 'unlimited' ELSE 'free' END,
  CASE WHEN u.email = 'karanarora5456@gmail.com' THEN 'active' ELSE 'inactive' END,
  CASE WHEN u.email = 'karanarora5456@gmail.com' THEN 'exempt' ELSE 'pending' END,
  0,
  CURRENT_DATE
FROM auth.users u
WHERE NOT EXISTS (
  SELECT 1 FROM user_profiles p WHERE p.id = u.id
)
ON CONFLICT (id) DO NOTHING;

-- Check how many profiles were created
SELECT 
  COUNT(*) as total_profiles,
  COUNT(*) FILTER (WHERE plan = 'free') as free_accounts,
  COUNT(*) FILTER (WHERE plan = 'unlimited') as unlimited_accounts
FROM user_profiles;

SELECT 'Existing accounts fixed ✓' AS status;
