import { supabase } from '@/lib/supabase';

export type MessagingAccessStatus = {
  status: 'ACTIVE' | 'PAYMENT_REQUIRED' | 'PAYMENT_SETUP_REQUIRED';
  expires_at: string | null;
  monthly_price_npr: string;
  subscription_days: number;
  payments_enabled: boolean;
  qr_code_url: string | null;
  active_provider_key: string | null;
};

export type PaymentTransaction = {
  id: string;
  user_id: string;
  provider_key: string;
  amount_npr: string;
  customer_reference: string;
  status: 'pending' | 'verified' | 'rejected';
  rejection_reason: string | null;
  created_at: string;
  verified_at: string | null;
  customer_name?: string | null;
  customer_username?: string | null;
};

export type OwnerPaymentSettings = {
  payments_enabled: boolean;
  active_provider_key: string | null;
  qr_code_url: string | null;
  monthly_price_npr: string;
  subscription_days: number;
  environment: 'off' | 'test' | 'live';
  updated_at: string;
};

export type OwnerProvider = {
  id: string;
  display_name: string;
  is_enabled: boolean;
  environment: 'test' | 'live';
  has_credentials: boolean;
  updated_at: string;
};

export type OwnerPaymentMetrics = {
  total_requests: number;
  pending_payments: number;
  verified_payments: number;
  rejected_payments: number;
  active_subscriptions: number;
  expired_subscriptions: number;
  total_revenue_npr: string;
  month_revenue_npr: string;
  unused_pins: number;
};

export type OwnerPin = {
  id: string;
  pin: string;
  transaction_id: string;
  status: 'unused' | 'used' | 'revoked';
  used_by: string | null;
  used_at: string | null;
  expires_at: string;
  created_at: string;
};

export type OwnerAuditEntry = {
  id: string;
  actor_id: string | null;
  action: string;
  details: Record<string, unknown>;
  created_at: string;
};

const getError = (error: { message?: string } | null): Error | null => error ? new Error(error.message ?? 'Request failed') : null;

const rows = <T,>(data: unknown): T[] => (Array.isArray(data) ? (data as T[]) : []);

export async function getMessagingAccessStatus(): Promise<MessagingAccessStatus> {
  const { data, error } = await supabase.rpc('get_messaging_access_status');
  const requestError = getError(error);
  if (requestError) throw requestError;
  const row = rows<MessagingAccessStatus>(data)[0];
  if (!row) throw new Error('Messaging access status is unavailable');
  return row;
}

export async function getMyTransactions(): Promise<PaymentTransaction[]> {
  const { data, error } = await supabase
    .from('payment_transactions')
    .select('id, user_id, provider_key, amount_npr, customer_reference, status, rejection_reason, created_at, verified_at')
    .order('created_at', { ascending: false })
    .limit(20);
  const requestError = getError(error);
  if (requestError) throw requestError;
  return rows<PaymentTransaction>(data);
}

export async function requestMessagingAccess(providerKey: string, reference: string): Promise<string> {
  const { data, error } = await supabase.rpc('request_messaging_access', { p_provider_key: providerKey, p_reference: reference });
  const requestError = getError(error);
  if (requestError) throw requestError;
  if (!data) throw new Error('Payment request could not be created');
  return data as string;
}

export async function activateMessagingPin(pin: string): Promise<string> {
  const { data, error } = await supabase.rpc('activate_messaging_pin', { p_pin: pin });
  const requestError = getError(error);
  if (requestError) throw requestError;
  if (!data) throw new Error('PIN could not be activated');
  return data as string;
}

export async function getOwnerPaymentSettings(): Promise<OwnerPaymentSettings> {
  const { data, error } = await supabase.rpc('get_owner_payment_settings');
  const requestError = getError(error);
  if (requestError) throw requestError;
  const row = rows<OwnerPaymentSettings>(data)[0];
  if (!row) throw new Error('Payment settings are unavailable');
  return row;
}

