import { supabase } from '@/lib/supabase';

export type PublicProfile = {
  id: string;
  username: string | null;
  display_name: string;
  avatar_url: string | null;
  is_online: boolean;
};

export type Profile = PublicProfile & {
  bio: string;
  last_seen_at: string;
  created_at: string;
  updated_at: string;
};

export type ConversationSummary = {
  conversation_id: string;
  kind: 'direct' | 'group';
  conversation_name: string | null;
  conversation_avatar_url: string | null;
  updated_at: string;
  other_user_id: string | null;
  other_display_name: string | null;
  other_avatar_url: string | null;
  other_is_online: boolean | null;
  other_last_seen_at: string | null;
  member_count: number;
  last_message_body: string | null;
  last_message_at: string | null;
  unread_count: number;
};

export type Friendship = {
  id: string;
  requester_id: string;
  addressee_id: string;
  status: 'pending' | 'accepted' | 'declined';
  created_at: string;
  updated_at: string;
};

export type MessageRecord = {
  id: string;
  conversation_id: string;
  sender_id: string;
  body: string;
  attachment_name: string | null;
  attachment_path: string | null;
  attachment_type: string | null;
  attachment_size: number | null;
  created_at: string;
  sender?: Pick<Profile, 'display_name' | 'avatar_url'> | null;
};

export type FounderMetrics = {
  total_users: number;
  online_users: number;
  pending_friend_requests: number;
  messages_today: number;
};

export type NotificationRecord = {
  id: string;
  actor_id: string | null;
  notification_type: 'friend_request' | 'friend_accepted' | 'message';
  friendship_id: string | null;
  conversation_id: string | null;
  message_id: string | null;
  read_at: string | null;
  created_at: string;
};

const getError = (error: { message?: string } | null): Error | null => error ? new Error(error.message ?? 'Request failed') : null;

export async function getMyProfile(_userId: string): Promise<Profile> {
  const { data, error } = await supabase.rpc('get_my_profile');
  const requestError = getError(error);
  if (requestError) throw requestError;
  const profile = (data as Profile[] | null)?.[0];
  if (!profile) throw new Error('Profile not found');
  return profile;
}

export async function getProfilesByIds(userIds: string[]): Promise<PublicProfile[]> {
  if (userIds.length === 0) return [];
  const { data, error } = await supabase.from('profiles').select('id, username, display_name, avatar_url, is_online').in('id', userIds);
  const requestError = getError(error);
  if (requestError) throw requestError;
  return (data ?? []) as PublicProfile[];
}

export async function searchProfiles(query: string, _currentUserId: string): Promise<PublicProfile[]> {
  const trimmedQuery = query.trim();
  if (trimmedQuery.length < 2) return [];
  const { data, error } = await supabase.rpc('search_profiles', { search_term: trimmedQuery });
  const requestError = getError(error);
  if (requestError) throw requestError;
  return (data ?? []) as PublicProfile[];
}

export async function getConversationSummaries(): Promise<ConversationSummary[]> {
  const { data, error } = await supabase.rpc('get_conversation_summaries');
  const requestError = getError(error);
  if (requestError) throw requestError;
  return (data ?? []) as ConversationSummary[];
}

export async function getMessages(conversationId: string): Promise<MessageRecord[]> {
  const { data, error } = await supabase
    .from('messages')
    .select('id, conversation_id, sender_id, body, attachment_name, attachment_path, attachment_type, attachment_size, created_at, sender:profiles!messages_sender_id_fkey(display_name, avatar_url)')
    .eq('conversation_id', conversationId)
    .order('created_at', { ascending: true });
  const requestError = getError(error);
  if (requestError) throw requestError;
  return (data ?? []) as unknown as MessageRecord[];
}

export async function getFriendships(): Promise<Friendship[]> {
  const { data, error } = await supabase
    .from('friendships')
    .select('id, requester_id, addressee_id, status, created_at, updated_at')
    .order('created_at', { ascending: false });
  const requestError = getError(error);
  if (requestError) throw requestError;
  return (data ?? []) as Friendship[];
}

