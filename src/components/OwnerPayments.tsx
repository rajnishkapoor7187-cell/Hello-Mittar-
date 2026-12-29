import { FormEvent, useEffect, useState } from 'react';
import { Banknote, Check, Crown, KeyRound, QrCode, RefreshCw, ShieldCheck, Users, X } from 'lucide-react';
import {
  generateAccessPin,
  getOwnerAuditLog,
  getOwnerPins,
  getOwnerPaymentMetrics,
  getOwnerPaymentSettings,
  getOwnerProviders,
  getOwnerTransactions,
  OwnerAuditEntry,
  OwnerPaymentMetrics,
  OwnerPaymentSettings,
  OwnerPin,
  OwnerProvider,
  PaymentTransaction,
  revokeAccessPin,
  saveOwnerPaymentSettings,
  saveProviderConfig,
  verifyPaymentTransaction,
} from '@/lib/payments';
import { getProfilesByIds, PublicProfile } from '@/lib/messaging';

const formatDateTime = (value: string): string => new Intl.DateTimeFormat(undefined, { day: 'numeric', month: 'short', hour: 'numeric', minute: '2-digit' }).format(new Date(value));

type Props = {
  busy: boolean;
  onDataError: (message: string) => void;
};

type SettingsForm = {
  enabled: boolean;
  providerKey: string;
  qrCodeUrl: string;
  monthlyPriceNpr: string;
  subscriptionDays: string;
  environment: 'off' | 'test' | 'live';
};

const toSettingsForm = (settings: OwnerPaymentSettings): SettingsForm => ({
  enabled: settings.payments_enabled,
  providerKey: settings.active_provider_key ?? '',
  qrCodeUrl: settings.qr_code_url ?? '',
  monthlyPriceNpr: String(Number(settings.monthly_price_npr)),
  subscriptionDays: String(settings.subscription_days),
  environment: settings.environment,
});

