import { ChangeEvent, FormEvent, useEffect, useMemo, useRef, useState } from 'react';
import type { Session } from '@supabase/supabase-js';
import {
  ArrowLeft,
  Bell,
  BadgeCheck,
  Banknote,
  Check,
  CheckCheck,
  ChevronDown,
  Crown,
  Download,
  FileText,
  Hash,
  Heart,
  Image as ImageIcon,
  Info,
  LogOut,
  Menu,
  MessageCircle,
  Mic,
  Paperclip,
  Phone,
  Plus,
  RefreshCw,
  Search,
  Send,
  Settings,
  ShieldCheck,
  Smile,
  Sparkles,
  UserPlus,
  UserRound,
  Users,
  Video,
  X,
} from 'lucide-react';
import {
  ConversationSummary,
  createAvatarUpload,
  createFriendRequest,
  createGroupConversation,
  Friendship,
  getAttachmentUrl,
  getConversationSummaries,
  getFounderMetrics,
  getFriendships,
  getMessages,
  getMyProfile,
  getNotifications,
  getOrCreateDirectConversation,
  getProfilesByIds,
  getReadMessageIds,
  markConversationRead,
  markNotificationRead,
  MessageRecord,
  NotificationRecord,
  Profile,
  PublicProfile,
  removeFriendship,
  respondToFriendRequest,
  searchProfiles,
  sendMessage,
  signIn,
  signOut,
  signUp,
  updatePresence,
  updateProfile,
  uploadAttachment,
} from '@/lib/messaging';
import { supabase } from '@/lib/supabase';
import MessagingAccess from '@/components/MessagingAccess';
import OwnerPayments from '@/components/OwnerPayments';

type AuthMode = 'login' | 'signup';
type SidebarView = 'chats' | 'friends' | 'owner' | 'access' | 'payments';
type AvatarSize = 'small' | 'medium' | 'large';
type OwnerMetricsShape = { total_users: number; online_users: number; pending_friend_requests: number; messages_today: number }; 

const APP_LOGO = '/file_00000000e27092119263ce16836ea374.png';
const SPLASH_LOGO = '/file_00000000cec4921183d0cdcbc9661179.png';

type AvatarProps = {
  name: string;
  avatarUrl?: string | null;
  online?: boolean | null;
  size?: AvatarSize;
};

type AuthGateProps = {
  mode: AuthMode;
  busy: boolean;
  error: string | null;
  notice: string | null;
  onModeChange: (mode: AuthMode) => void;
  onSubmit: (displayName: string, username: string, email: string, password: string) => Promise<void>; 
};

type ProfileModalProps = {
  profile: Profile;
  busy: boolean;
  onClose: () => void;
  onSave: (values: Pick<Profile, 'display_name' | 'username' | 'bio' | 'avatar_url'>) => Promise<void>;
  onUpload: (file: File) => Promise<void>;
  onSignOut: () => Promise<void>;
};

type GroupModalProps = {
  friends: PublicProfile[];
  busy: boolean;
  currentUserId: string;
  onClose: () => void;
  onCreate: (name: string, memberIds: string[]) => Promise<void>;
};

const initials = (name: string): string => name.split(' ').filter(Boolean).slice(0, 2).map((part: string) => part[0]).join('').toUpperCase() || 'HM';

const formatTime = (value: string): string => new Intl.DateTimeFormat(undefined, { hour: 'numeric', minute: '2-digit' }).format(new Date(value));

const formatListTime = (value: string | null): string => {
  if (!value) return '';
  const date = new Date(value);
  const now = new Date();
  if (date.toDateString() === now.toDateString()) return formatTime(value);
  return new Intl.DateTimeFormat(undefined, { month: 'short', day: 'numeric' }).format(date);
};

const friendlyError = (cause: unknown, fallback: string): string => {
  if (!(cause instanceof Error)) return fallback;
  if (cause.message.includes('supported') || cause.message.includes('characters') || cause.message.includes('Username must')) return cause.message;
  if (cause.message.toLowerCase().includes('invalid login')) return 'That email or password is not correct.';
  if (cause.message.toLowerCase().includes('already exists')) return 'That friend request already exists.';
  return fallback;
};

function Avatar({ name, avatarUrl, online, size = 'medium' }: AvatarProps) {
  return (
    <div className={`avatar avatar-${size} avatar-${name.charCodeAt(0) % 5}`}>
      {avatarUrl ? <img src={avatarUrl} alt="" /> : <span>{initials(name)}</span>}
      {online && <i className="online-dot" />}
    </div>
  );
}

