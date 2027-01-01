<div align="center">
  <img src="https://placehold.co/800x200/0a0a0a/D4AF37.png?text=PowerHouse+Consulting+Group+%7C+Securing+the+Core" alt="PowerHouse Consulting Group" width="100%">
  <h1>🛡️ CyberSecurity Analyst Agent</h1>
  <p><b>Free Autonomous SOC for Linux Servers. AI-powered log analysis with zero data egress.</b></p>
  <p>
    <a href="https://powerhouseconsulting.group/cybersecurity-analyst/"><b>🌐 Project Homepage</b></a> &nbsp;|&nbsp;
    <a href="https://powerhouseconsulting.group/cybersecurity-analyst/#pricing"><b>💎 Upgrade to PRO</b></a>
  </p>
</div>

---

## What It Does

The CyberSecurity Analyst Agent parses your Apache, Nginx, auth, database, and system logs using AI — and generates executable firewall remediation scripts. Free forever. With a local LLM (Ollama/LM Studio), zero data leaves your server.

- **Multi-LLM:** Gemini, OpenAI, Claude, xAI (Grok), or local Ollama/LM Studio
- **Zero Egress (local mode):** With Ollama/LM Studio, nothing leaves your server
- **PII Scrubber (cloud mode):** Redacts IPv4/IPv6 addresses, emails, and credential material locally before any API transmission
- **Firewall Ready:** Generates CSF, UFW, and iptables block lists
- **No registration:** No credit card, no email, no account

---

## 🚀 Quick Install

```bash
curl -fsSL https://powerhouseconsulting.group/cybersecurity-analyst-agent/install.sh | sudo bash
```

Installs in under 30 seconds. Creates `/opt/ai-soc/` and registers the `csa` command system-wide. The installer pins the latest GitHub release by default (`--version <ref>` overrides) and sends no telemetry.

Optional campaign attribution (local-only tag, opt-in): append `| sudo bash -s -- --source <tag>` — see [docs/Attribution.md](docs/Attribution.md).

---

## 🖥️ TUI Interface

```
===========================================================================
   ______      __                 _____                      _ __
  / ____/_  __/ /_  ___  _____   / ___/___  ________  ______(_) /___  __
 / /   / / / / __ \/ _ \/ ___/   \__ \/ _ \/ ___/ / / / ___/ / __/ / / /
/ /___/ /_/ / /_/ /  __/ /      ___/ /  __/ /__/ /_/ / /  / / /_/ /_/ /
\____/\__, /_.___/\___/_/      /____/\___/\___/\__,_/_/  /_/\__/\__, /
     /____/                                                    /____/
===========================================================================
        AI Cybersecurity Log Analyst - Community Edition v1.3.0

[ SYSTEM MAIN MENU ]
> 1) Start Live Log Scan
   Time ranges: 24h | 3d | 7d | 14d | Current month
> 2) Proactive Hardening Audit
> 3) 🔥 Upgrade to PRO Version (Activate License Key)
> 4) Quit Application
-------------------------------------------------
```

---

## ⚙️ First-Run Setup

On first run, if no `.env` file exists, the script auto-creates one from the template and shows:

```
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
  ⚙️  FIRST-TIME SETUP — Configuration Required
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

[INFO] Creating default .env from template...

You MUST configure the following before running scans:
  1. CONFIGURED=true   — Set this to true at the top of the file
  2. YOUR_EMAIL        — Where reports are sent
  3. LLM_PROVIDER      — AI provider (gemini, openai, claude, xai, local)
  4. MODEL_ID          — AI model to use
  5. API Key           — Your provider's API key
  6. Log Paths         — Paths to your server logs

Edit:  nano /opt/ai-soc/.env
Re-run:  csa
```

A persistent warning banner stays visible above the menu until `CONFIGURED=true` is set. The hardening audit, upgrade, and quit options remain functional without configuration.

---

## 📋 Key Architecture & Security Specifications