export default function OwnerPayments({ busy, onDataError }: Props) {
  const [settings, setSettings] = useState<OwnerPaymentSettings | null>(null);
  const [form, setForm] = useState<SettingsForm | null>(null);
  const [providers, setProviders] = useState<OwnerProvider[]>([]);
  const [metrics, setMetrics] = useState<OwnerPaymentMetrics | null>(null);
  const [transactions, setTransactions] = useState<PaymentTransaction[]>([]);
  const [pins, setPins] = useState<OwnerPin[]>([]);
  const [audit, setAudit] = useState<OwnerAuditEntry[]>([]);
  const [customerNames, setCustomerNames] = useState<Record<string, PublicProfile>>({});
  const [loading, setLoading] = useState(true);
  const [saveBusy, setSaveBusy] = useState(false);
  const [saveMessage, setSaveMessage] = useState<string | null>(null);
  const [saveError, setSaveError] = useState<string | null>(null);

  const load = (keepForm = false): void => {
    setLoading(true);
    void Promise.all([getOwnerPaymentSettings(), getOwnerProviders(), getOwnerPaymentMetrics(), getOwnerTransactions(), getOwnerPins(), getOwnerAuditLog()])
      .then(([nextSettings, nextProviders, nextMetrics, nextTransactions, nextPins, nextAudit]) => {
        setSettings(nextSettings);
        if (!keepForm) setForm(toSettingsForm(nextSettings));
        setProviders(nextProviders);
        setMetrics(nextMetrics);
        setTransactions(nextTransactions);
        setPins(nextPins);
        setAudit(nextAudit);
        const userIds = Array.from(new Set(nextTransactions.map((transaction) => transaction.user_id)));
        return getProfilesByIds(userIds).then((profiles) => {
          setCustomerNames(Object.fromEntries(profiles.map((profile: PublicProfile) => [profile.id, profile])));
        });
      })
      .catch(() => onDataError('Payment management data could not be loaded.'))
      .finally(() => setLoading(false));
  };

  useEffect(() => { load(); /* eslint-disable-line react-hooks/exhaustive-deps */ }, []);

  const handleSaveSettings = async (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    if (!form) return;
    const price = Number(form.monthlyPriceNpr);
    const days = Number(form.subscriptionDays);
    if (!Number.isFinite(price) || price < 1 || price > 10000) { setSaveError('Monthly price must be between NPR 1 and NPR 10,000.'); return; }
    if (!Number.isInteger(days) || days < 1 || days > 365) { setSaveError('Subscription duration must be between 1 and 365 days.'); return; }
    setSaveBusy(true);
    setSaveError(null);
    setSaveMessage(null);
    try {
      await saveOwnerPaymentSettings({
        enabled: form.enabled,
        providerKey: form.providerKey || null,
        qrCodeUrl: form.qrCodeUrl.trim() || null,
        monthlyPriceNpr: price,
        subscriptionDays: days,
        environment: form.environment,
      });
      setSaveMessage('Payment configuration saved.');
      load(true);
    } catch (cause) {
      setSaveError(cause instanceof Error ? cause.message : 'Payment settings could not be saved.');
    } finally {
      setSaveBusy(false);
    }
  };

  const handleToggleProvider = async (provider: OwnerProvider): Promise<void> => {
    try {
      await saveProviderConfig(provider.id, !provider.is_enabled, provider.environment, null);
      load(true);
    } catch (cause) {
      onDataError(cause instanceof Error ? cause.message : 'Provider could not be updated.');
    }
  };

  const handleReview = async (transaction: PaymentTransaction, approve: boolean): Promise<void> => {
    let reason: string | undefined;
    if (!approve) {
      reason = window.prompt('Reason for rejecting this payment request (shared with the customer):');
      if (reason === null) return;
    }
    try {
      await verifyPaymentTransaction(transaction.id, approve, reason);
      load(true);
    } catch (cause) {
      onDataError(cause instanceof Error ? cause.message : 'This payment could not be reviewed.');
    }
  };

  const handleGeneratePin = async (transaction: PaymentTransaction): Promise<void> => {
    try {
      const pin = await generateAccessPin(transaction.id);
      window.alert(`PIN generated for ${customerNames[transaction.user_id]?.display_name ?? 'customer'}: ${pin}\n\nSend this PIN to the customer. It expires in 7 days.`);
      load(true);
    } catch (cause) {
      onDataError(cause instanceof Error ? cause.message : 'PIN could not be generated.');
    }
  };

  const handleRevokePin = async (pin: OwnerPin): Promise<void> => {
    try {
      await revokeAccessPin(pin.id);
      load(true);
    } catch (cause) {
      onDataError(cause instanceof Error ? cause.message : 'PIN could not be revoked.');
    }
  };

  const metricCards = metrics ? [
    { label: 'Total requests', value: metrics.total_requests, icon: Banknote },
    { label: 'Pending', value: metrics.pending_payments, icon: RefreshCw },
    { label: 'Verified', value: metrics.verified_payments, icon: Check },
    { label: 'Rejected', value: metrics.rejected_payments, icon: X },
    { label: 'Active subs', value: metrics.active_subscriptions, icon: Users },
    { label: 'Expired subs', value: metrics.expired_subscriptions, icon: Users },
    { label: 'Total revenue', value: `NPR ${Number(metrics.total_revenue_npr).toFixed(0)}`, icon: Crown },
    { label: 'This month', value: `NPR ${Number(metrics.month_revenue_npr).toFixed(0)}`, icon: Banknote },
  ] : [];

  return (
    <section className="owner-dashboard">
      <header className="owner-dashboard-header">
        <div>
          <span className="eyebrow">Private owner area</span>
          <h2><Crown size={22} /> Payment Dashboard</h2>
          <p>NPR 10 monthly messaging access. Payments are disabled until you enable them here — no customer is ever charged in the meantime.</p>
        </div>
        <button className="owner-refresh" onClick={() => load(true)} disabled={loading}><RefreshCw size={16} className={loading ? 'spin' : ''} /> Refresh</button>
      </header>

      {loading && !metrics ? <div className="owner-loading">Loading payment data…</div> : <>
        <div className="owner-metric-grid">{metricCards.map(({ label, value, icon: Icon }) => <div className="owner-metric" key={label}><span className="owner-metric-icon"><Icon size={18} /></span><span><small>{label}</small><strong>{typeof value === 'number' ? value.toLocaleString() : value}</strong></span></div>)}</div>

        <form className="owner-scope-card" onSubmit={handleSaveSettings}>
          <span className="eyebrow">Payment configuration</span>
          <h3>{settings?.payments_enabled ? 'Payments are ENABLED' : 'Payments are DISABLED (PAYMENT_SETUP_REQUIRED)'}</h3>
          <p>Enable payments only when you have a real payment account and verified credentials. Nothing here pretends a gateway is connected.</p>
          {form && <>
            <div className="settings-grid">
              <label className="toggle-row"><input type="checkbox" checked={form.enabled} onChange={(event) => setForm({ ...form, enabled: event.target.checked })} /> Enable real payments</label>
              <label className="auth-label">Environment
                <select value={form.environment} onChange={(event) => setForm({ ...form, environment: event.target.value as SettingsForm['environment'] })}>
                  <option value="off">Off (setup required)</option>
                  <option value="test">Test mode</option>
                  <option value="live">Live mode</option>
                </select>
              </label>
              <label className="auth-label">Active provider
                <select value={form.providerKey} onChange={(event) => setForm({ ...form, providerKey: event.target.value })}>
                  <option value="">None selected</option>
                  {providers.filter((provider) => provider.is_enabled).map((provider) => <option key={provider.id} value={provider.id}>{provider.display_name}</option>)}
                </select>
              </label>
              <label className="auth-label">Monthly price (NPR)<input required type="number" min={1} max={10000} value={form.monthlyPriceNpr} onChange={(event) => setForm({ ...form, monthlyPriceNpr: event.target.value })} /></label>
              <label className="auth-label">Subscription duration (days)<input required type="number" min={1} max={365} value={form.subscriptionDays} onChange={(event) => setForm({ ...form, subscriptionDays: event.target.value })} /></label>
              <label className="auth-label">Payment QR code image URL<input value={form.qrCodeUrl} onChange={(event) => setForm({ ...form, qrCodeUrl: event.target.value })} placeholder="https://…/your-qr.png" /></label>
            </div>
            <button className="primary-auth-button" disabled={busy || saveBusy} type="submit"><QrCode size={17} /> {saveBusy ? 'Saving…' : 'Save configuration'}</button>
            {saveMessage && <p className="form-notice">{saveMessage}</p>}
            {saveError && <p className="form-error">{saveError}</p>}
          </>}
        </form>

        <div className="owner-scope-card">
          <span className="eyebrow">Payment providers</span>
          <h3>Gateway credentials (future activation)</h3>
          <p>Providers are registered but disabled. When you open merchant accounts later, enable each one here; credentials are stored server-side and never shown again or sent to the browser.</p>
          <div className="provider-list">
            {providers.map((provider) => (
              <div className="provider-row" key={provider.id}>
                <span><strong>{provider.display_name}</strong><small>{provider.environment} · {provider.has_credentials ? 'Credentials saved' : 'No credentials yet'}</small></span>
                <button className={`tiny-action ${provider.is_enabled ? 'accept' : ''}`} onClick={() => void handleToggleProvider(provider)}>{provider.is_enabled ? <Check size={15} /> : <X size={15} />}</button>
              </div>
            ))}
          </div>
        </div>

        <div className="owner-scope-card">
          <span className="eyebrow">Payment requests</span>
          <h3>Verify, reject, and generate PINs</h3>
          {transactions.length === 0 ? <p>No payment requests yet. Requests appear here after customers pay and submit their reference.</p> : (
            <div className="transaction-list">
              {transactions.map((transaction) => {
                const customer = customerNames[transaction.user_id];
                const hasPin = pins.some((pin) => pin.transaction_id === transaction.id && pin.status === 'unused');
                return (
                  <div className="transaction-row stacked" key={transaction.id}>
                    <span><strong>{customer?.display_name ?? 'Customer'} {customer?.username ? `@${customer.username}` : ''}</strong><small>{transaction.provider_key.replace('_', ' ')} · ref {transaction.customer_reference} · {formatDateTime(transaction.created_at)}</small></span>
                    <span className="transaction-status">{transaction.status === 'pending' ? 'Pending review' : transaction.status === 'verified' ? 'Verified' : `Rejected${transaction.rejection_reason ? ` — ${transaction.rejection_reason}` : ''}`}</span>
                    {transaction.status === 'pending' && <span className="row-actions">
                      <button className="tiny-action accept" aria-label="Verify payment" onClick={() => void handleReview(transaction, true)}><Check size={15} /></button>
                      <button className="tiny-action decline" aria-label="Reject payment" onClick={() => void handleReview(transaction, false)}><X size={15} /></button>
                    </span>}
                    {transaction.status === 'verified' && !hasPin && <button className="tiny-action" onClick={() => void handleGeneratePin(transaction)}><KeyRound size={15} /></button>}
                  </div>
                );
              })}
            </div>
          )}
        </div>

        <div className="owner-scope-card">
          <span className="eyebrow">PIN management</span>
          <h3>Generated activation PINs</h3>
          {pins.length === 0 ? <p>No PINs generated yet.</p> : (
            <div className="transaction-list">
              {pins.map((pin) => (
                <div className="transaction-row" key={pin.id}>
                  <span><strong>{pin.pin}</strong><small>{pin.status === 'unused' ? `Expires ${formatDateTime(pin.expires_at)}` : pin.status === 'used' ? `Used ${formatDateTime(pin.used_at ?? pin.created_at)}` : 'Revoked'}</small></span>
                  {pin.status === 'unused' && <button className="tiny-action decline" aria-label="Revoke PIN" onClick={() => void handleRevokePin(pin)}><X size={15} /></button>}
                </div>
              ))}
            </div>
          )}
        </div>

        <div className="owner-security-card"><ShieldCheck size={20} /><div><strong>Owner-only, audited</strong><p>Every action here is checked server-side against your protected owner claim and written to the payment audit log. Customers can never verify their own payments, mint PINs, or change settings from the browser.</p></div></div>

        {audit.length > 0 && (
          <div className="owner-scope-card">
            <span className="eyebrow">Audit log</span>
            <div className="transaction-list">
              {audit.map((entry) => (
                <div className="transaction-row" key={entry.id}>
                  <span><strong>{entry.action.replace(/_/g, ' ')}</strong><small>{formatDateTime(entry.created_at)}</small></span>
                </div>
              ))}
            </div>
          </div>
        )}
      </>}
    </section>
  );
}
