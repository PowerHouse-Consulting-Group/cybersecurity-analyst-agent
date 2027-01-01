# Opt-in Install Attribution (Q1 Campaigns) — Zero Telemetry by Default

The Community Edition collects **no telemetry**. This document describes the
single, explicitly opt-in mechanism that lets Q1 Google Ads attribution reach
the PRO checkout funnel **without any data leaving the user's server**.

## Design

```
install.sh --source gads-q1
        │  (writes LOCAL file only — no network call)
        ▼
/opt/ai-soc/.install-source          ← "gads-q1", mode 644
        │
        │  csa --trial   (user-initiated PRO upgrade)
        │  requires CSA_ATTRIBUTION_OPTIN=true in .env  (default: false)
        ▼
Stripe checkout URL opened in the USER'S OWN BROWSER:
https://buy.stripe.com/00wdRa3mqesC9Z0gWG0co03?client_reference_id=csaa-gads-q1
        │
        ▼  (Stripe, not the agent, sends the webhook)
checkout.session.completed → client_reference_id → Zapier/Make → HubSpot
```

Guarantees:

1. **Default OFF.** `CSA_ATTRIBUTION_OPTIN=false` in `.env.example`. Without
   it, `csa --trial` behaves exactly as before (plain Stripe link).
2. **No server-side transmission.** The agent never POSTs the tag anywhere.
   The tag only rides a URL that the user themselves opens in their browser —
   the same browser checkout flow that already existed.
3. **Local-only storage.** `--source` writes `/opt/ai-soc/.install-source`
   (validated `[A-Za-z0-9_-]{1,64}`). No install-time beacon, no phone-home.
4. **No PII.** The tag is a campaign label, never a hostname, IP, or user
   identifier. Stripe docs warn against sensitive values in
   `client_reference_id`; we comply.
5. **Free positioning intact.** No registration, no email, no credit card for
   the Community Edition; attribution only touches the voluntary PRO trial.

Stripe reference: `client_reference_id` on Payment Links is documented at
https://docs.stripe.com/payment-links/url-parameters (alphanumeric/dash/
underscore, ≤200 chars; delivered in `checkout.session.completed`). UTM
parameters are also supported by Stripe if the landing page prefers them.

## Usage

```bash
# Campaign-tagged install (landing-page copy variant for Q1 ads):
curl -fsSL https://powerhouseconsulting.group/cybersecurity-analyst-agent/install.sh | sudo bash -s -- --source gads-q1

# Enable attribution later (admin decision, per server):
sudo sed -i 's/^CSA_ATTRIBUTION_OPTIN=.*/CSA_ATTRIBUTION_OPTIN=true/' /opt/ai-soc/.env

# User starts a PRO trial — tag rides the checkout URL:
csa --trial
```

## Coordination with ops (Workstream A — landing page)

- The canonical install one-liner on https://powerhouseconsulting.group/cybersecurity-analyst
  stays **unchanged** (no forced tag). The ads variant adds
  `| sudo bash -s -- --source gads-q1` (or per-campaign tags).
- The website-hosted `install.sh` copy must be synced from this repo by ops
  (web root is ops-owned; csaa does not deploy to production).
- GA4 events (`install_command_copy`, `pro_trial_cta_click`, ...) are
  page-side and independent of this mechanism; server-side attribution here
  is the opt-in complement for `csa --trial` conversions that never revisit
  the website.
- Suggested tag taxonomy: `gads-q1` (paid search), `organic` (untagged
  default = absent file), `github`, `referral-<partner>`. Keep tags stable;
  they become HubSpot deal/contact properties via the existing webhook chain.