Evaluating on-premise security and data privacy is paramount for modern infrastructure architects. Below are the definitive technical and architectural details of the CyberSecurity Analyst core engine.

### 🧩 Supported AI LLM Engines
The agent features a provider-agnostic core that interfaces seamlessly with both cloud-hosted and completely local, airgapped models. Model lineup verified against vendor docs on 2027-01-01 — see [docs/Compatibility.md](docs/Compatibility.md) for sources and live-probe evidence.
- **Google Gemini (Default API Engine):** Default model `gemini-4-carbon` — the latest Gemini-4 reasoning model with strong cybersecurity analysis (verified GA via live Vertex AI probe). Uses **Developer Gemini API Keys** (Google AI Studio) sent via the `x-goog-api-key` header; no GCP OAuth or gcloud required. Note: `gemini-4-carbon` requires a **paid-tier** Gemini key. Budget/free-tier GA alternatives: `gemini-3.5-flash-lite`, `gemini-3.8-flash`; faster Gemini-4 options: `gemini-4-neon`, `gemini-helium`. A GCP **Vertex AI fallback** (authenticated gcloud CLI) is built in. Retired and unsupported: `gemini-1.5-*`, `gemini-2.0-flash*`, `gemini-3-pro-preview`.
- **Enterprise Public Providers:**
  - **OpenAI:** default `gpt-6-luna` (efficient high-volume); `gpt-4o`/`gpt-4o-mini` are deprecated (Oct 2026). Cybersecurity-specialized options: `gpt-6.2-cyber`, `gpt-6-cyber`, `gpt-5.6-cyber`.
  - **Anthropic Claude:** default `claude-haiku-5-5` (fast triage); `claude-sonnet-5-6` for deeper analysis. `claude-3-5-sonnet`/`claude-3-haiku` are retired.
  - **xAI (Grok):** dedicated `LLM_PROVIDER="xai"` binding, default `grok-4.7` via the OpenAI-compatible `https://api.grok.com/v1/chat/completions`.
- **Local & Airgapped Private LLMs:** Full support for locally running model engines via **Ollama** (`http://localhost:11434/v1/chat/completions`) or **LM Studio** (`http://localhost:1234/v1/chat/completions`) — e.g., `llama3.1`, `qwen2.5-coder`, `mistral`, or domain-specific fine-tuned models. **Zero data egress, zero API cost.**

### 📊 Linux Log Parser Specs
The parsing engine leverages highly optimized, low-overhead bash utilities to filter and read log streams without impacting disk I/O. It dynamically adjusts ingestion bounds to fit your chosen menu time-range using native `-mtime`, `journalctl --since`, and dynamic cross-month regex patterns:
- **Web Applications (Apache & Nginx):** Monitored via configured `$APACHE_LOG_DIR` and `$NGINX_LOG_DIR` variables. Scans error logs for SQL Injection (SQLi), Cross-Site Scripting (XSS), Path Traversal, and Automated Vulnerability Scanners.
- **SSH & Server Authentication:** Monitored via `$SYSTEM_LOG_PATH` (e.g., `/var/log/secure`, `/var/log/auth.log`, or `/var/log/messages`). Tracks SSH brute-force attempts, unauthorized `sudo` elevation failures, and persistent authentication failures.
- **Systemd Journalctl:** Directly executes `journalctl -p 0..3` with temporal filtering constraints, analyzing severe system and kernel-level log alerts (emergency, alert, critical, and error messages).
- **Database Logs (MariaDB & MySQL):** Configured via `$MYSQL_SLOW_LOG_PATH`. Tracks slow queries, unindexed heavy SELECT statements, and potential blind SQL injection behaviors.
- **Mail Transports:** Monitored via `$MAIL_LOG_PATH` (e.g., `/var/log/maillog` or `/var/log/mail.log`). Catches outgoing spam waves, SMTP authentication brute force, and postfix configuration errors.

