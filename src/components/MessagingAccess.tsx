import { useEffect, useState } from 'react';
import { FormEvent } from 'react';
import { BadgeCheck, KeyRound, ShieldCheck } from 'lucide-react';
import { activateMessagingPin, getMessagingAccessStatus, getMyTransactions, MessagingAccessStatus, PaymentTransaction } from '@/lib/payments';

const formatDate = (value: string): string => new Intl.DateTimeFormat(undefined, { day: 'numeric', month: 'short', year: 'numeric' }).format(new Date(value));
const formatDateTime = (value: string): string => new Intl.DateTimeFormat(undefined, { day: 'numeric', month: 'short', hour: 'numeric', minute: '2-digit' }).format(new Date(value));

type Props = {
  busy: boolean;
  onDataError: (message: string) => void;
};

export default function MessagingAccess({ busy, onDataError }: Props) {
  const [status, setStatus] = useState<MessagingAccessStatus | null>(null);
  const [transactions, setTransactions] = useState<PaymentTransaction[]>([]);
  const [loading, setLoading] = useState(true);
  const [pin, setPin] = useState('');
  const [accessBusy, setAccessBusy] = useState(false);
  const [accessMessage, setAccessMessage] = useState<string | null>(null);
  const [accessError, setAccessError] = useState<string | null>(null);

  useEffect(() => {
    let cancelled = false;
    setLoading(true);
    void Promise.all([getMessagingAccessStatus(), getMyTransactions()])
      .then(([nextStatus, nextTransactions]) => {
        if (cancelled) return;
        setStatus(nextStatus);
        setTransactions(nextTransactions);
      })
      .catch(() => { if (!cancelled) onDataError('Your messaging access status could not be loaded.'); })
      .finally(() => { if (!cancelled) setLoading(false); });
    return () => { cancelled = true; };
  }, [onDataError]);

  const handleActivate = async (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    if (!pin.trim()) return;
    setAccessBusy(true);
    setAccessError(null);
    setAccessMessage(null);
    try {
      const expiresAt = await activateMessagingPin(pin);
      setPin('');
      setAccessMessage('Messaging access is active. Thank you for supporting Hello Mittar.');
      const [nextStatus, nextTransactions] = await Promise.all([getMessagingAccessStatus(), getMyTransactions()]);
      setStatus(nextStatus);
      setTransactions(nextTransactions);
      void expiresAt;
    } catch (cause) {
      setAccessError(cause instanceof Error ? cause.message : 'That PIN could not be activated.');
    } finally {
      setAccessBusy(false);
    }
  };

  if (loading) return <div className="no-conversation"><span className="eyebrow">Messaging access</span><h2>Loading your access…</h2></div>;
  if (!status) return <div className="no-conversation"><span className="eyebrow">Messaging access</span><h2>Status unavailable</h2><p>Please refresh and try again.</p></div>;

  return (
    <section className="owner-dashboard access-panel">
      <header className="owner-dashboard-header">
        <div>
          <span className="eyebrow">Messaging access</span>
          <h2><BadgeCheck size={22} /> {status.status === 'ACTIVE' ? 'Access active' : 'Monthly messaging access'}</h2>
          <p>Connect friends. Share happiness. NPR {Number(status.monthly_price_npr).toFixed(0)} keeps your messages flowing for {status.subscription_days} days.</p>
        </div>
      </header>

      {status.status === 'ACTIVE' && status.expires_at && (
        <div className="owner-security-card"><BadgeCheck size={20} /><div><strong>Your messaging access is active</strong><p>Valid until {formatDate(status.expires_at)}. After it expires you can pay again and enter a new PIN to keep chatting.</p></div></div>
      )}

      {status.status === 'PAYMENT_SETUP_REQUIRED' && (
        <div className="owner-scope-card"><ShieldCheck size={20} /><div><strong>Payment activation coming soon</strong><p>Hello Mittar is preparing secure NPR {Number(status.monthly_price_npr).toFixed(0)} monthly messaging access. Payments are not accepted yet, so nothing is charged and no payment should be made right now. When the owner activates payments, this screen will show the official QR code and the PIN entry box. Messaging is free while payments are being set up.</p></div></div>
      )}

      {status.status === 'PAYMENT_REQUIRED' && (
        <>
          <div className="owner-scope-card"><span className="eyebrow">Step 1 · Pay</span><h3>Pay NPR {Number(status.monthly_price_npr).toFixed(0)}</h3>
            {status.qr_code_url
              ? <div className="qr-block"><img src={status.qr_code_url} alt="Payment QR code" /><span>Scan with your payment app. Never pay outside the official QR shown here.</span></div>
              : <p>The owner has not published a payment QR code yet. Please check back soon.</p>}
          </div>
          <form className="owner-scope-card pin-form" onSubmit={handleActivate}>
            <span className="eyebrow">Step 2 · Activate</span>
            <h3>Enter your PIN</h3>
            <p>After the owner verifies your payment, you receive a unique PIN. Enter it here to unlock {status.subscription_days} days of messaging.</p>
            <label className="auth-label">Activation PIN<input required value={pin} onChange={(event) => setPin(event.target.value)} placeholder="8-character PIN from the owner" maxLength={12} /></label>
            <button className="primary-auth-button" disabled={busy || accessBusy} type="submit"><KeyRound size={17} /> {accessBusy ? 'Activating…' : 'Activate access'}</button>
            {accessMessage && <p className="form-notice">{accessMessage}</p>}
            {accessError && <p className="form-error">{accessError}</p>}
          </form>
        </>
      )}

      {transactions.length > 0 && (
        <div className="owner-scope-card">
          <span className="eyebrow">Your payment history</span>
          <div className="transaction-list">
            {transactions.map((transaction) => (
              <div className="transaction-row" key={transaction.id}>
                <span><strong>{transaction.provider_key.replace('_', ' ')}</strong><small>{formatDateTime(transaction.created_at)}</small></span>
                <span><strong>NPR {Number(transaction.amount_npr).toFixed(0)}</strong><small>{transaction.status === 'pending' ? 'Awaiting verification' : transaction.status === 'verified' ? 'Verified' : `Rejected${transaction.rejection_reason ? ` — ${transaction.rejection_reason}` : ''}`}</small></span>
              </div>
            ))}
          </div>
        </div>
      )}
    </section>
  );
}
