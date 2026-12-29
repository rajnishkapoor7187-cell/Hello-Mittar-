/*
# HELLO MITTAR — future-ready payment architecture (payments disabled by default)

1. New tables
- `payment_settings` — single configuration row (id = 1): payments_enabled (default FALSE), active_provider_key, qr_code_url, monthly_price_npr (default 10), subscription_days (default 30), environment ('off' | 'test' | 'live'), timestamps.
- `payment_providers` — provider registry seeded with esewa, khalti, fonepay, bank_transfer, qr_manual. Holds is_enabled, environment, and a credentials jsonb column that stays empty until the owner adds real credentials in the future.
- `subscription_plans` — seeded with the monthly plan: NPR 10 for 30 days.
- `payment_transactions` — customer payment requests: user, provider, NPR amount, customer reference, status ('pending' | 'verified' | 'rejected'), optional proof path, verified_by / verified_at / rejection_reason.
- `user_subscriptions` — granted messaging-access windows (starts_at, expires_at, status active/expired) tied to a verified transaction. A unique partial index guarantees a user can never hold two active subscriptions.
- `payment_verifications` — record of every verification decision on a transaction.
- `access_pins` — unique, single-use activation PINs generated manually by the owner against a verified transaction. Status ('unused' | 'used' | 'revoked'), expires_at, used_by / used_at.
- `payment_audit_logs` — append-only trail of every privileged payment action (actor, action, details).

2. Security
- Row Level Security is enabled on every new table.
- Ordinary authenticated users may only SELECT their own `payment_transactions` and `user_subscriptions` rows, and only through narrowed column grants.
- `payment_settings`, `payment_providers`, `access_pins`, `payment_verifications`, and `payment_audit_logs` are visible only to accounts whose protected JWT app metadata carries `role = owner`. No INSERT, UPDATE, or DELETE grants are given to users on any payment table: every write goes through a SECURITY DEFINER function that derives the actor from `auth.uid()`.
- Every owner function re-checks `auth.jwt() -> 'app_metadata' ->> 'role' = 'owner'` inside the function; the browser cannot grant itself owner access.
- PIN activation claims the PIN atomically in a single UPDATE ... WHERE status = 'unused' ... RETURNING statement, so a PIN can never be used twice even with concurrent attempts.
- Provider credentials are written only through `set_provider_config` and are never returned by any function or table grant.
- All functions set a fixed search_path, and EXECUTE is revoked from PUBLIC and anon.

3. Behavior while payments are disabled
- `payment_settings.payments_enabled` starts FALSE: `get_messaging_access_status()` returns 'PAYMENT_SETUP_REQUIRED' and the app shows a "payments coming soon" notice. No fake transaction, QR checkout, or simulated success exists anywhere.
- Existing messaging keeps working exactly as today: this migration does NOT change any messaging policy. The messaging gate will be switched on only when the owner enables real payments in the future.
- No subscription can ever be created without a verified payment AND an owner-generated PIN being redeemed.

4. Important notes
- Amounts and durations are always read server-side from `payment_settings`; the client cannot dictate a price.
- Payment screenshots are never accepted as proof of payment and can never activate access.
- No real gateway (eSewa, Khalti, Fonepay, bank) is connected. Provider rows are placeholders with empty credential stores, ready for future configuration without a rebuild.
*/

-- ============ 1. TABLES ============

