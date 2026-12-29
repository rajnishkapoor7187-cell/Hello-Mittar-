/*
# Create Hello Mittar messaging schema

1. New Tables
- `profiles` stores the public identity for each authenticated user, including their display name, optional username, profile picture URL, bio, and presence timestamps.
- `friendships` stores a single friend request or friendship between two users.
- `conversations` stores direct and group chat containers.
- `conversation_members` stores which authenticated users can access each conversation and their last-read timestamp.
- `messages` stores text and optional attachment metadata authored by a conversation member.
- `message_reads` stores per-user read receipts so group chats can show accurate read state.
- `notifications` stores private friend-request and message notifications for each recipient.

2. Security
- Row Level Security is enabled on every new public table.
- Authenticated users can only read conversations, members, messages, read receipts, and notifications allowed by their membership or ownership.
- Profile directory rows are readable to authenticated users, while profile changes are limited to the profile owner and user-editable columns.
- Conversation creation, friend-request state changes, group membership, read marking, and notification creation use server-side functions or database triggers.
- Message attachments use a private storage bucket with membership-checked read access and owner-folder upload access. Avatars use a public bucket with owner-folder writes.
- All callable security-definer functions derive the acting user from `auth.uid()`, set a fixed search path, and revoke anonymous execution.

3. Important Notes
- Email/password authentication remains managed by Supabase Auth; the profile trigger creates a matching public profile after signup.
- Direct chats use a canonical pair key to prevent duplicate one-to-one conversations.
- The browser never receives or uses the service-role key.
- File buckets enforce image/file MIME allowlists and size limits at the storage layer.
*/

CREATE TABLE IF NOT EXISTS public.profiles (
  id uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  username text UNIQUE,
  display_name text NOT NULL DEFAULT 'Hello Mittar friend',
  avatar_url text,
  bio text NOT NULL DEFAULT '',
  is_online boolean NOT NULL DEFAULT false,
  last_seen_at timestamptz NOT NULL DEFAULT now(),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.friendships (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  requester_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  addressee_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  status text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'accepted', 'declined')),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT friendships_different_users CHECK (requester_id <> addressee_id)
);

CREATE TABLE IF NOT EXISTS public.conversations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  kind text NOT NULL CHECK (kind IN ('direct', 'group')),
  name text,
  avatar_url text,
  created_by uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE DEFAULT auth.uid(),
  direct_key text,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT group_name_required CHECK (kind = 'direct' OR (name IS NOT NULL AND length(trim(name)) BETWEEN 1 AND 80)),
  CONSTRAINT direct_key_matches_kind CHECK ((kind = 'direct' AND direct_key IS NOT NULL) OR (kind = 'group' AND direct_key IS NULL))
);

CREATE TABLE IF NOT EXISTS public.conversation_members (
  conversation_id uuid NOT NULL REFERENCES public.conversations(id) ON DELETE CASCADE,
  user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  role text NOT NULL DEFAULT 'member' CHECK (role IN ('owner', 'member')),
  joined_at timestamptz NOT NULL DEFAULT now(),
  last_read_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (conversation_id, user_id)
);

CREATE TABLE IF NOT EXISTS public.messages (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  conversation_id uuid NOT NULL REFERENCES public.conversations(id) ON DELETE CASCADE,
  sender_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE DEFAULT auth.uid(),
  body text NOT NULL DEFAULT '' CHECK (length(body) <= 4000),
  attachment_name text,
  attachment_path text,
  attachment_type text,
  attachment_size bigint CHECK (attachment_size IS NULL OR attachment_size BETWEEN 1 AND 10485760),
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT message_has_content CHECK (length(trim(body)) > 0 OR attachment_path IS NOT NULL),
  CONSTRAINT attachment_metadata_complete CHECK (
    attachment_path IS NULL
    OR (attachment_name IS NOT NULL AND attachment_type IS NOT NULL AND attachment_size IS NOT NULL)
  )
);

