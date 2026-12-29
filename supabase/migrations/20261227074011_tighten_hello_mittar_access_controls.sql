/*
# Tighten Hello Mittar access controls

1. Security fixes
- Remove inherited and anonymous Data API table privileges from all messaging tables.
- Grant only the authenticated read/write columns required by the browser flow.
- Correct the message membership predicates so access is restricted to the requested conversation instead of any conversation membership.
- Revoke remote execution from trigger-only notification and timestamp functions.

2. Important notes
- Authenticated users still use the intended RPC functions for friend requests, conversation creation, and read marking.
- No rows are deleted or altered by this migration.
*/

REVOKE ALL ON TABLE public.profiles, public.friendships, public.conversations, public.conversation_members, public.messages, public.message_reads, public.notifications FROM anon, PUBLIC;

REVOKE ALL ON TABLE public.profiles FROM authenticated;
GRANT SELECT ON public.profiles TO authenticated;
GRANT UPDATE (username, display_name, avatar_url, bio, is_online, last_seen_at) ON public.profiles TO authenticated;

REVOKE ALL ON TABLE public.friendships FROM authenticated;
GRANT SELECT ON public.friendships TO authenticated;

REVOKE ALL ON TABLE public.conversations FROM authenticated;
GRANT SELECT ON public.conversations TO authenticated;

REVOKE ALL ON TABLE public.conversation_members FROM authenticated;
GRANT SELECT ON public.conversation_members TO authenticated;

REVOKE ALL ON TABLE public.messages FROM authenticated;
GRANT SELECT ON public.messages TO authenticated;
GRANT INSERT (conversation_id, body, attachment_name, attachment_path, attachment_type, attachment_size) ON public.messages TO authenticated;

REVOKE ALL ON TABLE public.message_reads FROM authenticated;
GRANT SELECT ON public.message_reads TO authenticated;
GRANT INSERT (message_id, read_at) ON public.message_reads TO authenticated;
GRANT UPDATE (read_at) ON public.message_reads TO authenticated;

REVOKE ALL ON TABLE public.notifications FROM authenticated;
GRANT SELECT ON public.notifications TO authenticated;
GRANT UPDATE (read_at) ON public.notifications TO authenticated;

DROP POLICY IF EXISTS "messages_select_member" ON public.messages;
CREATE POLICY "messages_select_member" ON public.messages FOR SELECT TO authenticated
USING (
  EXISTS (
    SELECT 1 FROM public.conversation_members cm
    WHERE cm.conversation_id = public.messages.conversation_id
      AND cm.user_id = auth.uid()
  )
);

DROP POLICY IF EXISTS "messages_insert_member" ON public.messages;
CREATE POLICY "messages_insert_member" ON public.messages FOR INSERT TO authenticated
WITH CHECK (
  auth.uid() = sender_id
  AND EXISTS (
    SELECT 1 FROM public.conversation_members cm
    WHERE cm.conversation_id = public.messages.conversation_id
      AND cm.user_id = auth.uid()
  )
);

REVOKE EXECUTE ON FUNCTION public.notify_friend_request() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.notify_new_message() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.set_updated_at() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.handle_new_user() FROM PUBLIC, anon, authenticated;
