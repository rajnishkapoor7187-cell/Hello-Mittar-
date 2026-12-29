# Project memory

## Product intent & audience

- **Hello Mittar** — social communication platform: messaging, media sharing, and audio/video calling for friends. Tagline: "Connect Friends. Share Happiness."
- Founder/owner: Rajnish Kapoor, with a dedicated, secured Owner Dashboard (user management, moderation, payments, settings).
- Audience: consumer social users on Android mobile primarily, plus desktop/tablet; expects a professional messaging-app experience.
- No general subscriptions; instead a NPR 10/month messaging access system: pay → owner verifies payment → owner manually generates unique PIN → user enters PIN → 30-day messaging access; one activation per billing period; never auto-activate from screenshots; notify owner on verified payment.
- Phase 1 (done): full frontend with in-browser demo data. Phase 2 (in progress): real backend — auth, persistence, real-time messaging, calling, payments, moderation.

## Brand personality & voice

- Friendly, welcoming, warm; modern and professional, not corporate or cookie-cutter.
- Original Hello Mittar logo is fixed: splash logo and auth logo must not be interchanged or altered; Lucide icons for iconography per `.bolt/prompt`.
- Splash screen shows first, then Login/Registration.

## Visual design & UX direction

- Mobile-first responsive; bottom mobile navigation; desktop/tablet scale-up; smooth transitions; easy navigation.
- Dark and light themes required.
- Surfaces built: landing/welcome, splash, sign-in/sign-up, profile settings, friends list/search, private & group chat, notifications.
- Chat UX: online/offline status, timestamps, typing indicators, delivery/read states, replies, reactions, edit/delete, message search, media/file sharing controls.
- Calling UI needed: incoming call notifications, accept/reject, mute, camera toggle, speaker controls, end call, participant management, call history, screen share controls.
- Owner-facing UI: dashboards for users, moderation, payments/PIN, stats, settings — distinct from user-facing app.

## Decisions, constraints & rationale

- Stack: Vite + React + TypeScript; Tailwind, hooks, lucide-react only (per `.bolt/prompt`); `@/` path alias to `src/` (per `.bolt/prompt`).
- Supabase-ready architecture so auth, database, real-time, and storage slot in without rework.
- Calling intended on WebRTC + secure signaling; media server for group calls.
- Payment architecture must support future bank account / gateway integration without rebuild; no fake payment confirmations or pretending a bank is connected.
- Security mandates: server-side authorization, RBAC, owner-only dashboard, input validation, rate limiting, spam protection, secure uploads, no secrets in frontend, privacy policy + ToS, transparent moderation disclosure, in-app report message/user features, no secret recording of private calls.
- Strict no-placeholder rule: no fake buttons, simulated payments, or mock calling presented as complete; required external services/keys must be explicitly identified.
- Do not publish automatically; preserve existing features and data; summarize implemented features, config requirements, and test results each pass.
- Build and lint checks enforced each pass; unused imports cleaned up.
- Latest assistant pass: identified Stripe onboarding (account + API keys via Bolt secure setup) as prerequisite for payments; no code changes or publishing in that pass; existing features preserved.

## Open questions & assumptions

- Supabase schema (users, friendships, conversations, messages, attachments, reports, payments, PINs, audit logs) not yet defined.
- Auth method(s): phone + email with OTP where supported; password reset flow details pending.
- Real-time protocol, presence, typing indicators, and file storage (Supabase Storage?) pending.
- WebRTC signaling provider and group-call media server choice unresolved.
- Payment verification mechanism: Stripe suggested by assistant but user described QR + manual PIN flow; how gateway verification maps to the owner-issued PIN workflow is unresolved.
- Owner identity verification mechanism (strong auth for owner account) not yet defined.
- Moderation scope boundaries vs. user privacy (E2E, consent) need explicit policy text.
- Group creation/management flow, notification/push infrastructure, and backup/recovery procedures TBD.
- Assumed file/image/video/audio/document sharing will need real upload handling in phase 2.