export async function saveOwnerPaymentSettings(values: {
  enabled: boolean;
  providerKey: string | null;
  qrCodeUrl: string | null;
  monthlyPriceNpr: number;
  subscriptionDays: number;
  environment: 'off' | 'test' | 'live';
}): Promise<void> {
  const { error } = await supabase.rpc('upsert_payment_settings', {
    p_enabled: values.enabled,
    p_provider_key: values.providerKey,
    p_qr_code_url: values.qrCodeUrl,
    p_monthly_price_npr: values.monthlyPriceNpr,
    p_subscription_days: values.subscriptionDays,
    p_environment: values.environment,
  });
  const requestError = getError(error);
  if (requestError) throw requestError;
}

export async function getOwnerProviders(): Promise<OwnerProvider[]> {
  const { data, error } = await supabase.rpc('get_owner_payment_providers');
  const requestError = getError(error);
  if (requestError) throw requestError;
  return rows<OwnerProvider>(data);
}

export async function saveProviderConfig(providerId: string, isEnabled: boolean, environment: 'test' | 'live', credentials: Record<string, string> | null): Promise<void> {
  const { error } = await supabase.rpc('set_provider_config', {
    p_provider_id: providerId,
    p_is_enabled: isEnabled,
    p_environment: environment,
    p_credentials: credentials ? JSON.stringify(credentials) : null,
  });
  const requestError = getError(error);
  if (requestError) throw requestError;
}

export async function verifyPaymentTransaction(transactionId: string, approve: boolean, reason?: string): Promise<void> {
  const { error } = await supabase.rpc('verify_payment_transaction', { p_transaction_id: transactionId, p_approve: approve, p_reason: reason ?? null });
  const requestError = getError(error);
  if (requestError) throw requestError;
}

export async function generateAccessPin(transactionId: string): Promise<string> {
  const { data, error } = await supabase.rpc('generate_access_pin', { p_transaction_id: transactionId });
  const requestError = getError(error);
  if (requestError) throw requestError;
  if (!data) throw new Error('PIN could not be generated');
  return data as string;
}

export async function revokeAccessPin(pinId: string): Promise<void> {
  const { error } = await supabase.rpc('revoke_access_pin', { p_pin_id: pinId });
  const requestError = getError(error);
  if (requestError) throw requestError;
}

export async function getOwnerPaymentMetrics(): Promise<OwnerPaymentMetrics> {
  const { data, error } = await supabase.rpc('get_owner_payment_metrics');
  const requestError = getError(error);
  if (requestError) throw requestError;
  const row = rows<OwnerPaymentMetrics>(data)[0];
  if (!row) throw new Error('Payment metrics are unavailable');
  return row;
}

export async function getOwnerTransactions(): Promise<PaymentTransaction[]> {
  const { data, error } = await supabase
    .from('payment_transactions')
    .select('id, user_id, provider_key, amount_npr, customer_reference, status, rejection_reason, created_at, verified_at')
    .order('created_at', { ascending: false })
    .limit(100);
  const requestError = getError(error);
  if (requestError) throw requestError;
  return rows<PaymentTransaction>(data);
}

export async function getOwnerPins(): Promise<OwnerPin[]> {
  const { data, error } = await supabase
    .from('access_pins')
    .select('id, pin, transaction_id, status, used_by, used_at, expires_at, created_at')
    .order('created_at', { ascending: false })
    .limit(100);
  const requestError = getError(error);
  if (requestError) throw requestError;
  return rows<OwnerPin>(data);
}

export async function getOwnerAuditLog(): Promise<OwnerAuditEntry[]> {
  const { data, error } = await supabase
    .from('payment_audit_logs')
    .select('id, actor_id, action, details, created_at')
    .order('created_at', { ascending: false })
    .limit(60);
  const requestError = getError(error);
  if (requestError) throw requestError;
  return rows<OwnerAuditEntry>(data);
}