function AuthGate({ mode, busy, error, notice, onModeChange, onSubmit }: AuthGateProps) {
  const [displayName, setDisplayName] = useState('');
  const [username, setUsername] = useState('');
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');

  const handleSubmit = async (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    await onSubmit(displayName, username, email, password);
  };

  return (
    <main className="auth-gate">
      <section className="auth-gate-card">
        <div className="auth-gate-brand">
          <img src={SPLASH_LOGO} alt="Hello Mittar" />
          <span>Hello Mittar</span>
        </div>
        <div className="auth-gate-copy">
          <span className="eyebrow">A happier way to connect</span>
          <h1>{mode === 'login' ? 'Welcome back to your people.' : 'Make room for more happy moments.'}</h1>
          <p>{mode === 'login' ? 'Sign in to continue the conversations that matter.' : 'Create a free account and bring your favorite people closer.'}</p>
          <small className="created-by">Created by Rajnish Kapoor</small>
        </div>
        <form className="auth-gate-form" onSubmit={handleSubmit}>
          {mode === 'signup' && <>
            <label className="auth-label">Your name<input required maxLength={80} value={displayName} onChange={(event) => setDisplayName(event.target.value)} placeholder="What should friends call you?" /></label>
            <label className="auth-label">Username<input required minLength={3} maxLength={32} pattern="[A-Za-z0-9_]{3,32}" value={username} onChange={(event) => setUsername(event.target.value)} placeholder="Choose a unique username" /></label>
          </>}
          <label className="auth-label">Email address<input required type="email" value={email} onChange={(event) => setEmail(event.target.value)} placeholder="you@example.com" /></label>
          <label className="auth-label">Password<input required minLength={8} type="password" value={password} onChange={(event) => setPassword(event.target.value)} placeholder="At least 8 characters" /></label>
          {error && <p className="form-error">{error}</p>}
          {notice && <p className="form-notice">{notice}</p>}
          <button className="primary-auth-button" disabled={busy} type="submit">{busy ? 'Please wait…' : mode === 'login' ? 'Sign in' : 'Create account'} <ArrowLeft size={17} /></button>
        </form>
        <div className="auth-switch">{mode === 'login' ? 'New to Hello Mittar?' : 'Already have an account?'} <button onClick={() => onModeChange(mode === 'login' ? 'signup' : 'login')}>{mode === 'login' ? 'Create an account' : 'Sign in'}</button></div>
        <div className="auth-privacy"><ShieldCheck size={14} /> Your conversations are private and secure.</div>
      </section>
    </main>
  );
}

function ProfileModal({ profile, busy, onClose, onSave, onUpload, onSignOut }: ProfileModalProps) {
  const [displayName, setDisplayName] = useState(profile.display_name);
  const [username, setUsername] = useState(profile.username ?? '');
  const [bio, setBio] = useState(profile.bio);
  const fileInputRef = useRef<HTMLInputElement>(null);

  const handleSubmit = async (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    await onSave({ display_name: displayName.trim(), username: username.trim() || null, bio: bio.trim(), avatar_url: profile.avatar_url });
  };

  const handleAvatarChange = async (event: ChangeEvent<HTMLInputElement>) => {
    const file = event.target.files?.[0];
    if (!file) return;
    await onUpload(file);
    event.target.value = '';
  };

  return (
    <div className="modal-backdrop" onClick={onClose}>
      <section className="profile-modal profile-editor" onClick={(event) => event.stopPropagation()}>
        <button className="modal-close" onClick={onClose} aria-label="Close profile"><X size={18} /></button>
        <div className="profile-hero">
          <button className="avatar-upload" onClick={() => fileInputRef.current?.click()} aria-label="Change profile picture"><Avatar name={profile.display_name} avatarUrl={profile.avatar_url} online={profile.is_online} size="large" /><span><ImageIcon size={15} /></span></button>
          <input ref={fileInputRef} className="hidden-input" type="file" accept="image/jpeg,image/png,image/webp" onChange={handleAvatarChange} />
          <span className="status-pill"><Check size={12} /> {profile.is_online ? 'Online' : 'Away'}</span>
        </div>
        <h2>Your profile</h2>
        <p>Tell your friends a little more about you.</p>
        <form onSubmit={handleSubmit}>
          <label className="auth-label">Display name<input required value={displayName} onChange={(event) => setDisplayName(event.target.value)} /></label>
          <label className="auth-label">Username<input value={username} onChange={(event) => setUsername(event.target.value)} placeholder="Optional" /></label>
          <label className="auth-label">About you<textarea value={bio} onChange={(event) => setBio(event.target.value)} placeholder="A little hello goes a long way." rows={3} /></label>
          <button className="primary-auth-button" disabled={busy} type="submit">{busy ? 'Saving…' : 'Save profile'} <Check size={17} /></button>
        </form>
        <button className="logout-button" disabled={busy} onClick={() => void onSignOut()}><LogOut size={17} /> Sign out</button>
      </section>
    </div>
  );
}

function GroupModal({ friends, busy, currentUserId, onClose, onCreate }: GroupModalProps) {
  const [name, setName] = useState('');
  const [memberIds, setMemberIds] = useState<string[]>([]);

  const toggleMember = (userId: string) => {
    setMemberIds((current) => current.includes(userId) ? current.filter((id: string) => id !== userId) : [...current, userId]);
  };

  const handleSubmit = async (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    await onCreate(name.trim(), [currentUserId, ...memberIds]);
  };

  return (
    <div className="modal-backdrop" onClick={onClose}>
      <section className="profile-modal group-modal" onClick={(event) => event.stopPropagation()}>
        <button className="modal-close" onClick={onClose} aria-label="Close group creator"><X size={18} /></button>
        <span className="eyebrow">Bring people together</span>
        <h2>Start a group chat</h2>
        <p>Choose a name and add friends you want in the room.</p>
        <form onSubmit={handleSubmit}>
          <label className="auth-label">Group name<input required maxLength={80} value={name} onChange={(event) => setName(event.target.value)} placeholder="Weekend plans" /></label>
          <div className="member-picker">
            <span className="picker-label">Add friends</span>
            {friends.length === 0 ? <div className="picker-empty">Add a friend first to start a group.</div> : friends.map((friend) => (
              <button type="button" key={friend.id} className={`member-option ${memberIds.includes(friend.id) ? 'selected' : ''}`} onClick={() => toggleMember(friend.id)}>
                <Avatar name={friend.display_name} avatarUrl={friend.avatar_url} online={friend.is_online} size="small" />
                <span><strong>{friend.display_name}</strong><small>{friend.username ? `@${friend.username}` : 'Friend'}</small></span>
                <span className="member-check">{memberIds.includes(friend.id) && <Check size={14} />}</span>
              </button>
            ))}
          </div>
          <button className="primary-auth-button" disabled={busy || memberIds.length === 0} type="submit">{busy ? 'Creating…' : 'Create group'} <Users size={17} /></button>
        </form>
      </section>
    </div>
  );
}