export async function getFounderMetrics(): Promise<FounderMetrics> {
  const { data, error } = await supabase.rpc('get_founder_metrics');
  const requestError = getError(error);
  if (requestError) throw requestError;
  const metrics = (data as FounderMetrics[] | null)?.[0];
  if (!metrics) throw new Error('Founder metrics are unavailable');
  return metrics;
}

export async function getNotifications(): Promise<NotificationRecord[]> {
  const { data, error } = await supabase
    .from('notifications')
    .select('id, actor_id, notification_type, friendship_id, conversation_id, message_id, read_at, created_at')
    .order('created_at', { ascending: false })
    .limit(40);
  const requestError = getError(error);
  if (requestError) throw requestError;
  return (data ?? []) as NotificationRecord[];
}

export async function signUp(displayName: string, username: string, email: string, password: string): Promise<boolean> {
  const { data, error } = await supabase.auth.signUp({
    email,
    password,
    options: { data: { display_name: displayName.trim(), username: username.trim() } },
  });
  const requestError = getError(error);
  if (requestError) throw requestError;
  return Boolean(data.session);
}

export async function signIn(email: string, password: string): Promise<void> {
  const { error } = await supabase.auth.signInWithPassword({ email, password });
  const requestError = getError(error);
  if (requestError) throw requestError;
}

export async function signOut(): Promise<void> {
  const { error } = await supabase.auth.signOut();
  const requestError = getError(error);
  if (requestError) throw requestError;
}

export async function updateProfile(_userId: string, values: Pick<Profile, 'display_name' | 'username' | 'bio' | 'avatar_url'>): Promise<Profile> {
  const { data, error } = await supabase.rpc('update_my_profile', {
    p_display_name: values.display_name,
    p_username: values.username,
    p_bio: values.bio,
    p_avatar_url: values.avatar_url,
  });
  const requestError = getError(error);
  if (requestError) throw requestError;
  const profile = (data as Profile[] | null)?.[0];
  if (!profile) throw new Error('Profile could not be updated');
  return profile;
}

export async function updatePresence(userId: string, isOnline: boolean): Promise<void> {
  const { error } = await supabase.from('profiles').update({ is_online: isOnline, last_seen_at: new Date().toISOString() }).eq('id', userId);
  const requestError = getError(error);
  if (requestError) throw requestError;
}

export async function createFriendRequest(targetUserId: string): Promise<void> {
  const { error } = await supabase.rpc('create_friend_request', { target_user_id: targetUserId });
  const requestError = getError(error);
  if (requestError) throw requestError;
}

export async function respondToFriendRequest(friendshipId: string, nextStatus: 'accepted' | 'declined'): Promise<void> {
  const { error } = await supabase.rpc('respond_to_friend_request', { friendship_id: friendshipId, next_status: nextStatus });
  const requestError = getError(error);
  if (requestError) throw requestError;
}

export async function removeFriendship(friendshipId: string): Promise<void> {
  const { error } = await supabase.rpc('remove_friendship', { friendship_id: friendshipId });
  const requestError = getError(error);
  if (requestError) throw requestError;
}

export async function getOrCreateDirectConversation(targetUserId: string): Promise<string> {
  const { data, error } = await supabase.rpc('get_or_create_direct_conversation', { target_user_id: targetUserId });
  const requestError = getError(error);
  if (requestError) throw requestError;
  if (!data) throw new Error('Conversation could not be created');
  return data as string;
}

export async function createGroupConversation(name: string, memberIds: string[]): Promise<string> {
  const { data, error } = await supabase.rpc('create_group_conversation', { p_name: name, p_member_ids: memberIds });
  const requestError = getError(error);
  if (requestError) throw requestError;
  if (!data) throw new Error('Group could not be created');
  return data as string;
}

