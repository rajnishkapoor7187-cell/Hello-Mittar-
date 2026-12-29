/*
# Secure Find Friends profile access

1. New functions
- `search_profiles(search_term)` returns only the public directory fields needed by Find Friends and always excludes the signed-in user.
- `get_my_profile()` returns the full profile only for the current authenticated user.
- `update_my_profile(...)` validates and updates only the current user’s editable profile fields, then returns that user’s profile.

2. Security changes
- Authenticated table reads on `profiles` are restricted to directory-safe columns: id, username, display name, avatar URL, online state, and last-seen time.
- Private profile fields such as bio and update metadata are no longer directly selectable by other authenticated users.
- Anonymous execution is revoked from all new functions; authenticated execution is granted.

3. Important notes
- Friend search remains authenticated-only and capped at 20 matches.
- The existing RLS owner policy remains in place for profile writes and presence updates.
- No existing rows are deleted or modified by this migration.
*/

CREATE OR REPLACE FUNCTION public.search_profiles(search_term text)
RETURNS TABLE (
  id uuid,
  username text,
  display_name text,
  avatar_url text,
  is_online boolean
)
LANGUAGE sql
STABLE
SECURITY DEFINER SET search_path = public
AS $$
  SELECT
    p.id,
    p.username,
    p.display_name,
    p.avatar_url,
    p.is_online
  FROM public.profiles p
  WHERE p.id <> auth.uid()
    AND length(trim(search_term)) BETWEEN 2 AND 80
    AND (
      p.display_name ILIKE '%' || trim(search_term) || '%'
      OR COALESCE(p.username, '') ILIKE '%' || trim(search_term) || '%'
    )
  ORDER BY p.display_name, p.id
  LIMIT 20;
$$;

CREATE OR REPLACE FUNCTION public.get_my_profile()
RETURNS TABLE (
  id uuid,
  username text,
  display_name text,
  avatar_url text,
  bio text,
  is_online boolean,
  last_seen_at timestamptz,
  created_at timestamptz,
  updated_at timestamptz
)
LANGUAGE sql
STABLE
SECURITY DEFINER SET search_path = public
AS $$
  SELECT p.id, p.username, p.display_name, p.avatar_url, p.bio, p.is_online, p.last_seen_at, p.created_at, p.updated_at
  FROM public.profiles p
  WHERE p.id = auth.uid();
$$;

CREATE OR REPLACE FUNCTION public.update_my_profile(
  p_display_name text,
  p_username text,
  p_bio text,
  p_avatar_url text
)
RETURNS TABLE (
  id uuid,
  username text,
  display_name text,
  avatar_url text,
  bio text,
  is_online boolean,
  last_seen_at timestamptz,
  created_at timestamptz,
  updated_at timestamptz
)
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public
AS $$
BEGIN
  IF p_display_name IS NULL OR length(trim(p_display_name)) NOT BETWEEN 1 AND 80 THEN
    RAISE EXCEPTION 'Display name must be between 1 and 80 characters';
  END IF;

  IF p_username IS NOT NULL AND length(trim(p_username)) > 0 AND trim(p_username) !~ '^[A-Za-z0-9_]{3,32}$' THEN
    RAISE EXCEPTION 'Username must be 3 to 32 letters, numbers, or underscores';
  END IF;

  IF p_bio IS NOT NULL AND length(p_bio) > 280 THEN
    RAISE EXCEPTION 'Bio is too long';
  END IF;

  RETURN QUERY
  UPDATE public.profiles p
  SET display_name = trim(p_display_name),
      username = NULLIF(lower(trim(p_username)), ''),
      bio = COALESCE(trim(p_bio), ''),
      avatar_url = NULLIF(trim(p_avatar_url), '')
  WHERE p.id = auth.uid()
  RETURNING p.id, p.username, p.display_name, p.avatar_url, p.bio, p.is_online, p.last_seen_at, p.created_at, p.updated_at;
END;
$$;

REVOKE SELECT ON public.profiles FROM authenticated;
GRANT SELECT (id, username, display_name, avatar_url, is_online, last_seen_at) ON public.profiles TO authenticated;

REVOKE EXECUTE ON FUNCTION public.search_profiles(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.search_profiles(text) TO authenticated;
REVOKE EXECUTE ON FUNCTION public.get_my_profile() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_my_profile() TO authenticated;
REVOKE EXECUTE ON FUNCTION public.update_my_profile(text, text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.update_my_profile(text, text, text, text) TO authenticated;