CREATE TABLE IF NOT EXISTS public.payment_settings (
  id integer PRIMARY KEY DEFAULT 1 CHECK (id = 1),
  payments_enabled boolean NOT NULL DEFAULT false,
  active_provider_key text,
  qr_code_url text,
  monthly_price_npr numeric(10,2) NOT NULL DEFAULT 10.00 CHECK (monthly_price_npr >= 1 AND monthly_price_npr <= 10000),
  subscription_days integer NOT NULL DEFAULT 30 CHECK (subscription_days >= 1 AND subscription_days <= 365),
  environment text NOT NULL DEFAULT 'off' CHECK (environment IN ('off', 'test', 'live')),
  updated_by uuid REFERENCES auth.users(id),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

INSERT INTO public.payment_settings (id) VALUES (1) ON CONFLICT (id) DO NOTHING;

CREATE TABLE IF NOT EXISTS public.payment_providers (
  id text PRIMARY KEY,
  display_name text NOT NULL,
  is_enabled boolean NOT NULL DEFAULT false,
  environment text NOT NULL DEFAULT 'test' CHECK (environment IN ('test', 'live')),
  credentials jsonb NOT NULL DEFAULT '{}'::jsonb,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

INSERT INTO public.payment_providers (id, display_name) VALUES
  ('esewa', 'eSewa'),
  ('khalti', 'Khalti'),
  ('fonepay', 'Fonepay'),
  ('bank_transfer', 'Bank Transfer Gateway'),
  ('qr_manual', 'QR Payment (manual verification)')
ON CONFLICT (id) DO NOTHING;

CREATE TABLE IF NOT EXISTS public.subscription_plans (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  code text UNIQUE NOT NULL,
  name text NOT NULL,
  price_npr numeric(10,2) NOT NULL CHECK (price_npr >= 0),
  duration_days integer NOT NULL CHECK (duration_days >= 1),
  is_active boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now()
);

INSERT INTO public.subscription_plans (code, name, price_npr, duration_days)
VALUES ('monthly_messaging', 'Monthly messaging access', 10.00, 30)
ON CONFLICT (code) DO NOTHING;

CREATE TABLE IF NOT EXISTS public.payment_transactions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  plan_id uuid REFERENCES public.subscription_plans(id),
  provider_key text NOT NULL REFERENCES public.payment_providers(id),
  amount_npr numeric(10,2) NOT NULL CHECK (amount_npr >= 0),
  customer_reference text NOT NULL,
  proof_path text,
  status text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'verified', 'rejected')),
  verified_by uuid REFERENCES auth.users(id),
  verified_at timestamptz,
  rejection_reason text,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS payment_transactions_user_idx ON public.payment_transactions (user_id, created_at DESC);
CREATE INDEX IF NOT EXISTS payment_transactions_status_idx ON public.payment_transactions (status, created_at DESC);

CREATE TABLE IF NOT EXISTS public.user_subscriptions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  transaction_id uuid NOT NULL REFERENCES public.payment_transactions(id) ON DELETE CASCADE,
  starts_at timestamptz NOT NULL DEFAULT now(),
  expires_at timestamptz NOT NULL,
  status text NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'expired')),
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE UNIQUE INDEX IF NOT EXISTS user_subscriptions_one_active
  ON public.user_subscriptions (user_id) WHERE status = 'active';