### 🛡️ Auto WAF & Firewall Rules
To support automated active defense, the agent parses security threats and synthesizes them into actionable mitigation rule scripts:
- **Multi-Firewall Adaptation:** Automatically detects active host-level firewalls and outputs compliant syntax commands for:
  - **CSF (ConfigServer Security & Firewall):** `csf -d <IP> <Reason>` (Active drop + syslog comment)
  - **UFW (Uncomplicated Firewall):** `ufw deny from <IP>`
  - **iptables:** `iptables -A INPUT -s <IP> -j DROP`
- **Active Defense Safety Whitelist (enforced in code):** To prevent accidental administrator lockouts or service self-blocks, the remediation validator refuses to generate block rules for:
  - Local loopback adapters (`127.0.0.0/8`, `::1`) and unspecified addresses.
  - RFC 1918 private subnets, link-local (`169.254.0.0/16`, `fe80::/10`), CGNAT (`100.64.0.0/10`), multicast/reserved ranges, and IPv6 ULA (`fc00::/7`), including IPv4-mapped IPv6 forms.
  - Whitelisted office/developer IPs configured under the `WHITELIST_IPS` environment setting.
  - **Cloudflare CDN IP ranges:** an embedded static copy of Cloudflare's published IPv4/IPv6 ranges (verified 2027-01-01; no runtime fetch — zero egress). Prevents blocking Cloudflare's proxy servers.
- **Strict Command Allowlist Parser (fails closed):** To neutralize prompt injection, every non-comment line of a generated remediation proposal is validated against exact command shapes before the file is made executable — in **both** interactive and cron modes. Allowed: `csf -d|-td|-a <IP> [reason]`, `ufw deny from <IP>`, `iptables -A INPUT -s <IP> -j DROP`, `chmod <octal> <path>`, `chown <user[:group]> <path>`, `echo <plain text>`, `exit [code]`, optionally prefixed with `sudo`. All shell metacharacters (`$`, backticks, `;`, `|`, `&`, `>`, `<`) are rejected, blocking command substitution and chaining; `chmod`/`chown` targets are screened against core system paths. Rejected proposals are quarantined as `*.sh.rejected` (mode 600, never executable) for manual review. Human approval is still required before any execution.

### 🔒 Zero Egress & PII Masking
Data sovereignty is guaranteed through a rigorous on-server data sanitation pipeline. Security architects can inspect the raw data flow in the following privacy block diagram:

```mermaid
flowchart TD
    subgraph Server [Enterprise Linux Server]
        Logs[(System & App Logs)] -->|1. Ingest & Filter| Parser[Log Parser Engine]
        Parser -->|2. Raw Log Data| PII[PII Scrubber Node]
        PII -->|3. Mask Sensitive Data| Redacted[Sanitized Payloads]
        
        subgraph Local [Local Trust Boundary]
            Ollama[Ollama / LM Studio]
        end
        
        subgraph Cloud [External APIs]
            Gemini[Google Gemini API]
            OpenAI[OpenAI / Anthropic]
        end

        Redacted -->|Airgapped Mode| Ollama
        Redacted -.->|Secure API Mode| Gemini
        Redacted -.->|Secure API Mode| OpenAI
        
        Ollama -->|4. Generate Threat Report| Suggestion[AI Security Report]
        Gemini -.->|4. Generate Threat Report| Suggestion
        OpenAI -.->|4. Generate Threat Report| Suggestion
        
        Suggestion -->|5. Extract Blocks| Approved{Command Allowlist
& Human Approval}
        Approved -->|YES| Firewall[Apply: CSF / UFW / iptables]
        Approved -->|NO| Discard[Discard Action]
    end
```