export async function sendMessage(conversationId: string, body: string): Promise<MessageRecord> {
  const { data, error } = await supabase
    .from('messages')
    .insert({ conversation_id: conversationId, body: body.trim() })
    .select('id, conversation_id, sender_id, body, attachment_name, attachment_path, attachment_type, attachment_size, created_at, sender:profiles!messages_sender_id_fkey(display_name, avatar_url)')
    .maybeSingle();
  const requestError = getError(error);
  if (requestError) throw requestError;
  if (!data) throw new Error('Message could not be sent');
  return data as unknown as MessageRecord;
}

export async function uploadAttachment(conversationId: string, userId: string, file: File): Promise<MessageRecord> {
  const allowedTypes = new Set(['image/jpeg', 'image/png', 'image/webp', 'application/pdf', 'text/plain']);
  if (!allowedTypes.has(file.type) || file.size > 10485760) throw new Error('This file type or size is not supported');
  const safeName = file.name.replace(/[^a-zA-Z0-9._-]/g, '_');
  const path = `${conversationId}/${userId}/${crypto.randomUUID()}-${safeName}`;
  const { error: uploadError } = await supabase.storage.from('chat-attachments').upload(path, file, { contentType: file.type, upsert: false });
  const requestError = getError(uploadError);
  if (requestError) throw requestError;

  const { data, error } = await supabase
    .from('messages')
    .insert({
      conversation_id: conversationId,
      body: '',
      attachment_name: file.name,
      attachment_path: path,
      attachment_type: file.type,
      attachment_size: file.size,
    })
    .select('id, conversation_id, sender_id, body, attachment_name, attachment_path, attachment_type, attachment_size, created_at, sender:profiles!messages_sender_id_fkey(display_name, avatar_url)')
    .maybeSingle();
  const messageError = getError(error);
  if (messageError || !data) {
    await supabase.storage.from('chat-attachments').remove([path]);
    throw messageError ?? new Error('Attachment could not be sent');
  }
  return data as unknown as MessageRecord;
}

export async function createAvatarUpload(userId: string, file: File): Promise<string> {
  const allowedTypes = new Set(['image/jpeg', 'image/png', 'image/webp']);
  if (!allowedTypes.has(file.type) || file.size > 5242880) throw new Error('Profile pictures must be JPG, PNG, or WEBP files under 5 MB');
  const extension = file.type.split('/')[1] ?? 'jpg';
  const path = `${userId}/${crypto.randomUUID()}.${extension}`;
  const { error } = await supabase.storage.from('avatars').upload(path, file, { contentType: file.type, upsert: false });
  const requestError = getError(error);
  if (requestError) throw requestError;
  return supabase.storage.from('avatars').getPublicUrl(path).data.publicUrl;
}

export async function getReadMessageIds(conversationId: string, currentUserId: string): Promise<string[]> {
  const { data, error } = await supabase
    .from('message_reads')
    .select('message_id, user_id, messages!inner(conversation_id)')
    .eq('messages.conversation_id', conversationId)
    .neq('user_id', currentUserId);
  const requestError = getError(error);
  if (requestError) throw requestError;
  return ((data ?? []) as Array<{ message_id: string }>).map((receipt) => receipt.message_id);
}

export async function getAttachmentUrl(path: string): Promise<string> {
  const { data, error } = await supabase.storage.from('chat-attachments').createSignedUrl(path, 3600);
  const requestError = getError(error);
  if (requestError) throw requestError;
  if (!data?.signedUrl) throw new Error('Attachment is unavailable');
  return data.signedUrl;
}

export async function markConversationRead(conversationId: string): Promise<void> {
  const { error } = await supabase.rpc('mark_conversation_read', { p_conversation_id: conversationId });
  const requestError = getError(error);
  if (requestError) throw requestError;
}

export async function markNotificationRead(notificationId: string): Promise<void> {
  const { error } = await supabase.from('notifications').update({ read_at: new Date().toISOString() }).eq('id', notificationId);
  const requestError = getError(error);
  if (requestError) throw requestError;
}
