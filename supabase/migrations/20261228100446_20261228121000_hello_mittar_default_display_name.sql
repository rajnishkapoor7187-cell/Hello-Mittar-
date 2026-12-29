/*
# Update default display name to HELLO MITTAR branding

1. Modified functions
- `handle_new_user()` — the default display name for users who submit no name changes from "Hello Mittra friend" to "Hello Mittar friend", matching the official app name HELLO MITTAR.
- Username validation and all other behavior are unchanged.

2. Security
- Function remains SECURITY DEFINER with a fixed search path and no direct EXECUTE grants.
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
    COALESCE(NULLIF(trim(NEW.raw_user_meta_data ->> 'display_name'), ''), 'Hello Mittar friend')
  )
  ON CONFLICT (id) DO NOTHING;
  RETURN NEW;
END;
$$;

REVOKE EXECUTE ON FUNCTION public.handle_new_user() FROM PUBLIC, anon, authenticated;