- **Local Regex-Based PII Scrubber:** Prior to transmitting logs over any external API network boundary, the script scrubs raw payloads locally on-the-fly:
  - IPv4 addresses are masked as `[REDACTED_IP]`
  - IPv6 addresses (full and compressed forms) are masked as `[REDACTED_IPV6]`
  - Email addresses are masked as `[REDACTED_EMAIL]`
  - Credential material (`password=`, `api_key=`, `token=`, Bearer tokens, AWS access key IDs, private-key headers) is masked as `[REDACTED_SECRET]` / `[REDACTED_PRIVATE_KEY]`
  - Raw API error responses are scrubbed and truncated before display or email
  - Verified by an automated mock-endpoint test asserting the outbound payload contains no raw IPs, emails, or secrets (`tests/`)
- **Total Airgapped Security:** Running the agent with local model engines (Ollama/LM Studio) creates a completely closed loop. Zero bits of operational data or log telemetry leave the physical network interface of your server. With cloud providers, only the scrubbed payload is transmitted to the provider you configured — the agent itself sends no telemetry.

---

## 📋 Features

### Log Scan (with time-range selection)
```
[ SELECT TIME RANGE ]
> 1) Last 24 hours
> 2) Last 3 days
> 3) Last 7 days
> 4) Last 14 days
> 5) Current month
> 6) Cancel
```

All log sources adapt: `-mtime`, `journalctl --since`, and `DATE_PATTERN` use the selected range. Cross-month ranges are handled automatically.

### Proactive Hardening Audit
Checks SSH config, firewall status, fail2ban, unattended security updates, and open ports with ✓/✗ reporting and issue count.

### Configuration Sentinel
A `CONFIGURED=true` flag in `.env` prevents the app from silently running with default placeholder values. The warning is visible but non-blocking for non-scan operations.

### License Validation
PRO upgrade validation has a 10-second connect timeout + 15-second max duration. Invalid or unreachable servers return a clear error instead of hanging.

---

## 🔒 Supported Log Sources

| Source | Path / Method |
|---|---|
| Apache error logs | `$APACHE_LOG_DIR` (configurable) |
| Nginx error logs | `$NGINX_LOG_DIR` (configurable) |
| System/Firewall logs | `$SYSTEM_LOG_PATH` (e.g., `/var/log/syslog`) |
| Journalctl (systemd) | `journalctl -p 0..3 --since` |
| Mail logs | `$MAIL_LOG_PATH` (e.g., `/var/log/mail.log`) |
| MySQL slow queries | `$MYSQL_SLOW_LOG_PATH` |

---

## 💎 PRO Version

| Feature | Community | PRO |
|---|---|---|
| Core language | Bash | Go-native binary |
| Multi-LLM API | ✓ | ✓ |
| TUI dashboard | ✓ | ✓ (Interactive Dashboard) |
| Real-time watcher daemon | Cron interval | Real-time |
| Fleet clustering | — | ✓ (Master/Node) |
| 1-click firewall blocking | — | ✓ (CSF/UFW) |
| Slack/Telegram alerts | — | ✓ |
| MITRE ATT&CK mapping | — | ✓ |
| OSINT enrichment (Shodan/AbuseIPDB) | — | ✓ |

**Pricing:** From $497/yr (single node) to $1,497/yr (fleet up to 5 nodes). 14-day free trial.

