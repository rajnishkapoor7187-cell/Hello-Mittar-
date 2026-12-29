/*
# Finish Founder access and friend-request permissions

1. Changed behavior
- Rejected friend requests can be sent again by the requester or addressee after the previous request is declined.
- Pending and accepted friendships still cannot be duplicated.

2. New function
- `get_founder_metrics()` returns aggregate counts for the Founder Dashboard only when the signed-in JWT contains `app_metadata.role = founder`.
- It returns no user names, emails, message bodies, or private chat content.

3. Security
- Founder authorization is checked inside the SECURITY DEFINER function using immutable `app_metadata`, never user-editable metadata.
- Anonymous execution is revoked and authenticated execution is granted.
- Existing friend-request and private-conversation RLS policies remain unchanged.
*/

CREATE OR REPLACE FUNCTION public.create_friend_request(target_user_id uuid)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public
AS $$
DECLARE
  friendship_id uuid;
  existing_status text;
BEGIN
  IF target_user_id IS NULL OR target_user_id = auth.uid() THEN
    RAISE EXCEPTION 'Invalid friend request target';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM public.profiles WHERE id = target_user_id) THEN
    RAISE EXCEPTION 'Friend request target not found';
  END IF;

  SELECT f.id, f.status INTO friendship_id, existing_status
  FROM public.friendships f
  WHERE (f.requester_id = auth.uid() AND f.addressee_id = target_user_id)
     OR (f.requester_id = target_user_id AND f.addressee_id = auth.uid());

  IF existing_status IN ('pending', 'accepted') THEN
    RAISE EXCEPTION 'Friend request already exists';
  END IF;

  IF existing_status = 'declined' THEN
    UPDATE public.friendships
    SET requester_id = auth.uid(), addressee_id = target_user_id, status = 'pending', updated_at = now()
    WHERE id = friendship_id
    RETURNING id INTO friendship_id;
    RETURN friendship_id;
  END IF;

  INSERT INTO public.friendships (requester_id, addressee_id, status)
  VALUES (auth.uid(), target_user_id, 'pending')
  RETURNING id INTO friendship_id;

  RETURN friendship_id;
EXCEPTION
  WHEN unique_violation THEN
    RAISE EXCEPTION 'Friend request already exists';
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
  IF COALESCE(auth.jwt() -> 'app_metadata' ->> 'role', '') <> 'founder' THEN
    RAISE EXCEPTION 'Founder access required';
  END IF;

  RETURN QUERY
  SELECT
    (SELECT count(*) FROM public.profiles),
    (SELECT count(*) FROM public.profiles WHERE is_online),
    (SELECT count(*) FROM public.friendships WHERE status = 'pending'),
    (SELECT count(*) FROM public.messages WHERE created_at >= date_trunc('day', now()));
END;
$$;

REVOKE EXECUTE ON FUNCTION public.get_founder_metrics() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_founder_metrics() TO authenticated;