CREATE TABLE IF NOT EXISTS public.payment_verifications (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  transaction_id uuid NOT NULL REFERENCES public.payment_transactions(id) ON DELETE CASCADE,
  method text NOT NULL DEFAULT 'owner_review' CHECK (method IN ('owner_review', 'provider_webhook')),
  outcome text NOT NULL CHECK (outcome IN ('verified', 'rejected')),
  note text,
  verified_by uuid REFERENCES auth.users(id),
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.access_pins (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  pin text UNIQUE NOT NULL,
  transaction_id uuid NOT NULL REFERENCES public.payment_transactions(id) ON DELETE CASCADE,
  generated_by uuid REFERENCES auth.users(id),
  status text NOT NULL DEFAULT 'unused' CHECK (status IN ('unused', 'used', 'revoked')),
  used_by uuid REFERENCES auth.users(id),
  used_at timestamptz,
  expires_at timestamptz NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS access_pins_transaction_idx ON public.access_pins (transaction_id);

CREATE TABLE IF NOT EXISTS public.payment_audit_logs (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  actor_id uuid REFERENCES auth.users(id),
  action text NOT NULL,
  details jsonb NOT NULL DEFAULT '{}'::jsonb,
  created_at timestamptz NOT NULL DEFAULT now()
);

-- ============ 2. RLS ============

ALTER TABLE public.payment_settings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.payment_providers ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.subscription_plans ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.payment_transactions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.user_subscriptions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.payment_verifications ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.access_pins ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.payment_audit_logs ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "settings_owner_read" ON public.payment_settings;
CREATE POLICY "settings_owner_read" ON public.payment_settings FOR SELECT TO authenticated
  USING (COALESCE(auth.jwt() -> 'app_metadata' ->> 'role', '') = 'owner');

DROP POLICY IF EXISTS "providers_owner_read" ON public.payment_providers;
CREATE POLICY "providers_owner_read" ON public.payment_providers FOR SELECT TO authenticated
  USING (COALESCE(auth.jwt() -> 'app_metadata' ->> 'role', '') = 'owner');

DROP POLICY IF EXISTS "plans_owner_read" ON public.subscription_plans;
CREATE POLICY "plans_owner_read" ON public.subscription_plans FOR SELECT TO authenticated
  USING (COALESCE(auth.jwt() -> 'app_metadata' ->> 'role', '') = 'owner');

DROP POLICY IF EXISTS "transactions_select_own_or_owner" ON public.payment_transactions;
CREATE POLICY "transactions_select_own_or_owner" ON public.payment_transactions FOR SELECT TO authenticated
  USING (
    user_id = auth.uid()
    OR COALESCE(auth.jwt() -> 'app_metadata' ->> 'role', '') = 'owner'
  );

DROP POLICY IF EXISTS "subscriptions_select_own_or_owner" ON public.user_subscriptions;
CREATE POLICY "subscriptions_select_own_or_owner" ON public.user_subscriptions FOR SELECT TO authenticated
  USING (
    user_id = auth.uid()
    OR COALESCE(auth.jwt() -> 'app_metadata' ->> 'role', '') = 'owner'
  );

DROP POLICY IF EXISTS "verifications_owner_read" ON public.payment_verifications;
CREATE POLICY "verifications_owner_read" ON public.payment_verifications FOR SELECT TO authenticated
  USING (COALESCE(auth.jwt() -> 'app_metadata' ->> 'role', '') = 'owner');

DROP POLICY IF EXISTS "pins_owner_read" ON public.access_pins;
CREATE POLICY "pins_owner_read" ON public.access_pins FOR SELECT TO authenticated
  USING (COALESCE(auth.jwt() -> 'app_metadata' ->> 'role', '') = 'owner');

DROP POLICY IF EXISTS "audit_owner_read" ON public.payment_audit_logs;
CREATE POLICY "audit_owner_read" ON public.payment_audit_logs FOR SELECT TO authenticated
  USING (COALESCE(auth.jwt() -> 'app_metadata' ->> 'role', '') = 'owner');

-- ============ 3. GRANTS (least privilege) ============

GRANT SELECT (id, user_id, provider_key, amount_npr, customer_reference, status, rejection_reason, created_at, verified_at)
  ON public.payment_transactions TO authenticated;
GRANT SELECT (id, user_id, transaction_id, starts_at, expires_at, status, created_at)
  ON public.user_subscriptions TO authenticated;

GRANT SELECT ON public.payment_settings TO authenticated;
GRANT SELECT (id, display_name, is_enabled, environment, created_at, updated_at) ON public.payment_providers TO authenticated;
GRANT SELECT ON public.subscription_plans TO authenticated;
GRANT SELECT (id, transaction_id, status, used_by, used_at, expires_at, created_at, generated_by) ON public.access_pins TO authenticated;
GRANT SELECT ON public.payment_verifications TO authenticated;
GRANT SELECT ON public.payment_audit_logs TO authenticated;

-- ============ 4. USER-FACING FUNCTIONS ============

CREATE OR REPLACE FUNCTION public.get_messaging_access_status()
RETURNS TABLE (
  status text,
  expires_at timestamptz,
  monthly_price_npr numeric,
  subscription_days integer,
  payments_enabled boolean
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER SET search_path = public
AS $$
DECLARE
  v_settings public.payment_settings;
  v_subscription public.user_subscriptions;
BEGIN
  SELECT * INTO v_settings FROM public.payment_settings WHERE id = 1;

  SELECT * INTO v_subscription
  FROM public.user_subscriptions
  WHERE user_subscriptions.user_id = auth.uid()
    AND user_subscriptions.status = 'active'
    AND user_subscriptions.expires_at > now()
  ORDER BY user_subscriptions.expires_at DESC
  LIMIT 1;

  IF v_subscription.id IS NOT NULL THEN
    RETURN QUERY SELECT 'ACTIVE'::text, v_subscription.expires_at, v_settings.monthly_price_npr, v_settings.subscription_days, v_settings.payments_enabled;
  ELSIF v_settings.payments_enabled THEN
    RETURN QUERY SELECT 'PAYMENT_REQUIRED'::text, NULL::timestamptz, v_settings.monthly_price_npr, v_settings.subscription_days, v_settings.payments_enabled;
  ELSE
    RETURN QUERY SELECT 'PAYMENT_SETUP_REQUIRED'::text, NULL::timestamptz, v_settings.monthly_price_npr, v_settings.subscription_days, v_settings.payments_enabled;
  END IF;
END;
$$;

CREATE OR REPLACE FUNCTION public.request_messaging_access(p_provider_key text, p_reference text)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public
AS $$
DECLARE
  v_settings public.payment_settings;
  v_plan public.subscription_plans;
  v_provider public.payment_providers;
  v_clean_reference text := trim(p_reference);
  v_transaction_id uuid;
BEGIN
  SELECT * INTO v_settings FROM public.payment_settings WHERE id = 1;

  IF NOT v_settings.payments_enabled THEN
    RAISE EXCEPTION 'Messaging payments are not enabled yet. Please check back soon.';
  END IF;

  SELECT * INTO v_provider FROM public.payment_providers WHERE id = p_provider_key AND is_enabled;
  IF v_provider.id IS NULL THEN
    RAISE EXCEPTION 'That payment provider is not available.';
  END IF;

  IF v_clean_reference IS NULL OR length(v_clean_reference) < 4 OR length(v_clean_reference) > 100 THEN
    RAISE EXCEPTION 'Enter the payment reference from your provider (4 to 100 characters).';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.user_subscriptions
    WHERE user_subscriptions.user_id = auth.uid()
      AND user_subscriptions.status = 'active'
      AND user_subscriptions.expires_at > now()
  ) THEN
    RAISE EXCEPTION 'You already have active messaging access.';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.payment_transactions
    WHERE payment_transactions.user_id = auth.uid() AND payment_transactions.status = 'pending'
  ) THEN
    RAISE EXCEPTION 'You already have a payment awaiting verification.';
  END IF;

  SELECT * INTO v_plan FROM public.subscription_plans WHERE code = 'monthly_messaging' AND is_active LIMIT 1;
  IF v_plan.id IS NULL THEN
    RAISE EXCEPTION 'No subscription plan is available right now.';
  END IF;

  INSERT INTO public.payment_transactions (user_id, plan_id, provider_key, amount_npr, customer_reference, status)
  VALUES (auth.uid(), v_plan.id, v_provider.id, v_settings.monthly_price_npr, v_clean_reference, 'pending')
  RETURNING id INTO v_transaction_id;

  INSERT INTO public.payment_audit_logs (actor_id, action, details)
  VALUES (auth.uid(), 'payment_requested', jsonb_build_object('transaction_id', v_transaction_id, 'provider', v_provider.id));

  RETURN v_transaction_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.activate_messaging_pin(p_pin text)
RETURNS timestamptz
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public
AS $$
DECLARE
  v_settings public.payment_settings;
  v_clean_pin text := upper(trim(p_pin));
  v_pin_id uuid;
  v_transaction_id uuid;
  v_transaction public.payment_transactions;
  v_expires timestamptz;
BEGIN
  SELECT * INTO v_settings FROM public.payment_settings WHERE id = 1;

  IF NOT v_settings.payments_enabled THEN
    RAISE EXCEPTION 'Messaging payments are not enabled yet.';
  END IF;

  IF v_clean_pin IS NULL OR v_clean_pin !~ '^[A-Z0-9]{6,12}$' THEN
    RAISE EXCEPTION 'Enter a valid PIN.';
  END IF;

  UPDATE public.access_pins
  SET status = 'used', used_by = auth.uid(), used_at = now()
  WHERE access_pins.pin = v_clean_pin
    AND access_pins.status = 'unused'
    AND access_pins.expires_at > now()
  RETURNING access_pins.id, access_pins.transaction_id INTO v_pin_id, v_transaction_id;

  IF v_pin_id IS NULL THEN
    RAISE EXCEPTION 'That PIN is invalid, already used, or expired.';
  END IF;

  SELECT * INTO v_transaction FROM public.payment_transactions WHERE id = v_transaction_id;
  IF v_transaction.status <> 'verified' THEN
    RAISE EXCEPTION 'That PIN is not linked to a verified payment.';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.user_subscriptions
    WHERE user_subscriptions.user_id = auth.uid()
      AND user_subscriptions.status = 'active'
      AND user_subscriptions.expires_at > now()
  ) THEN
    RAISE EXCEPTION 'You already have active messaging access.';
  END IF;

  v_expires := now() + make_interval(days => v_settings.subscription_days);

  INSERT INTO public.user_subscriptions (user_id, transaction_id, starts_at, expires_at, status)
  VALUES (auth.uid(), v_transaction_id, now(), v_expires, 'active');

  INSERT INTO public.payment_audit_logs (actor_id, action, details)
  VALUES (auth.uid(), 'pin_activated', jsonb_build_object('pin_id', v_pin_id, 'transaction_id', v_transaction_id, 'expires_at', v_expires));

  RETURN v_expires;