function OwnerDashboard({ metrics, loading, error, onRefresh }: { metrics: OwnerMetricsShape | null; loading: boolean; error: string | null; onRefresh: () => void }) {
  const cards = metrics ? [
    { label: 'Registered users', value: metrics.total_users, icon: Users },
    { label: 'Online now', value: metrics.online_users, icon: UserRound },
    { label: 'Pending requests', value: metrics.pending_friend_requests, icon: UserPlus },
    { label: 'Messages today', value: metrics.messages_today, icon: MessageCircle },
  ] : [];

  return <section className="owner-dashboard">
    <header className="owner-dashboard-header">
      <div><span className="eyebrow">Private owner area</span><h2><Crown size={22} /> Owner Dashboard</h2><p>Welcome, Rajnish Kapoor. This area is protected by a server-side owner check.</p></div>
      <button className="owner-refresh" onClick={onRefresh} disabled={loading}><RefreshCw size={16} className={loading ? 'spin' : ''} /> {loading ? 'Refreshing' : 'Refresh'}</button>
    </header>
    {error ? <div className="owner-error">{error}</div> : loading && !metrics ? <div className="owner-loading">Loading owner metrics…</div> : <>
      <div className="owner-metric-grid">{cards.map(({ label, value, icon: Icon }) => <div className="owner-metric" key={label}><span className="owner-metric-icon"><Icon size={18} /></span><span><small>{label}</small><strong>{value.toLocaleString()}</strong></span></div>)}</div>
      <div className="owner-security-card"><ShieldCheck size={20} /><div><strong>Owner access is protected</strong><p>The dashboard is visible only when the account has the protected <code>app_metadata.role = owner</code> claim. The database checks this again before returning metrics.</p></div></div>
      <div className="owner-scope-card"><span className="eyebrow">Control scope</span><h3>Messaging operations are active</h3><p>Account moderation, user reports, app settings, and account actions need their own data model and audited workflows before they can be safely enabled. No destructive admin action is exposed in the browser.</p></div>
    </>}
  </section>;
}

