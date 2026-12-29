/*
# Expose payment QR and active provider to the messaging access status

1. Modified functions
- `get_messaging_access_status()` is recreated with two extra result columns: `qr_code_url` and `active_provider_key` from the payment settings row. A signed-in user who is ready to pay can then see the official QR code and know which provider to pay through.

2. Security
- The old function is dropped first because its return type changes. This is safe: it is a read-only function with no dependent objects, and it is recreated immediately in this same migration.
- The values are only meaningful when `payments_enabled` is TRUE; while payments are disabled the app shows the "coming soon" notice and never displays a QR.
- The function remains SECURITY DEFINER with a fixed search path, restricted to authenticated callers, and still returns no owner-only configuration (no credentials, no environment switches).
*/
DROP FUNCTION IF EXISTS public.get_messaging_access_status();

CREATE OR REPLACE FUNCTION public.get_messaging_access_status()
RETURNS TABLE (
  status text,
  expires_at timestamptz,
  monthly_price_npr numeric,
  subscription_days integer,
  payments_enabled boolean,
  qr_code_url text,
  active_provider_key text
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
    RETURN QUERY SELECT 'ACTIVE'::text, v_subscription.expires_at, v_settings.monthly_price_npr, v_settings.subscription_days, v_settings.payments_enabled, v_settings.qr_code_url, v_settings.active_provider_key;
  ELSIF v_settings.payments_enabled THEN
    RETURN QUERY SELECT 'PAYMENT_REQUIRED'::text, NULL::timestamptz, v_settings.monthly_price_npr, v_settings.subscription_days, v_settings.payments_enabled, v_settings.qr_code_url, v_settings.active_provider_key;
  ELSE
    RETURN QUERY SELECT 'PAYMENT_SETUP_REQUIRED'::text, NULL::timestamptz, v_settings.monthly_price_npr, v_settings.subscription_days, v_settings.payments_enabled, NULL::text, NULL::text;
  END IF;
END;
$$;

REVOKE EXECUTE ON FUNCTION public.get_messaging_access_status() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_messaging_access_status() TO authenticated;