END;
$$;

-- ============ 5. OWNER-ONLY FUNCTIONS ============

CREATE OR REPLACE FUNCTION public.get_owner_payment_settings()
RETURNS TABLE (
  payments_enabled boolean,
  active_provider_key text,
  qr_code_url text,
  monthly_price_npr numeric,
  subscription_days integer,
  environment text,
  updated_at timestamptz
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER SET search_path = public
AS $$
BEGIN
  IF COALESCE(auth.jwt() -> 'app_metadata' ->> 'role', '') <> 'owner' THEN
    RAISE EXCEPTION 'Owner access required';
  END IF;

  RETURN QUERY
  SELECT s.payments_enabled, s.active_provider_key, s.qr_code_url, s.monthly_price_npr, s.subscription_days, s.environment, s.updated_at
  FROM public.payment_settings s
  WHERE s.id = 1;
END;
$$;

CREATE OR REPLACE FUNCTION public.upsert_payment_settings(
  p_enabled boolean,
  p_provider_key text,
  p_qr_code_url text,
  p_monthly_price_npr numeric,
  p_subscription_days integer,
  p_environment text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public
AS $$
BEGIN
  IF COALESCE(auth.jwt() -> 'app_metadata' ->> 'role', '') <> 'owner' THEN
    RAISE EXCEPTION 'Owner access required';
  END IF;

  IF p_monthly_price_npr < 1 OR p_monthly_price_npr > 10000 THEN
    RAISE EXCEPTION 'Monthly price must be between NPR 1 and NPR 10,000.';
  END IF;

  IF p_subscription_days < 1 OR p_subscription_days > 365 THEN
    RAISE EXCEPTION 'Subscription duration must be between 1 and 365 days.';
  END IF;

  IF p_environment NOT IN ('off', 'test', 'live') THEN
    RAISE EXCEPTION 'Unknown payment environment.';
  END IF;

  IF p_provider_key IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.payment_providers WHERE id = p_provider_key) THEN
    RAISE EXCEPTION 'Unknown payment provider.';
  END IF;

  IF p_qr_code_url IS NOT NULL AND length(trim(p_qr_code_url)) > 500 THEN
    RAISE EXCEPTION 'QR code URL is too long.';
  END IF;

  UPDATE public.payment_settings
  SET payments_enabled = p_enabled,
      active_provider_key = p_provider_key,
      qr_code_url = NULLIF(trim(coalesce(p_qr_code_url, '')), ''),
      monthly_price_npr = p_monthly_price_npr,
      subscription_days = p_subscription_days,
      environment = p_environment,
      updated_by = auth.uid(),
      updated_at = now()
  WHERE id = 1;

  INSERT INTO public.payment_audit_logs (actor_id, action, details)
  VALUES (auth.uid(), 'settings_updated', jsonb_build_object(
    'payments_enabled', p_enabled,
    'provider', p_provider_key,
    'environment', p_environment,
    'price_npr', p_monthly_price_npr
  ));
END;
$$;

CREATE OR REPLACE FUNCTION public.set_provider_config(
  p_provider_id text,
  p_is_enabled boolean,
  p_environment text,
  p_credentials jsonb
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public
AS $$
BEGIN
  IF COALESCE(auth.jwt() -> 'app_metadata' ->> 'role', '') <> 'owner' THEN
    RAISE EXCEPTION 'Owner access required';
  END IF;

  IF p_environment NOT IN ('test', 'live') THEN
    RAISE EXCEPTION 'Provider environment must be test or live.';
  END IF;

  UPDATE public.payment_providers
  SET is_enabled = p_is_enabled,
      environment = p_environment,
      credentials = COALESCE(p_credentials, credentials),
      updated_at = now()
  WHERE id = p_provider_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Unknown payment provider.';
  END IF;

  INSERT INTO public.payment_audit_logs (actor_id, action, details)
  VALUES (auth.uid(), 'provider_configured', jsonb_build_object(
    'provider', p_provider_id,
    'is_enabled', p_is_enabled,
    'environment', p_environment,
    'credentials_provided', (p_credentials IS NOT NULL)
  ));
END;
$$;

CREATE OR REPLACE FUNCTION public.get_owner_payment_providers()
RETURNS TABLE (
  id text,
  display_name text,
  is_enabled boolean,
  environment text,
  has_credentials boolean,
  updated_at timestamptz
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER SET search_path = public
AS $$
BEGIN
  IF COALESCE(auth.jwt() -> 'app_metadata' ->> 'role', '') <> 'owner' THEN
    RAISE EXCEPTION 'Owner access required';
  END IF;

  RETURN QUERY
  SELECT pr.id, pr.display_name, pr.is_enabled, pr.environment, (pr.credentials <> '{}'::jsonb), pr.updated_at
  FROM public.payment_providers pr
  ORDER BY pr.display_name;
END;
$$;

CREATE OR REPLACE FUNCTION public.verify_payment_transaction(
  p_transaction_id uuid,
  p_approve boolean,
  p_reason text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public
AS $$
DECLARE
  v_current text;
BEGIN
  IF COALESCE(auth.jwt() -> 'app_metadata' ->> 'role', '') <> 'owner' THEN
    RAISE EXCEPTION 'Owner access required';
  END IF;

  SELECT status INTO v_current FROM public.payment_transactions WHERE id = p_transaction_id;
  IF v_current IS NULL THEN
    RAISE EXCEPTION 'Payment request not found.';
  END IF;
  IF v_current <> 'pending' THEN
    RAISE EXCEPTION 'This payment request was already reviewed.';
  END IF;

  UPDATE public.payment_transactions
  SET status = CASE WHEN p_approve THEN 'verified' ELSE 'rejected' END,
      verified_by = auth.uid(),
      verified_at = now(),
      rejection_reason = CASE WHEN p_approve THEN NULL ELSE NULLIF(trim(coalesce(p_reason, '')), '') END,
      updated_at = now()
  WHERE id = p_transaction_id;

  INSERT INTO public.payment_verifications (transaction_id, method, outcome, note, verified_by)
  VALUES (p_transaction_id, 'owner_review', CASE WHEN p_approve THEN 'verified' ELSE 'rejected' END, p_reason, auth.uid());

  INSERT INTO public.payment_audit_logs (actor_id, action, details)
  VALUES (auth.uid(), CASE WHEN p_approve THEN 'payment_verified' ELSE 'payment_rejected' END, jsonb_build_object('transaction_id', p_transaction_id));
END;
$$;

CREATE OR REPLACE FUNCTION public.generate_access_pin(p_transaction_id uuid)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public
AS $$
DECLARE
  v_pin text;
  v_attempts integer := 0;
  v_txn_status text;
BEGIN
  IF COALESCE(auth.jwt() -> 'app_metadata' ->> 'role', '') <> 'owner' THEN
    RAISE EXCEPTION 'Owner access required';
  END IF;

  SELECT status INTO v_txn_status FROM public.payment_transactions WHERE id = p_transaction_id;
  IF v_txn_status IS NULL THEN
    RAISE EXCEPTION 'Payment request not found.';
  END IF;
  IF v_txn_status <> 'verified' THEN
    RAISE EXCEPTION 'A PIN can only be generated for a verified payment.';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.access_pins
    WHERE access_pins.transaction_id = p_transaction_id AND access_pins.status = 'unused'
  ) THEN
    RAISE EXCEPTION 'This payment already has an unused PIN.';
  END IF;

  LOOP
    v_pin := upper(substr(regexp_replace(encode(gen_random_bytes(12), 'base64'), '[^A-Za-z0-9]', '', 'g'), 1, 8));
    EXIT WHEN v_pin IS NOT NULL AND length(v_pin) = 8 AND NOT EXISTS (SELECT 1 FROM public.access_pins WHERE access_pins.pin = v_pin);
    v_attempts := v_attempts + 1;
    IF v_attempts > 10 THEN
      RAISE EXCEPTION 'Could not generate a unique PIN. Please try again.';
    END IF;
  END LOOP;

  INSERT INTO public.access_pins (pin, transaction_id, generated_by, expires_at)
  VALUES (v_pin, p_transaction_id, auth.uid(), now() + interval '7 days');

  INSERT INTO public.payment_audit_logs (actor_id, action, details)
  VALUES (auth.uid(), 'pin_generated', jsonb_build_object('transaction_id', p_transaction_id));

  RETURN v_pin;
END;
$$;

CREATE OR REPLACE FUNCTION public.revoke_access_pin(p_pin_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public
AS $$
BEGIN
  IF COALESCE(auth.jwt() -> 'app_metadata' ->> 'role', '') <> 'owner' THEN
    RAISE EXCEPTION 'Owner access required';
  END IF;

  UPDATE public.access_pins SET status = 'revoked' WHERE access_pins.id = p_pin_id AND access_pins.status = 'unused';
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Only an unused PIN can be revoked.';
  END IF;

  INSERT INTO public.payment_audit_logs (actor_id, action, details)
  VALUES (auth.uid(), 'pin_revoked', jsonb_build_object('pin_id', p_pin_id));
END;
$$;

CREATE OR REPLACE FUNCTION public.get_owner_payment_metrics()
RETURNS TABLE (
  total_requests bigint,
  pending_payments bigint,
  verified_payments bigint,
  rejected_payments bigint,
  active_subscriptions bigint,
  expired_subscriptions bigint,
  total_revenue_npr numeric,
  month_revenue_npr numeric,
  unused_pins bigint
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER SET search_path = public
AS $$
BEGIN
  IF COALESCE(auth.jwt() -> 'app_metadata' ->> 'role', '') <> 'owner' THEN
    RAISE EXCEPTION 'Owner access required';
  END IF;

  RETURN QUERY
  SELECT
    (SELECT count(*) FROM public.payment_transactions),
    (SELECT count(*) FROM public.payment_transactions WHERE payment_transactions.status = 'pending'),
    (SELECT count(*) FROM public.payment_transactions WHERE payment_transactions.status = 'verified'),
    (SELECT count(*) FROM public.payment_transactions WHERE payment_transactions.status = 'rejected'),
    (SELECT count(*) FROM public.user_subscriptions WHERE user_subscriptions.status = 'active' AND user_subscriptions.expires_at > now()),
    (SELECT count(*) FROM public.user_subscriptions WHERE user_subscriptions.status = 'active' AND user_subscriptions.expires_at <= now()),
    (SELECT COALESCE(sum(payment_transactions.amount_npr), 0) FROM public.payment_transactions WHERE payment_transactions.status = 'verified'),
    (SELECT COALESCE(sum(payment_transactions.amount_npr), 0) FROM public.payment_transactions WHERE payment_transactions.status = 'verified' AND payment_transactions.verified_at >= date_trunc('month', now())),
    (SELECT count(*) FROM public.access_pins WHERE access_pins.status = 'unused' AND access_pins.expires_at > now());
END;
$$;

-- ============ 6. FUNCTION EXECUTE GRANTS ============

REVOKE EXECUTE ON FUNCTION public.get_messaging_access_status() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_messaging_access_status() TO authenticated;

REVOKE EXECUTE ON FUNCTION public.request_messaging_access(text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.request_messaging_access(text, text) TO authenticated;

REVOKE EXECUTE ON FUNCTION public.activate_messaging_pin(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.activate_messaging_pin(text) TO authenticated;

REVOKE EXECUTE ON FUNCTION public.get_owner_payment_settings() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.upsert_payment_settings(boolean, text, text, numeric, integer, text) FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.set_provider_config(text, boolean, text, jsonb) FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.get_owner_payment_providers() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.verify_payment_transaction(uuid, boolean, text) FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.generate_access_pin(uuid) FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.revoke_access_pin(uuid) FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.get_owner_payment_metrics() FROM PUBLIC, anon, authenticated;

GRANT EXECUTE ON FUNCTION public.get_owner_payment_settings() TO authenticated;
GRANT EXECUTE ON FUNCTION public.upsert_payment_settings(boolean, text, text, numeric, integer, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.set_provider_config(text, boolean, text, jsonb) TO authenticated;
GRANT EXECUTE ON FUNCTION public.get_owner_payment_providers() TO authenticated;
GRANT EXECUTE ON FUNCTION public.verify_payment_transaction(uuid, boolean, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.generate_access_pin(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.revoke_access_pin(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.get_owner_payment_metrics() TO authenticated;