function App() {
  const [session, setSession] = useState<Session | null>(null);
  const [authLoading, setAuthLoading] = useState(true);
  const [authMode, setAuthMode] = useState<AuthMode>('login');
  const [authBusy, setAuthBusy] = useState(false);
  const [authError, setAuthError] = useState<string | null>(null);
  const [authNotice, setAuthNotice] = useState<string | null>(null);
  const [profile, setProfile] = useState<Profile | null>(null);
  const [conversations, setConversations] = useState<ConversationSummary[]>([]);
  const [messages, setMessages] = useState<Record<string, MessageRecord[]>>({});
  const [readMessageIds, setReadMessageIds] = useState<Set<string>>(new Set());
  const [friendships, setFriendships] = useState<Friendship[]>([]);
  const [friendProfiles, setFriendProfiles] = useState<Record<string, PublicProfile>>({});
  const [notifications, setNotifications] = useState<NotificationRecord[]>([]);
  const [selectedId, setSelectedId] = useState<string | null>(null);
  const [sidebarView, setSidebarView] = useState<SidebarView>('chats');
  const [search, setSearch] = useState('');
  const [mobileView, setMobileView] = useState<'inbox' | 'chat'>('inbox');
  const [showProfile, setShowProfile] = useState(false);
  const [showNotifications, setShowNotifications] = useState(false);
  const [showGroupModal, setShowGroupModal] = useState(false);
  const [actionBusy, setActionBusy] = useState<string | null>(null);
  const [dataError, setDataError] = useState<string | null>(null);
  const [friendSearchResults, setFriendSearchResults] = useState<PublicProfile[]>([]);
  const [draft, setDraft] = useState('');
  const [friendSearchLoading, setFriendSearchLoading] = useState(false);
  const [ownerLoading, setOwnerLoading] = useState(false);
  const [ownerError, setOwnerError] = useState<string | null>(null);
  const [ownerMetrics, setOwnerMetrics] = useState<OwnerMetricsShape | null>(null);
  const fileInputRef = useRef<HTMLInputElement>(null);

  const currentUserId = session?.user.id ?? '';
  const selectedConversation = conversations.find((conversation) => conversation.conversation_id === selectedId) ?? null;
  const unreadNotificationCount = notifications.filter((notification) => !notification.read_at).length;

  const refreshConversations = async (): Promise<void> => {
    const nextConversations = await getConversationSummaries();
    setConversations(nextConversations);
    setSelectedId((current) => current && nextConversations.some((conversation) => conversation.conversation_id === current) ? current : nextConversations[0]?.conversation_id ?? null);
  };

  const refreshFriendships = async (): Promise<void> => {
    const nextFriendships = await getFriendships();
    setFriendships(nextFriendships);
    const profileIds = Array.from(new Set(nextFriendships.flatMap((friendship) => [friendship.requester_id, friendship.addressee_id]).filter((id: string) => id !== currentUserId)));
    const nextProfiles = await getProfilesByIds(profileIds);
    setFriendProfiles(Object.fromEntries(nextProfiles.map((friend: PublicProfile) => [friend.id, friend])));
  };

  const refreshNotifications = async (): Promise<void> => {
    setNotifications(await getNotifications());
  };

  useEffect(() => {
    let mounted = true;
    void supabase.auth.getSession().then(({ data }) => {
      if (mounted) {
        setSession(data.session);
        setAuthLoading(false);
      }
    });
    const { data: authSubscription } = supabase.auth.onAuthStateChange((_event, nextSession) => {
      setSession(nextSession);
      setAuthLoading(false);
    });
    return () => {
      mounted = false;
      authSubscription.subscription.unsubscribe();
    };
  }, []);

  useEffect(() => {
    if (!session) {
      setProfile(null);
      setConversations([]);
      setMessages({});
      setFriendships([]);
      setFriendProfiles({});
      setNotifications([]);
      setSelectedId(null);
      return;
    }
    let cancelled = false;
    setDataError(null);
    void Promise.all([getMyProfile(session.user.id), getConversationSummaries(), getFriendships(), getNotifications()])
      .then(async ([nextProfile, nextConversations, nextFriendships, nextNotifications]) => {
        if (cancelled) return;
        setProfile(nextProfile);
        setConversations(nextConversations);
        setSelectedId(nextConversations[0]?.conversation_id ?? null);
        setFriendships(nextFriendships);
        setNotifications(nextNotifications);
        const profileIds = Array.from(new Set(nextFriendships.flatMap((friendship) => [friendship.requester_id, friendship.addressee_id]).filter((id: string) => id !== session.user.id)));
        const nextProfiles = await getProfilesByIds(profileIds);
        if (!cancelled) setFriendProfiles(Object.fromEntries(nextProfiles.map((friend: PublicProfile) => [friend.id, friend])));
      })
      .catch(() => {
        if (!cancelled) setDataError('We could not load your Hello Mittar space. Please refresh and try again.');
      });
    return () => {
      cancelled = true;
    };
  }, [session]);

  useEffect(() => {
    if (!session) return;
    void updatePresence(session.user.id, true).catch(() => undefined);
    const setPresence = (): void => {
      void updatePresence(session.user.id, document.visibilityState === 'visible').catch(() => undefined);
    };
    document.addEventListener('visibilitychange', setPresence);
    return () => {
      document.removeEventListener('visibilitychange', setPresence);
      void updatePresence(session.user.id, false).catch(() => undefined);
    };
  }, [session?.user.id]);

  useEffect(() => {
    if (!session) return;
    const channel = supabase
      .channel(`hello-mittar-${session.user.id}`)
      .on('postgres_changes', { event: 'INSERT', schema: 'public', table: 'messages' }, (payload) => {
        const row = payload.new as MessageRecord;
        setMessages((current) => {
          const existing = current[row.conversation_id] ?? [];
          if (existing.some((message) => message.id === row.id)) return current;
          return { ...current, [row.conversation_id]: [...existing, row] };
        });
        void refreshConversations().catch(() => undefined);
      })
      .on('postgres_changes', { event: 'INSERT', schema: 'public', table: 'notifications', filter: `user_id=eq.${session.user.id}` }, () => {
        void refreshNotifications().catch(() => undefined);
      })
      .on('postgres_changes', { event: 'UPDATE', schema: 'public', table: 'profiles' }, (payload) => {
        const row = payload.new as Profile;
        if (row.id === session.user.id) setProfile(row);
        setFriendProfiles((current) => current[row.id] ? { ...current, [row.id]: row } : current);
      })
      .subscribe();
    return () => {
      void supabase.removeChannel(channel);
    };
  }, [session?.user.id]);

  useEffect(() => {
    if (!session || !selectedId) return;
    let cancelled = false;
    void Promise.all([getMessages(selectedId), getReadMessageIds(selectedId, session.user.id)])
      .then(([nextMessages, nextReadIds]) => {
        if (cancelled) return;
        setMessages((current) => ({ ...current, [selectedId]: nextMessages }));
        setReadMessageIds((current) => new Set([...current, ...nextReadIds]));
        void markConversationRead(selectedId).then(() => refreshConversations()).catch(() => undefined);
      })
      .catch(() => {
        if (!cancelled) setDataError('We could not load this conversation. Please try again.');
      });
    return () => {
      cancelled = true;
    };
  }, [selectedId, session?.user.id]);

  useEffect(() => {
    if (!session || sidebarView !== 'friends' || search.trim().length < 2) {
      setFriendSearchResults([]);
      setFriendSearchLoading(false);
      return;
    }
    let cancelled = false;
    setFriendSearchLoading(true);
    void searchProfiles(search, session.user.id)
      .then((results) => { if (!cancelled) { setFriendSearchResults(results); setFriendSearchLoading(false); } })
      .catch(() => { if (!cancelled) { setDataError('Friend search is unavailable right now.'); setFriendSearchLoading(false); } });
    return () => {
      cancelled = true;
    };
  }, [search, sidebarView, session?.user.id]);

  const handleAuthSubmit = async (displayName: string, username: string, email: string, password: string): Promise<void> => {
    setAuthBusy(true);
    setAuthError(null);
    setAuthNotice(null);
    try {
      if (authMode === 'login') {
        await signIn(email, password);
      } else {
        const hasSession = await signUp(displayName, username, email, password);
        if (!hasSession) setAuthNotice('Check your email to confirm your account, then come back to sign in.');
      }
    } catch (cause) {
      setAuthError(friendlyError(cause, authMode === 'login' ? 'We could not sign you in. Please check your details.' : 'We could not create your account. Please try again.'));
    } finally {
      setAuthBusy(false);
    }
  };

  const handleSend = async (event: FormEvent<HTMLFormElement>): Promise<void> => {
    event.preventDefault();
    if (!selectedId || !draft.trim()) return;
    const text = draft.trim();
    setDraft('');
    try {
      const message = await sendMessage(selectedId, text);
      setMessages((current) => {
        const existing = current[selectedId] ?? [];
        return existing.some((item) => item.id === message.id) ? current : { ...current, [selectedId]: [...existing, message] };
      });
      await refreshConversations();
    } catch {
      setDraft(text);
      setDataError('Your message could not be sent. Please try again.');
    }
  };

  const handleFile = async (event: ChangeEvent<HTMLInputElement>): Promise<void> => {
    const file = event.target.files?.[0];
    if (!file || !selectedId) return;
    setActionBusy('attachment');
    try {
      const message = await uploadAttachment(selectedId, currentUserId, file);
      setMessages((current) => ({ ...current, [selectedId]: [...(current[selectedId] ?? []), message] }));
      await refreshConversations();
    } catch (cause) {
      setDataError(friendlyError(cause, 'This attachment could not be sent.'));
    } finally {
      setActionBusy(null);
      event.target.value = '';
    }
  };

  const handleFriendRequest = async (userId: string): Promise<void> => {
    setActionBusy(userId);
    try {
      await createFriendRequest(userId);
      await refreshFriendships();
    } catch (cause) {
      setDataError(friendlyError(cause, 'This friend request could not be sent.'));
    } finally {
      setActionBusy(null);
    }
  };

  const handleFriendResponse = async (friendshipId: string, status: 'accepted' | 'declined'): Promise<void> => {
    setActionBusy(friendshipId);
    try {
      await respondToFriendRequest(friendshipId, status);
      await Promise.all([refreshFriendships(), refreshNotifications()]);
    } catch {
      setDataError('We could not update that friend request. Please try again.');
    } finally {
      setActionBusy(null);
    }
  };

  const handleRemoveFriend = async (friendshipId: string): Promise<void> => {
    setActionBusy(friendshipId);
    try {
      await removeFriendship(friendshipId);
      await refreshFriendships();
    } catch {
      setDataError('We could not remove that friendship. Please try again.');
    } finally {
      setActionBusy(null);
    }
  };

  const handleStartConversation = async (userId: string): Promise<void> => {
    setActionBusy(userId);
    try {
      const conversationId = await getOrCreateDirectConversation(userId);
      await refreshConversations();
      setSelectedId(conversationId);
      setSidebarView('chats');
      setMobileView('chat');
    } catch {
      setDataError('We could not open that conversation. Please try again.');
    } finally {
      setActionBusy(null);
    }
  };

  const handleCreateGroup = async (name: string, memberIds: string[]): Promise<void> => {
    setActionBusy('group');
    try {
      const conversationId = await createGroupConversation(name, memberIds);
      await refreshConversations();
      setSelectedId(conversationId);
      setShowGroupModal(false);
      setMobileView('chat');
    } catch (cause) {
      setDataError(friendlyError(cause, 'This group could not be created. Please try again.'));
    } finally {
      setActionBusy(null);
    }
  };

  const handleProfileSave = async (values: Pick<Profile, 'display_name' | 'username' | 'bio' | 'avatar_url'>): Promise<void> => {
    if (!profile) return;
    setActionBusy('profile');
    try {
      setProfile(await updateProfile(profile.id, values));
      setShowProfile(false);
    } catch {
      setDataError('Your profile could not be saved. Please try again.');
    } finally {
      setActionBusy(null);
    }
  };

  const handleAvatarUpload = async (file: File): Promise<void> => {
    if (!profile) return;
    setActionBusy('profile');
    try {
      const avatarUrl = await createAvatarUpload(profile.id, file);
      setProfile(await updateProfile(profile.id, { display_name: profile.display_name, username: profile.username, bio: profile.bio, avatar_url: avatarUrl }));
    } catch (cause) {
      setDataError(friendlyError(cause, 'Your profile picture could not be uploaded.'));
    } finally {
      setActionBusy(null);
    }
  };

  const handleSignOut = async (): Promise<void> => {
    setActionBusy('signout');
    try {
      await signOut();
      setShowProfile(false);
    } catch {
      setDataError('We could not sign you out. Please try again.');
    } finally {
      setActionBusy(null);
    }
  };

  const isOwner = session?.user.app_metadata?.role === 'owner';

  useEffect(() => {
    if (!isOwner || sidebarView !== 'owner') return;
    let cancelled = false;
    setOwnerLoading(true);
    setOwnerError(null);
    void getFounderMetrics()
      .then((nextMetrics) => { if (!cancelled) setOwnerMetrics(nextMetrics); })
      .catch(() => { if (!cancelled) setOwnerError('Owner metrics are unavailable right now.'); })
      .finally(() => { if (!cancelled) setOwnerLoading(false); });
    return () => { cancelled = true; };
  }, [isOwner, sidebarView]);

  const refreshOwnerMetrics = (): void => {
    setSidebarView('owner');
  };

  const acceptedFriends = useMemo(() => friendships.filter((friendship) => friendship.status === 'accepted').map((friendship) => friendProfiles[friendship.requester_id === currentUserId ? friendship.addressee_id : friendship.requester_id]).filter((friend: PublicProfile | undefined): friend is PublicProfile => Boolean(friend)), [currentUserId, friendProfiles, friendships]);
  const incomingRequests = useMemo(() => friendships.filter((friendship) => friendship.status === 'pending' && friendship.addressee_id === currentUserId), [currentUserId, friendships]);

  const friendStatus = (userId: string): Friendship | undefined => friendships.find((friendship) => friendship.requester_id === userId || friendship.addressee_id === userId);
  const visibleMessages = selectedId ? messages[selectedId] ?? [] : [];

  if (authLoading) return <div className="loading-screen"><img src={SPLASH_LOGO} alt="Hello Mittar" /><span>Opening your happy space…</span></div>;
  if (!session || !profile) return <AuthGate mode={authMode} busy={authBusy} error={authError} notice={authNotice} onModeChange={(mode) => { setAuthMode(mode); setAuthError(null); setAuthNotice(null); }} onSubmit={handleAuthSubmit} />;

  return (
    <div className={`app-shell ${mobileView === 'chat' ? 'mobile-chat-open' : ''}`}>
      <aside className="sidebar">
        <header className="sidebar-header">
          <div className="brand-lockup"><img src={APP_LOGO} alt="Hello Mittar logo" /><div><strong>Hello Mittar</strong><span>Share the good stuff</span></div></div>
          <button className="icon-button menu-button" aria-label="Open menu"><Menu size={20} /></button>
        </header>

        <div className="profile-strip">
          <button className="profile-button" onClick={() => setShowProfile(true)}><Avatar name={profile.display_name} avatarUrl={profile.avatar_url} online={profile.is_online} /><span className="profile-copy"><strong>{profile.display_name}</strong><small>{profile.is_online ? 'Available to chat' : 'Away for now'}</small></span><ChevronDown size={16} /></button>
          <button className="icon-button notification-button" aria-label="Notifications" onClick={() => setShowNotifications((current) => !current)}><Bell size={19} />{unreadNotificationCount > 0 && <i />}</button>
          {showNotifications && <div className="notification-popover"><strong>{unreadNotificationCount ? `${unreadNotificationCount} new notification${unreadNotificationCount === 1 ? '' : 's'}` : 'All caught up'}</strong>{notifications.slice(0, 3).map((notification) => <button key={notification.id} className="notification-item" onClick={() => void markNotificationRead(notification.id).then(refreshNotifications).catch(() => undefined)}><span>{notification.notification_type === 'message' ? 'New message' : notification.notification_type === 'friend_request' ? 'New friend request' : 'Friend request accepted'}</span><small>{formatListTime(notification.created_at)}</small></button>)}</div>}
        </div>

        <nav className="sidebar-nav" aria-label="Main navigation">
          <button className={`nav-item ${sidebarView === 'chats' ? 'active' : ''}`} onClick={() => { setSidebarView('chats'); setSearch(''); }}><MessageCircle size={18} /><span>Chats</span>{conversations.some((conversation) => conversation.unread_count > 0) && <b>{conversations.reduce((total, conversation) => total + conversation.unread_count, 0)}</b>}</button>
          <button className={`nav-item ${sidebarView === 'friends' ? 'active' : ''}`} onClick={() => { setSidebarView('friends'); setSearch(''); }}><Users size={18} /><span>Friends</span>{incomingRequests.length > 0 && <b>{incomingRequests.length}</b>}</button>
          <button className="nav-item" onClick={() => { setSidebarView('friends'); setSearch(''); }}><UserPlus size={18} /><span>Find people</span></button>
          <button className={`nav-item ${sidebarView === 'access' ? 'active' : ''}`} onClick={() => { setSidebarView('access'); setSearch(''); }}><BadgeCheck size={18} /><span>Access</span></button>
          {isOwner && <button className={`nav-item ${sidebarView === 'owner' ? 'active' : ''}`} onClick={() => { setSidebarView('owner'); setSearch(''); }}><Crown size={18} /><span>Owner</span></button>}
          {isOwner && <button className={`nav-item ${sidebarView === 'payments' ? 'active' : ''}`} onClick={() => { setSidebarView('payments'); setSearch(''); }}><Banknote size={18} /><span>Payments</span></button>}
        </nav>

        {sidebarView !== 'owner' && sidebarView !== 'payments' && <>
          <div className="inbox-heading"><div><span className="eyebrow">Your space</span><h1>{sidebarView === 'chats' ? <>Messages <span>({conversations.length})</span></> : <>Friends <span>({acceptedFriends.length})</span></>}</h1></div><button className="add-button" aria-label={sidebarView === 'chats' ? 'Create group chat' : 'Find friends'} onClick={() => sidebarView === 'chats' ? setShowGroupModal(true) : setSearch('')}><Plus size={18} /></button></div>
          <label className="search-field"><Search size={18} /><input value={search} onChange={(event) => setSearch(event.target.value)} placeholder={sidebarView === 'chats' ? 'Search conversations' : 'Search exact username or name'} />{search && <button type="button" onClick={() => setSearch('')} aria-label="Clear search"><X size={15} /></button>}</label>
        </>}

        <div className="conversation-list">
          {sidebarView === 'chats' ? (
            conversations.filter((conversation) => !search.trim() || (conversation.conversation_name ?? conversation.other_display_name ?? '').toLowerCase().includes(search.trim().toLowerCase())).map((conversation) => {
              const name = conversation.kind === 'direct' ? conversation.other_display_name ?? 'Hello Mittar friend' : conversation.conversation_name ?? 'Group chat';
              return <button key={conversation.conversation_id} className={`conversation-row ${selectedId === conversation.conversation_id ? 'selected' : ''}`} onClick={() => { setSelectedId(conversation.conversation_id); setMobileView('chat'); }}><Avatar name={name} avatarUrl={conversation.kind === 'direct' ? conversation.other_avatar_url : conversation.conversation_avatar_url} online={conversation.kind === 'direct' ? conversation.other_is_online : false} /><span className="conversation-details"><span className="conversation-name"><strong>{name}</strong>{conversation.kind === 'group' && <Hash size={12} />}</span><span className="conversation-preview">{conversation.kind === 'group' && <Users size={12} />}{conversation.last_message_body || (conversation.kind === 'group' ? `${conversation.member_count} members` : 'Start a conversation')}</span></span><span className="conversation-meta"><small>{formatListTime(conversation.last_message_at ?? conversation.updated_at)}</small>{conversation.unread_count > 0 && <b>{conversation.unread_count}</b>}</span></button>;
            })
          ) : (
            <>
              {search.trim().length >= 2 && friendSearchLoading && <div className="search-loading"><span className="spinner" /> Searching registered users…</div>}
              {search.trim().length >= 2 && !friendSearchLoading && friendSearchResults.map((friend) => { const status = friendStatus(friend.id); return <div className="friend-result" key={friend.id}><Avatar name={friend.display_name} avatarUrl={friend.avatar_url} online={friend.is_online} size="small" /><span><strong>{friend.display_name}</strong><small>{friend.username ? `@${friend.username}` : 'Hello Mittar member'}</small></span>{status?.status === 'accepted' ? <button className="tiny-action" onClick={() => void handleStartConversation(friend.id)} disabled={actionBusy === friend.id}><MessageCircle size={15} /></button> : status?.status === 'pending' ? <span className="pending-label">Pending</span> : <button className="tiny-action" onClick={() => void handleFriendRequest(friend.id)} disabled={actionBusy === friend.id}><UserPlus size={15} /></button>}</div>; })}
              {search.trim().length < 2 && incomingRequests.map((request) => { const friend = friendProfiles[request.requester_id]; if (!friend) return null; return <div className="friend-result request-result" key={request.id}><Avatar name={friend.display_name} avatarUrl={friend.avatar_url} online={friend.is_online} size="small" /><span><strong>{friend.display_name}</strong><small>Wants to be friends</small></span><button className="tiny-action accept" onClick={() => void handleFriendResponse(request.id, 'accepted')} disabled={actionBusy === request.id}><Check size={15} /></button><button className="tiny-action decline" onClick={() => void handleFriendResponse(request.id, 'declined')} disabled={actionBusy === request.id}><X size={15} /></button></div>; })}
              {search.trim().length < 2 && acceptedFriends.map((friend) => { const friendship = friendStatus(friend.id); return <div className="friend-result" key={friend.id}><Avatar name={friend.display_name} avatarUrl={friend.avatar_url} online={friend.is_online} size="small" /><span><strong>{friend.display_name}</strong><small>{friend.is_online ? 'Online now' : 'Friend'}</small></span><button className="tiny-action" onClick={() => void handleStartConversation(friend.id)} disabled={actionBusy === friend.id}><MessageCircle size={15} /></button><button className="tiny-action decline" onClick={() => friendship && void handleRemoveFriend(friendship.id)} disabled={actionBusy === friendship?.id}><X size={15} /></button></div>; })}
              {search.trim().length >= 2 && friendSearchResults.length === 0 && <div className="empty-search"><Search size={22} /><strong>No people found</strong><span>Try another name or username.</span></div>}
              {search.trim().length < 2 && incomingRequests.length === 0 && acceptedFriends.length === 0 && <div className="empty-search"><Users size={22} /><strong>Your friend list is empty</strong><span>Search for someone to send your first friend request.</span></div>}
            </>
          )}
          {sidebarView === 'chats' && conversations.length === 0 && <div className="empty-search"><MessageCircle size={22} /><strong>No conversations yet</strong><span>Find a friend to start talking.</span></div>}
        </div>

        <div className="sidebar-footer"><div className="daily-note"><Sparkles size={16} /><span><strong>Small joy of the day</strong><br />Send a kind message to someone.</span></div><button className="footer-link" onClick={() => setShowProfile(true)}><Settings size={16} /> Settings</button></div>
      </aside>

      <main className="chat-panel">
        {sidebarView === 'owner' && isOwner ? <OwnerDashboard metrics={ownerMetrics} loading={ownerLoading} error={ownerError} onRefresh={refreshOwnerMetrics} /> : sidebarView === 'payments' && isOwner ? <OwnerPayments busy={authBusy} onDataError={setDataError} /> : sidebarView === 'access' ? <MessagingAccess busy={authBusy} onDataError={setDataError} /> : selectedConversation ? <>
          <header className="chat-header"><button className="back-button icon-button" onClick={() => setMobileView('inbox')} aria-label="Back to chats"><ArrowLeft size={20} /></button><Avatar name={selectedConversation.kind === 'direct' ? selectedConversation.other_display_name ?? 'Hello Mittar friend' : selectedConversation.conversation_name ?? 'Group chat'} avatarUrl={selectedConversation.kind === 'direct' ? selectedConversation.other_avatar_url : selectedConversation.conversation_avatar_url} online={selectedConversation.kind === 'direct' ? selectedConversation.other_is_online : false} /><div className="chat-title"><strong>{selectedConversation.kind === 'direct' ? selectedConversation.other_display_name ?? 'Hello Mittar friend' : selectedConversation.conversation_name ?? 'Group chat'}</strong><span>{selectedConversation.kind === 'group' ? `${selectedConversation.member_count} members` : selectedConversation.other_is_online ? 'Online now' : selectedConversation.other_last_seen_at ? `Last seen ${formatListTime(selectedConversation.other_last_seen_at)}` : 'Offline'}</span></div><div className="chat-actions"><button className="icon-button" aria-label="Start audio call"><Phone size={19} /></button><button className="icon-button" aria-label="Start video call"><Video size={20} /></button><button className="icon-button" aria-label="Chat information"><Info size={19} /></button></div></header>
          <div className="chat-body"><div className="day-divider"><span>Conversation</span></div><div className="message-list">{visibleMessages.map((message, index) => { const mine = message.sender_id === currentUserId; const senderName = message.sender?.display_name ?? (mine ? profile.display_name : 'Hello Mittar friend'); const showSender = selectedConversation.kind === 'group' && !mine && (index === 0 || visibleMessages[index - 1]?.sender_id !== message.sender_id); return <div key={message.id} className={`message-row ${mine ? 'mine' : ''}`}>{!mine && <div className="message-avatar">{initials(senderName)}</div>}<div className="message-stack">{showSender && <span className="message-sender">{senderName}</span>}{message.attachment_path ? <div className="file-bubble"><div className="file-icon"><FileText size={19} /></div><div><strong>{message.attachment_name}</strong><small>{message.attachment_size ? `${(message.attachment_size / 1024 / 1024).toFixed(1)} MB` : 'File'} · {mine ? 'You' : 'Shared file'}</small></div><button aria-label="Download file" onClick={() => void getAttachmentUrl(message.attachment_path as string).then((url) => window.open(url, '_blank', 'noopener,noreferrer')).catch(() => setDataError('This attachment is unavailable.'))}><Download size={16} /></button></div> : <div className="message-bubble">{message.body}</div>}<span className="message-time">{formatTime(message.created_at)}{mine && <CheckCheck className={readMessageIds.has(message.id) ? 'read-receipt' : ''} size={14} />}</span></div></div>; })}</div>{visibleMessages.length === 0 && <div className="empty-chat-copy"><Heart size={25} /><strong>Start with a hello</strong><span>Your next happy conversation starts here.</span></div>}</div>
          <div className="composer-wrap"><div className="composer-hint"><ShieldCheck size={14} /> Your messages are private and secure</div><form className="composer" onSubmit={handleSend}><input ref={fileInputRef} className="hidden-input" type="file" accept="image/jpeg,image/png,image/webp,application/pdf,text/plain" onChange={(event) => void handleFile(event)} /><button type="button" className="composer-icon" aria-label="Attach file" disabled={actionBusy === 'attachment'} onClick={() => fileInputRef.current?.click()}><Paperclip size={19} /></button><button type="button" className="composer-icon image-icon" aria-label="Share image" disabled={actionBusy === 'attachment'} onClick={() => fileInputRef.current?.click()}><ImageIcon size={19} /></button><input value={draft} onChange={(event) => setDraft(event.target.value)} placeholder={`Message ${selectedConversation.kind === 'direct' ? selectedConversation.other_display_name?.split(' ')[0] ?? 'friend' : selectedConversation.conversation_name ?? 'the group'}`} aria-label="Write a message" /><button type="button" className="composer-icon smile-icon" aria-label="Add emoji"><Smile size={19} /></button>{draft.trim() ? <button className="send-button" type="submit" aria-label="Send message"><Send size={18} /></button> : <button className="mic-button" type="button" aria-label="Voice messages are coming soon"><Mic size={19} /></button>}</form></div>
        </> : <div className="no-conversation"><img src={APP_LOGO} alt="Hello Mittar" /><span className="eyebrow">Connect friends. Share happiness.</span><h2>Choose a conversation</h2><p>Find someone from the Friends tab or create a group to get started.</p><button className="primary-auth-button" onClick={() => setSidebarView('friends')}><UserPlus size={17} /> Find friends</button></div>}
      </main>

      {dataError && <div className="toast-error"><span>{dataError}</span><button onClick={() => setDataError(null)} aria-label="Dismiss error"><X size={15} /></button></div>}
      {showProfile && <ProfileModal profile={profile} busy={actionBusy === 'profile' || actionBusy === 'signout'} onClose={() => setShowProfile(false)} onSave={handleProfileSave} onUpload={handleAvatarUpload} onSignOut={handleSignOut} />}
      {showGroupModal && <GroupModal friends={acceptedFriends} busy={actionBusy === 'group'} currentUserId={currentUserId} onClose={() => setShowGroupModal(false)} onCreate={handleCreateGroup} />}
    </div>
  );
}

export default App;