CREATE TABLE IF NOT EXISTS public.message_reads (
  message_id uuid NOT NULL REFERENCES public.messages(id) ON DELETE CASCADE,
  user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE DEFAULT auth.uid(),
  read_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (message_id, user_id)
);

CREATE TABLE IF NOT EXISTS public.notifications (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  actor_id uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  notification_type text NOT NULL CHECK (notification_type IN ('friend_request', 'friend_accepted', 'message')),
  friendship_id uuid REFERENCES public.friendships(id) ON DELETE CASCADE,
  conversation_id uuid REFERENCES public.conversations(id) ON DELETE CASCADE,
  message_id uuid REFERENCES public.messages(id) ON DELETE CASCADE,
  read_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT notification_target_present CHECK (
    (notification_type = 'friend_request' AND friendship_id IS NOT NULL)
    OR (notification_type = 'friend_accepted' AND friendship_id IS NOT NULL)
    OR (notification_type = 'message' AND conversation_id IS NOT NULL AND message_id IS NOT NULL)
  )
);

CREATE UNIQUE INDEX IF NOT EXISTS friendships_unique_pair
  ON public.friendships (LEAST(requester_id, addressee_id), GREATEST(requester_id, addressee_id));
CREATE UNIQUE INDEX IF NOT EXISTS conversations_unique_direct_key
  ON public.conversations (direct_key) WHERE direct_key IS NOT NULL;
CREATE UNIQUE INDEX IF NOT EXISTS profiles_unique_username_lower
  ON public.profiles (lower(username)) WHERE username IS NOT NULL;
CREATE INDEX IF NOT EXISTS profiles_display_name_search ON public.profiles USING gin (to_tsvector('simple', display_name));
CREATE INDEX IF NOT EXISTS friendships_requester_index ON public.friendships (requester_id, status);
CREATE INDEX IF NOT EXISTS friendships_addressee_index ON public.friendships (addressee_id, status);
CREATE INDEX IF NOT EXISTS conversation_members_user_index ON public.conversation_members (user_id, conversation_id);
CREATE INDEX IF NOT EXISTS messages_conversation_created_index ON public.messages (conversation_id, created_at DESC);
CREATE INDEX IF NOT EXISTS notifications_user_created_index ON public.notifications (user_id, created_at DESC);

CREATE OR REPLACE FUNCTION public.set_updated_at()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public
AS $$
BEGIN
  NEW.updated_at = now();
  RETURN NEW;
END;
$$;

CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public
AS $$
BEGIN
  INSERT INTO public.profiles (id, display_name)
  VALUES (
    NEW.id,
    COALESCE(NULLIF(trim(NEW.raw_user_meta_data ->> 'display_name'), ''), 'Hello Mittar friend')
  )
  ON CONFLICT (id) DO NOTHING;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS profiles_set_updated_at ON public.profiles;
CREATE TRIGGER profiles_set_updated_at
BEFORE UPDATE ON public.profiles
FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

DROP TRIGGER IF EXISTS friendships_set_updated_at ON public.friendships;
CREATE TRIGGER friendships_set_updated_at
BEFORE UPDATE ON public.friendships
FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

DROP TRIGGER IF EXISTS conversations_set_updated_at ON public.conversations;
CREATE TRIGGER conversations_set_updated_at
BEFORE UPDATE ON public.conversations
FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

DROP TRIGGER IF EXISTS on_auth_user_created ON auth.users;
CREATE TRIGGER on_auth_user_created
AFTER INSERT ON auth.users
FOR EACH ROW EXECUTE FUNCTION public.handle_new_user();

CREATE OR REPLACE FUNCTION public.create_friend_request(target_user_id uuid)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public
AS $$
DECLARE
  friendship_id uuid;