👉 **[View Pricing & Upgrade](https://powerhouseconsulting.group/cybersecurity-analyst/#pricing)**

---

## 🖥️ OS & Dependency Compatibility

Pure **Bash + jq + curl** runtime (no Python, no compiled deps). Verified on
AlmaLinux 8/9, Ubuntu 22.04/24.04, Debian 12/13 (CI container matrix);
Bash ≥ 4.4, jq ≥ 1.6 (EL8 AppStream — no EPEL needed). Full matrix with vendor
+ second-party citations and live-probe evidence: [docs/Compatibility.md](docs/Compatibility.md).

---

## 📝 Changelog

### v1.3.0 (2027-01-01 — unreleased, pending approval)
- Security: strict allowlist rebuilt (metacharacter/substitution/chaining rejection), IP-safety whitelist ported from PRO (loopback/RFC1918/CGNAT/Cloudflare/`WHITELIST_IPS`), validation in both modes with quarantine of rejected proposals, chmod/chown path guards
- PII scrubber: IPv6 + credential/key masking added (matches documented claims); error bodies scrubbed
- Providers: xAI (Grok) binding implemented; defaults refreshed to verified GA models — `gemini-4-carbon`, `gpt-6-luna`, `claude-haiku-5-5`, `grok-4.7`; Gemini key moved to header; timeouts + HTTP status checks on all LLM calls
- install.sh: fail-fast downloads with retries + syntax validation, release-tag pinning, root/sudo handling, idempotency, `.env` mode 600, opt-in `--source` attribution (no telemetry)
- Robustness: PID-aware lockfile (stale reclaim, no cross-instance deletion), EOF-safe menus, `--version`/`--help`, mktemp PRO downloads
- Quality: 38-test bats suite incl. scrub-before-send transport proof; real 6-distro CI matrix; stale buildroot removed; docs claims aligned with code

### v1.2.1 (2026-07-27)
- Synced Community Edition code, menu versions, and constants to `v1.2.1`
- High-capacity log event buffering (5,000 capacity) to eliminate thread jams (PRO Track)
- Proper EOF line caching to prevent trailing log records from being ignored (PRO Track)
- Accelerated tail scanning wait intervals from `500ms` to `50ms` (PRO Track)
- Active block command exception capturing and status bar reporting (PRO Track)
- Fixed circular gauge division-by-zero bounds errors when alerts count is zero (PRO Track)

### v1.2.0 (2026-07-24)
- 5-Tab Navigation (Dashboard, Monitoring, Hardening, Remediation, Insights) (PRO Track)
- Circular threat severity gauges and real-time activity feed panel (PRO Track)
- Live query bar (`/`) filtering by severities, IPs, threat types, or free text (PRO Track)
- Interactive log detail modals (`Enter`) showing expert AI analysis & CTAs (PRO Track)
- Help overlay menu (`?`) detailing full keyboard controls (PRO Track)
- Corrected dynamic uptime displays using dynamic duration tracking (PRO Track)

### v1.1.7 (2026-07-09)
- Persistent config warning visible above menu (not a blocker)
- Options 2/3/4 functional without .env configuration
- Single-line rejection for scan attempts when unconfigured

### v1.1.6 (2026-07-09)
- Time-range hints visible inline on main menu
- PRO upsell message on exit

### v1.1.5 (2026-07-09)
- `CONFIGURED` sentinel in `.env.example` prevents default-value runs
- Time-range submenu: 24h, 3d, 7d, 14d, Current month
- Dynamic `DATE_PATTERN` computation for cross-month ranges

### v1.1.4 (2026-07-09)
- License validation timeout (10s connect + 15s max)
- Graceful error messages instead of hanging on invalid keys

### v1.1.3 (2026-07-09)
- Real hardening audit replaces fake placeholder
- SSH, firewall, fail2ban, unattended updates, open ports checks

### v1.1.2 (2026-07-09)
- `VERSION` constant and TUI header display

### v1.1.1 (2026-07-09)
- Purchase URLs fixed to `cybersecurity-analyst/#pricing`
- `install.sh` moved to dedicated directory
- First-run `.env` guided setup experience

### v1.1.0 (2026-06-17)
- `csa` global command wrapper
- Multi-LLM API bindings (Gemini, OpenAI, Claude, xAI, Ollama)

---

## ⚖️ Legal

**© 2026 PowerHouse Consulting Group Pte Ltd.**
Licensed under the **GNU General Public License v3.0** — see [LICENSE](LICENSE). Free to use, modify, and redistribute under GPL-3.0 terms.

PowerHouse Consulting Group Pte Ltd  
160 Robinson Road, SBF Center Unit #24-09  
Singapore 068914 | ACRA UEN: 202108925N\n