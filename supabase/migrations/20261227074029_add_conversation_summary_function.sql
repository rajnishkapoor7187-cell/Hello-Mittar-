/*
# Add secure conversation summaries

1. New function
- `get_conversation_summaries()` returns only conversations containing the signed-in caller.
- It includes the safe display fields needed by the inbox: latest message preview, unread count, direct-chat profile details, and group member count.

2. Security
- The function is SECURITY DEFINER with a fixed search path.
- The caller is restricted by `auth.uid()` inside the function before any summary is returned.
- Anonymous execution is revoked and authenticated execution is granted.
*/

CREATE OR REPLACE FUNCTION public.get_conversation_summaries()
RETURNS TABLE (
  conversation_id uuid,
  kind text,
  conversation_name text,
  conversation_avatar_url text,
  updated_at timestamptz,
  other_user_id uuid,
  other_display_name text,
  other_avatar_url text,
  other_is_online boolean,
  other_last_seen_at timestamptz,
  member_count bigint,
  last_message_body text,
  last_message_at timestamptz,
  unread_count bigint
)
LANGUAGE sql
STABLE
SECURITY DEFINER SET search_path = public
AS $$
  SELECT
    c.id,
    c.kind,
    c.name,
    c.avatar_url,
    c.updated_at,
    other_member.user_id,
    other_profile.display_name,
    other_profile.avatar_url,
    other_profile.is_online,
    other_profile.last_seen_at,
    (SELECT count(*) FROM public.conversation_members member_total WHERE member_total.conversation_id = c.id),
    latest_message.body,
    latest_message.created_at,
    (
      SELECT count(*)
      FROM public.messages unread_message
      WHERE unread_message.conversation_id = c.id
        AND unread_message.sender_id <> auth.uid()
        AND NOT EXISTS (
          SELECT 1 FROM public.message_reads read_receipt
          WHERE read_receipt.message_id = unread_message.id
            AND read_receipt.user_id = auth.uid()
        )
    )
  FROM public.conversations c
  JOIN public.conversation_members caller_membership
    ON caller_membership.conversation_id = c.id
   AND caller_membership.user_id = auth.uid()
  LEFT JOIN LATERAL (
    SELECT member_other.user_id
    FROM public.conversation_members member_other
    WHERE member_other.conversation_id = c.id
      AND member_other.user_id <> auth.uid()
    ORDER BY member_other.joined_at
    LIMIT 1
  ) other_member ON true
  LEFT JOIN public.profiles other_profile ON other_profile.id = other_member.user_id
  LEFT JOIN LATERAL (
    SELECT message_latest.body, message_latest.created_at
    FROM public.messages message_latest
    WHERE message_latest.conversation_id = c.id
    ORDER BY message_latest.created_at DESC
    LIMIT 1
  ) latest_message ON true
  ORDER BY COALESCE(latest_message.created_at, c.updated_at) DESC;
$$;

REVOKE EXECUTE ON FUNCTION public.get_conversation_summaries() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_conversation_summaries() TO authenticated;
