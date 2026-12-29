/*
# Owner dashboard access and required signup usernames

1. Authentication changes
- New registrations must provide a username in the existing metadata passed to Supabase Auth.
- The profile trigger validates and stores that username in lowercase, preserving the existing unique username index.

2. Owner authorization
- `get_founder_metrics()` now permits only accounts whose protected JWT app metadata contains `role = owner`.
- User-editable metadata is not consulted, and the browser cannot grant itself owner access.
- The function continues to return aggregate metrics only.

3. Security
- The trigger rejects malformed usernames before a profile is created.
- No credentials, service keys, email addresses, message bodies, or private conversations are returned by the owner metrics function.
- Existing RLS policies and private conversation membership checks remain in force.

4. Important notes
- The owner role must be assigned to the intended account through protected Supabase project administration; it is intentionally not assignable from the app.
- Existing accounts and existing profile rows are not changed by this migration.
*/

CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public
AS $$
DECLARE
  requested_username text;
BEGIN
  requested_username := NULLIF(lower(trim(NEW.raw_user_meta_data ->> 'username')), '');

  IF requested_username IS NULL OR requested_username !~ '^[a-z0-9_]{3,32}$' THEN
    RAISE EXCEPTION 'Username must be 3 to 32 letters, numbers, or underscores';
  END IF;

  INSERT INTO public.profiles (id, username, display_name)
  VALUES (
    NEW.id,
    requested_username,
    COALESCE(NULLIF(trim(NEW.raw_user_meta_data ->> 'display_name'), ''), 'Hello Mittra friend')
  )
  ON CONFLICT (id) DO NOTHING;
  RETURN NEW;
END;
$$;

CREATE OR REPLACE FUNCTION public.get_founder_metrics()
RETURNS TABLE (
  total_users bigint,
  online_users bigint,
  pending_friend_requests bigint,
  messages_today bigint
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
    (SELECT count(*) FROM public.profiles),
    (SELECT count(*) FROM public.profiles WHERE is_online),
    (SELECT count(*) FROM public.friendships WHERE status = 'pending'),
    (SELECT count(*) FROM public.messages WHERE created_at >= date_trunc('day', now()));
END;
$$;

REVOKE EXECUTE ON FUNCTION public.handle_new_user() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.get_founder_metrics() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_founder_metrics() TO authenticated;