BEGIN
  IF target_user_id IS NULL OR target_user_id = auth.uid() THEN
    RAISE EXCEPTION 'Invalid friend request target';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM public.profiles WHERE id = target_user_id) THEN
    RAISE EXCEPTION 'Friend request target not found';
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

CREATE OR REPLACE FUNCTION public.respond_to_friend_request(friendship_id uuid, next_status text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public
AS $$
BEGIN
  IF next_status NOT IN ('accepted', 'declined') THEN
    RAISE EXCEPTION 'Invalid friend request response';
  END IF;

  UPDATE public.friendships
  SET status = next_status
  WHERE id = friendship_id
    AND addressee_id = auth.uid()
    AND status = 'pending';

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Friend request not found';
  END IF;
END;
$$;

CREATE OR REPLACE FUNCTION public.remove_friendship(friendship_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public
AS $$
BEGIN
  DELETE FROM public.friendships
  WHERE id = friendship_id
    AND (requester_id = auth.uid() OR addressee_id = auth.uid());

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Friendship not found';
  END IF;
END;
$$;

CREATE OR REPLACE FUNCTION public.get_or_create_direct_conversation(target_user_id uuid)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public
AS $$
DECLARE
  conversation_id uuid;
  direct_key_value text;
BEGIN
  IF target_user_id IS NULL OR target_user_id = auth.uid() THEN
    RAISE EXCEPTION 'Invalid conversation target';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM public.profiles WHERE id = target_user_id) THEN
    RAISE EXCEPTION 'Conversation target not found';
  END IF;

  direct_key_value := LEAST(auth.uid(), target_user_id)::text || ':' || GREATEST(auth.uid(), target_user_id)::text;

  SELECT id INTO conversation_id
  FROM public.conversations
  WHERE direct_key = direct_key_value;

  IF conversation_id IS NOT NULL THEN
    RETURN conversation_id;
  END IF;

  INSERT INTO public.conversations (kind, created_by, direct_key)
  VALUES ('direct', auth.uid(), direct_key_value)
  RETURNING id INTO conversation_id;

  INSERT INTO public.conversation_members (conversation_id, user_id, role)
  VALUES
    (conversation_id, auth.uid(), 'owner'),
    (conversation_id, target_user_id, 'member');

  RETURN conversation_id;
EXCEPTION
  WHEN unique_violation THEN
    SELECT id INTO conversation_id FROM public.conversations WHERE direct_key = direct_key_value;
    RETURN conversation_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.create_group_conversation(p_name text, p_member_ids uuid[])
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public
AS $$
DECLARE
  conversation_id uuid;
  member_count integer;
BEGIN
  IF p_name IS NULL OR length(trim(p_name)) NOT BETWEEN 1 AND 80 THEN
    RAISE EXCEPTION 'Group name must be between 1 and 80 characters';
  END IF;

  IF p_member_ids IS NULL OR NOT (auth.uid() = ANY(p_member_ids)) THEN
    RAISE EXCEPTION 'Group creator must be a member';
  END IF;

  SELECT count(*) INTO member_count FROM public.profiles WHERE id = ANY(p_member_ids);
  IF member_count <> (SELECT count(DISTINCT member_id) FROM unnest(p_member_ids) AS member_id) THEN
    RAISE EXCEPTION 'One or more group members were not found';
  END IF;

  INSERT INTO public.conversations (kind, name, created_by)
  VALUES ('group', trim(p_name), auth.uid())
  RETURNING id INTO conversation_id;

  INSERT INTO public.conversation_members (conversation_id, user_id, role)
  SELECT conversation_id, member_id, CASE WHEN member_id = auth.uid() THEN 'owner' ELSE 'member' END
  FROM unnest(p_member_ids) AS member_id;

  RETURN conversation_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.mark_conversation_read(p_conversation_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public
AS $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM public.conversation_members
    WHERE conversation_id = p_conversation_id AND user_id = auth.uid()
  ) THEN
    RAISE EXCEPTION 'Conversation not found';
  END IF;

  INSERT INTO public.message_reads (message_id, user_id)
  SELECT m.id, auth.uid()
  FROM public.messages m
  WHERE m.conversation_id = p_conversation_id
  ON CONFLICT (message_id, user_id) DO NOTHING;

  UPDATE public.conversation_members
  SET last_read_at = now()
  WHERE conversation_id = p_conversation_id AND user_id = auth.uid();
END;
$$;

CREATE OR REPLACE FUNCTION public.notify_friend_request()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public
AS $$
BEGIN
  IF NEW.status = 'pending' THEN
    INSERT INTO public.notifications (user_id, actor_id, notification_type, friendship_id)
    VALUES (NEW.addressee_id, NEW.requester_id, 'friend_request', NEW.id);
  ELSIF NEW.status = 'accepted' AND OLD.status = 'pending' THEN
    INSERT INTO public.notifications (user_id, actor_id, notification_type, friendship_id)
    VALUES (NEW.requester_id, NEW.addressee_id, 'friend_accepted', NEW.id);
  END IF;
  RETURN NEW;
END;
$$;

CREATE OR REPLACE FUNCTION public.notify_new_message()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public
AS $$
BEGIN
  INSERT INTO public.message_reads (message_id, user_id)
  VALUES (NEW.id, NEW.sender_id)
  ON CONFLICT (message_id, user_id) DO NOTHING;

  INSERT INTO public.notifications (user_id, actor_id, notification_type, conversation_id, message_id)
  SELECT cm.user_id, NEW.sender_id, 'message', NEW.conversation_id, NEW.id
  FROM public.conversation_members cm
  WHERE cm.conversation_id = NEW.conversation_id AND cm.user_id <> NEW.sender_id;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS friendships_notify ON public.friendships;
CREATE TRIGGER friendships_notify
AFTER INSERT OR UPDATE OF status ON public.friendships
FOR EACH ROW EXECUTE FUNCTION public.notify_friend_request();

DROP TRIGGER IF EXISTS messages_notify ON public.messages;
CREATE TRIGGER messages_notify
AFTER INSERT ON public.messages
FOR EACH ROW EXECUTE FUNCTION public.notify_new_message();

ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.friendships ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.conversations ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.conversation_members ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.messages ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.message_reads ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.notifications ENABLE ROW LEVEL SECURITY;

GRANT SELECT ON public.profiles TO authenticated;
REVOKE INSERT, UPDATE, DELETE ON public.profiles FROM authenticated;
GRANT UPDATE (username, display_name, avatar_url, bio, is_online, last_seen_at) ON public.profiles TO authenticated;
GRANT SELECT ON public.friendships TO authenticated;
GRANT SELECT ON public.conversations TO authenticated;
GRANT SELECT ON public.conversation_members TO authenticated;
GRANT SELECT ON public.messages TO authenticated;
GRANT INSERT (conversation_id, body, attachment_name, attachment_path, attachment_type, attachment_size) ON public.messages TO authenticated;
GRANT SELECT, INSERT, UPDATE ON public.message_reads TO authenticated;
REVOKE INSERT ON public.message_reads FROM authenticated;
GRANT INSERT (message_id, read_at) ON public.message_reads TO authenticated;
REVOKE UPDATE ON public.message_reads FROM authenticated;
GRANT UPDATE (read_at) ON public.message_reads TO authenticated;
GRANT SELECT ON public.notifications TO authenticated;
REVOKE UPDATE ON public.notifications FROM authenticated;
GRANT UPDATE (read_at) ON public.notifications TO authenticated;

DROP POLICY IF EXISTS "profiles_select_authenticated" ON public.profiles;
CREATE POLICY "profiles_select_authenticated" ON public.profiles FOR SELECT TO authenticated USING (true);
DROP POLICY IF EXISTS "profiles_insert_self" ON public.profiles;
CREATE POLICY "profiles_insert_self" ON public.profiles FOR INSERT TO authenticated WITH CHECK (auth.uid() = id);
DROP POLICY IF EXISTS "profiles_update_self" ON public.profiles;
CREATE POLICY "profiles_update_self" ON public.profiles FOR UPDATE TO authenticated USING (auth.uid() = id) WITH CHECK (auth.uid() = id);
DROP POLICY IF EXISTS "profiles_delete_self" ON public.profiles;
CREATE POLICY "profiles_delete_self" ON public.profiles FOR DELETE TO authenticated USING (auth.uid() = id);

DROP POLICY IF EXISTS "friendships_select_participant" ON public.friendships;
CREATE POLICY "friendships_select_participant" ON public.friendships FOR SELECT TO authenticated USING (auth.uid() = requester_id OR auth.uid() = addressee_id);
DROP POLICY IF EXISTS "friendships_insert_requester" ON public.friendships;
CREATE POLICY "friendships_insert_requester" ON public.friendships FOR INSERT TO authenticated WITH CHECK (auth.uid() = requester_id AND requester_id <> addressee_id);
DROP POLICY IF EXISTS "friendships_update_recipient" ON public.friendships;
CREATE POLICY "friendships_update_recipient" ON public.friendships FOR UPDATE TO authenticated USING (auth.uid() = addressee_id AND status = 'pending') WITH CHECK (auth.uid() = addressee_id AND status IN ('accepted', 'declined'));
DROP POLICY IF EXISTS "friendships_delete_participant" ON public.friendships;
CREATE POLICY "friendships_delete_participant" ON public.friendships FOR DELETE TO authenticated USING (auth.uid() = requester_id OR auth.uid() = addressee_id);

DROP POLICY IF EXISTS "conversations_select_member" ON public.conversations;
CREATE POLICY "conversations_select_member" ON public.conversations FOR SELECT TO authenticated USING (EXISTS (SELECT 1 FROM public.conversation_members cm WHERE cm.conversation_id = id AND cm.user_id = auth.uid()));
DROP POLICY IF EXISTS "conversations_insert_creator" ON public.conversations;
CREATE POLICY "conversations_insert_creator" ON public.conversations FOR INSERT TO authenticated WITH CHECK (auth.uid() = created_by);
DROP POLICY IF EXISTS "conversations_update_creator" ON public.conversations;
CREATE POLICY "conversations_update_creator" ON public.conversations FOR UPDATE TO authenticated USING (auth.uid() = created_by) WITH CHECK (auth.uid() = created_by);
DROP POLICY IF EXISTS "conversations_delete_creator" ON public.conversations;
CREATE POLICY "conversations_delete_creator" ON public.conversations FOR DELETE TO authenticated USING (auth.uid() = created_by);

DROP POLICY IF EXISTS "conversation_members_select_self" ON public.conversation_members;
CREATE POLICY "conversation_members_select_self" ON public.conversation_members FOR SELECT TO authenticated USING (auth.uid() = user_id);
DROP POLICY IF EXISTS "conversation_members_insert_self" ON public.conversation_members;
CREATE POLICY "conversation_members_insert_self" ON public.conversation_members FOR INSERT TO authenticated WITH CHECK (auth.uid() = user_id);
DROP POLICY IF EXISTS "conversation_members_update_self" ON public.conversation_members;
CREATE POLICY "conversation_members_update_self" ON public.conversation_members FOR UPDATE TO authenticated USING (auth.uid() = user_id) WITH CHECK (auth.uid() = user_id);
DROP POLICY IF EXISTS "conversation_members_delete_self" ON public.conversation_members;
CREATE POLICY "conversation_members_delete_self" ON public.conversation_members FOR DELETE TO authenticated USING (auth.uid() = user_id);

DROP POLICY IF EXISTS "messages_select_member" ON public.messages;
CREATE POLICY "messages_select_member" ON public.messages FOR SELECT TO authenticated USING (EXISTS (SELECT 1 FROM public.conversation_members cm WHERE cm.conversation_id = conversation_id AND cm.user_id = auth.uid()));
DROP POLICY IF EXISTS "messages_insert_member" ON public.messages;
CREATE POLICY "messages_insert_member" ON public.messages FOR INSERT TO authenticated WITH CHECK (auth.uid() = sender_id AND EXISTS (SELECT 1 FROM public.conversation_members cm WHERE cm.conversation_id = conversation_id AND cm.user_id = auth.uid()));
DROP POLICY IF EXISTS "messages_update_sender" ON public.messages;
CREATE POLICY "messages_update_sender" ON public.messages FOR UPDATE TO authenticated USING (auth.uid() = sender_id) WITH CHECK (auth.uid() = sender_id);
DROP POLICY IF EXISTS "messages_delete_sender" ON public.messages;
CREATE POLICY "messages_delete_sender" ON public.messages FOR DELETE TO authenticated USING (auth.uid() = sender_id);

DROP POLICY IF EXISTS "message_reads_select_allowed" ON public.message_reads;
CREATE POLICY "message_reads_select_allowed" ON public.message_reads FOR SELECT TO authenticated USING (auth.uid() = user_id OR EXISTS (SELECT 1 FROM public.messages m WHERE m.id = message_id AND m.sender_id = auth.uid()));
DROP POLICY IF EXISTS "message_reads_insert_self" ON public.message_reads;
CREATE POLICY "message_reads_insert_self" ON public.message_reads FOR INSERT TO authenticated WITH CHECK (auth.uid() = user_id AND EXISTS (SELECT 1 FROM public.messages m JOIN public.conversation_members cm ON cm.conversation_id = m.conversation_id WHERE m.id = message_id AND cm.user_id = auth.uid()));
DROP POLICY IF EXISTS "message_reads_update_self" ON public.message_reads;
CREATE POLICY "message_reads_update_self" ON public.message_reads FOR UPDATE TO authenticated USING (auth.uid() = user_id) WITH CHECK (auth.uid() = user_id);
DROP POLICY IF EXISTS "message_reads_delete_self" ON public.message_reads;
CREATE POLICY "message_reads_delete_self" ON public.message_reads FOR DELETE TO authenticated USING (auth.uid() = user_id);

DROP POLICY IF EXISTS "notifications_select_self" ON public.notifications;
CREATE POLICY "notifications_select_self" ON public.notifications FOR SELECT TO authenticated USING (auth.uid() = user_id);
DROP POLICY IF EXISTS "notifications_insert_self" ON public.notifications;
CREATE POLICY "notifications_insert_self" ON public.notifications FOR INSERT TO authenticated WITH CHECK (auth.uid() = user_id);
DROP POLICY IF EXISTS "notifications_update_self" ON public.notifications;
CREATE POLICY "notifications_update_self" ON public.notifications FOR UPDATE TO authenticated USING (auth.uid() = user_id) WITH CHECK (auth.uid() = user_id);
DROP POLICY IF EXISTS "notifications_delete_self" ON public.notifications;
CREATE POLICY "notifications_delete_self" ON public.notifications FOR DELETE TO authenticated USING (auth.uid() = user_id);

REVOKE EXECUTE ON FUNCTION public.set_updated_at() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.handle_new_user() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.create_friend_request(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_friend_request(uuid) TO authenticated;
REVOKE EXECUTE ON FUNCTION public.respond_to_friend_request(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.respond_to_friend_request(uuid, text) TO authenticated;
REVOKE EXECUTE ON FUNCTION public.remove_friendship(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.remove_friendship(uuid) TO authenticated;
REVOKE EXECUTE ON FUNCTION public.get_or_create_direct_conversation(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_or_create_direct_conversation(uuid) TO authenticated;
REVOKE EXECUTE ON FUNCTION public.create_group_conversation(text, uuid[]) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_group_conversation(text, uuid[]) TO authenticated;
REVOKE EXECUTE ON FUNCTION public.mark_conversation_read(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.mark_conversation_read(uuid) TO authenticated;

INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES ('avatars', 'avatars', true, 5242880, ARRAY['image/jpeg', 'image/png', 'image/webp'])
ON CONFLICT (id) DO UPDATE SET public = true, file_size_limit = 5242880, allowed_mime_types = ARRAY['image/jpeg', 'image/png', 'image/webp'];

INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES ('chat-attachments', 'chat-attachments', false, 10485760, ARRAY['image/jpeg', 'image/png', 'image/webp', 'application/pdf', 'text/plain'])
ON CONFLICT (id) DO UPDATE SET public = false, file_size_limit = 10485760, allowed_mime_types = ARRAY['image/jpeg', 'image/png', 'image/webp', 'application/pdf', 'text/plain'];

DROP POLICY IF EXISTS "avatars_public_read" ON storage.objects;
CREATE POLICY "avatars_public_read" ON storage.objects FOR SELECT TO public USING (bucket_id = 'avatars');
DROP POLICY IF EXISTS "avatars_insert_own_folder" ON storage.objects;
CREATE POLICY "avatars_insert_own_folder" ON storage.objects FOR INSERT TO authenticated WITH CHECK (bucket_id = 'avatars' AND (storage.foldername(name))[1] = auth.uid()::text);
DROP POLICY IF EXISTS "avatars_update_own_folder" ON storage.objects;
CREATE POLICY "avatars_update_own_folder" ON storage.objects FOR UPDATE TO authenticated USING (bucket_id = 'avatars' AND (storage.foldername(name))[1] = auth.uid()::text) WITH CHECK (bucket_id = 'avatars' AND (storage.foldername(name))[1] = auth.uid()::text);
DROP POLICY IF EXISTS "avatars_delete_own_folder" ON storage.objects;
CREATE POLICY "avatars_delete_own_folder" ON storage.objects FOR DELETE TO authenticated USING (bucket_id = 'avatars' AND (storage.foldername(name))[1] = auth.uid()::text);

DROP POLICY IF EXISTS "attachments_select_member" ON storage.objects;
CREATE POLICY "attachments_select_member" ON storage.objects FOR SELECT TO authenticated USING (
  bucket_id = 'chat-attachments'
  AND EXISTS (
    SELECT 1 FROM public.conversation_members cm
    WHERE cm.conversation_id = ((storage.foldername(name))[1])::uuid
      AND cm.user_id = auth.uid()
  )
);
DROP POLICY IF EXISTS "attachments_insert_member_owner_folder" ON storage.objects;
CREATE POLICY "attachments_insert_member_owner_folder" ON storage.objects FOR INSERT TO authenticated WITH CHECK (
  bucket_id = 'chat-attachments'
  AND (storage.foldername(name))[2] = auth.uid()::text
  AND EXISTS (
    SELECT 1 FROM public.conversation_members cm
    WHERE cm.conversation_id = ((storage.foldername(name))[1])::uuid
      AND cm.user_id = auth.uid()
  )
);
DROP POLICY IF EXISTS "attachments_update_owner_folder" ON storage.objects;
CREATE POLICY "attachments_update_owner_folder" ON storage.objects FOR UPDATE TO authenticated USING (
  bucket_id = 'chat-attachments' AND (storage.foldername(name))[2] = auth.uid()::text
) WITH CHECK (
  bucket_id = 'chat-attachments' AND (storage.foldername(name))[2] = auth.uid()::text
);
DROP POLICY IF EXISTS "attachments_delete_owner_folder" ON storage.objects;
CREATE POLICY "attachments_delete_owner_folder" ON storage.objects FOR DELETE TO authenticated USING (bucket_id = 'chat-attachments' AND (storage.foldername(name))[2] = auth.uid()::text);
