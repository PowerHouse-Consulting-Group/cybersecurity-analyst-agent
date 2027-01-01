# Changelog - Cybersecurity Analyst Agent (Community Edition)

All notable changes to the **Cybersecurity Analyst Agent** open-source community log analyzer and parallel **PRO Edition** will be documented in this file.

## [1.3.0] - 2027-01-01 (UNRELEASED — pending Principal T3 approval)

### Security (Community Edition CLI)
- **Strict remediation allowlist rebuilt:** the previous prefix-match scanner accepted chained commands (`csf -d IP ; rm ...`), command substitution inside `echo "$( ... )"`, and dangerous allowlisted shapes (`systemctl stop firewalld`, `kill`). The new validator parses every non-comment line against exact command shapes (`csf -d|-td|-a`, `ufw deny from`, `iptables -A INPUT -s ... -j DROP`, `chmod <octal> <path>`, `chown <owner> <path>`, `echo <plain text>`, `exit`), rejects all shell metacharacters (`$ ; | & > <` and backticks), and fails closed. `systemctl`/`kill` removed from the allowlist.
- **Active Defense Safety Whitelist ported from PRO to Community:** block rules are now refused in code for loopback, RFC1918, link-local, CGNAT, multicast/reserved ranges, IPv6 loopback/ULA/link-local, IPv4-mapped IPv6, `WHITELIST_IPS` (.env), and embedded Cloudflare IPv4/IPv6 ranges (static copy, zero runtime fetch; source cloudflare.com/ips-v4 & ips-v6, verified 2027-01-01). Previously README-claimed but not implemented in Community.
- **Validation runs in BOTH modes:** remediation proposals are validated in `process_remediation` (interactive and cron). Failed proposals are quarantined as `*.sh.rejected` (mode 600, not executable) instead of being saved executable.
- **chmod/chown path guard:** core system paths (/etc/passwd, /etc/shadow, /etc/sudoers, /etc/ssh, /boot, /usr, /opt/ai-soc, ...) and traversal/quoted paths are rejected.
- **PII scrubber extended to match documented claims:** IPv6 masking (`[REDACTED_IPV6]`, full/compressed forms; clock times preserved) and credential/key masking (`password=`, `api_key=`, `token=`, Bearer tokens, AWS AKIA keys, private-key headers) added alongside IPv4/email. Raw API error bodies are now scrubbed and truncated before display/email.
- **Gemini developer API key moved from URL query string to `x-goog-api-key` header** (avoids key leakage into proxy/access logs).
- **PRO installer downloads hardened:** unpredictable `mktemp` path (was fixed `/tmp/csa_pro_install.sh`, symlink-race prone) + `bash -n` validation before execution.

### Added
- **xAI (Grok) provider:** dedicated `LLM_PROVIDER="xai"` binding to the OpenAI-compatible `https://api.grok.com/v1/chat/completions` (default `grok-4.7`). Previously README-claimed but unimplemented (fell through to "Unknown LLM_PROVIDER").
- **Opt-in install attribution (default OFF, zero telemetry):** `install.sh --source TAG` records a local `/opt/ai-soc/.install-source` tag; with `CSA_ATTRIBUTION_OPTIN=true`, `csa --trial` appends it to the Stripe checkout URL as `client_reference_id`. Nothing is transmitted from the server. See docs/Attribution.md.
- **`--version` / `--help` flags** (work without configuration; used by the installer smoke check).
- **API timeouts + HTTP status checks** on every LLM call (`API_CONNECT_TIMEOUT=15`, `API_TIMEOUT=120` defaults; non-200 responses produce a clear error instead of a silent empty report).
- **WHITELIST_IPS, API_CONNECT_TIMEOUT, API_TIMEOUT, CSA_ATTRIBUTION_OPTIN** settings in `.env.example`.
- **38-test bats suite** (was 4, one stale/failing): scrubber, IP safety, allowlist bypass regression, quarantine flow, lock semantics, EOF safety, installer validation, opt-in attribution gating, and a mock-LLM transport test proving payloads are scrubbed before transmission. Test-only Python mock server; the agent runtime remains pure Bash + jq + curl.
- **docs/Compatibility.md** (OS/deps matrix with vendor + second-party citations) and **docs/Attribution.md**.

### Changed
- **Default models refreshed to verified-current GA releases (2027-01-01):** Gemini `gemini-4-carbon` (was `gemini-1.5-pro`, retired; requires paid-tier Gemini key — free-tier/local alternatives documented), OpenAI `gpt-6-luna` (was `gpt-4o`, deprecated 2026-10-14), Claude `claude-haiku-5-5` (was `claude-3-5-sonnet-20240620`, retired 2025-10-28). Multi-LLM choice preserved; local Ollama/LM Studio zero-egress mode unchanged.
- **install.sh rewritten:** `set -euo pipefail`; `curl -fsSL --retry 3` with timeouts (was `-sL` — HTTP error pages were silently installed as the script); download-to-temp + `bash -n` + shebang validation before touching `/opt`; root-or-sudo handling; idempotent (preserves existing `.env`, now created mode 600 owned by the invoking user); installs the latest GitHub release tag by default (`--version REF` / `CSA_VERSION` override, `main` fallback); post-install `--version` smoke check.
- **Lockfile semantics fixed:** PID-aware lock next to the script (per-UID `/tmp` fallback for non-root); stale locks from crashes are reclaimed; a second instance exiting no longer deletes the running instance's lock (trap bug).
- **EOF-safe menus:** all interactive reads exit cleanly on closed stdin (previously an infinite menu loop under cron/CI/piped input — the cause of cancelled CI runs).
- **CI rebuilt:** real distro container matrix (AlmaLinux 8/9, Ubuntu 22.04/24.04, Debian 12/13) replacing the invalid `centos-latest` runner label that silently ran Ubuntu; runs the bats suite + syntax + smoke checks. Release workflow validates scripts before packaging.
- **Hardening audit** now also scans `/etc/ssh/sshd_config.d/*.conf` drop-ins (EL9/Ubuntu 22.04+).
- **Local provider defaults:** `LLM_PROVIDER="local"` defaults to Ollama's OpenAI-compatible endpoint (`http://localhost:11434/v1/chat/completions`); LM Studio documented (`http://localhost:1234/v1/chat/completions`).
- **README/docs claims aligned with code** (zero-egress wording: local mode = zero egress, cloud mode = scrubbed payloads; allowlist description; model lineup). Stale committed `buildroot/` copies removed (release workflow regenerates them; the committed copy had drifted to pre-v1.1 code with a retired `gemini-3-pro-preview` default).

### Fixed
- Stale bats test expecting the pre-v1.1.1 "Configuration file not found" message.
- `docs/Installation.md` cron example missing `--cron` (launched the interactive menu under cron).
- Unused `MODEL_API_URL` variable (leftover `:streamGenerateContent` constant) removed.

## [1.2.1] - 2026-07-27

### Added (PRO Edition TUI)
- **High-Capacity Event Buffering:** Upgraded the internal log event channel to a buffered channel with a capacity of 5,000 events. This resolves thread congestion and UI freezing under intense log flooding.
- **Proper EOF Log Handling:** Fixed edge-case log loss in tail operations by ensuring any trailing line content without an ending newline (\n) immediately preceding EOF is processed before sleeping.
- **Rapid EOF Polling:** Reduced the EOF tail wait timeout from 50ms to 50ms for near-zero latency threat ingestion.
- **Robust TUI Error Rendering on Blocking:** The active block command is now monitored for execution failures, with error messages rendered clearly in the status bar instead of silently assuming success.
- **Circular Gauge Boundary Fix:** Fixed division-by-zero crashes in the dashboard's circular threat severity gauges when total alert count is zero.

### Changed (Community Edition CLI)
- **Version Realignment:** Synced Community Version release code and installation constants to v1.2.1.

## [1.2.0] - 2026-07-24

### Added (PRO Edition TUI)
- **5-Tab Navigation Panel:** Refactored interface into 5 discrete views: Dashboard, Monitoring, Hardening, Remediation, and Insights. Fully accessible via keyboard shortcuts 1-5 and standard Tab / Shift+Tab cycling.
- **Multi-Pane Dashboard View:** Combined circular threat distribution gauges (CRITICAL/HIGH/MEDIUM/LOW) with a scrollable recent activity feed.
- **Dynamic Threat Filtering:** Implemented a prompt bar triggered by / supporting live filters like sev:critical, ip:203.0.113.42, type:brute, or general search terms with AND combination logic.
- **Interactive Detail Modal Overlay:** Pressing Enter on an alert opens a detailed side pane containing timestamps, threat severity scores, raw log entries, expert AI analysis, and quick mitigation CTAs.
- **Smart Auto-Scroll Logic:** Activity log view automatically scrolls to the newest threats, with smart pausing when navigating upwards to inspect historical logs.
- **Context-Sensitive Help Overlay:** Modal menu triggered by ? providing instant documentation for shortcuts and keyboard navigation.

### Changed (PRO Edition TUI)
- **Modular Code Architecture:** Refactored monolithic 905-line ui/app.go view controller into 16 clean, maintainable view files.
- **Corrected Uptime Calculations:** Replaced static uptime display with dynamic calculation based on time.Since().

## [1.1.7] - 2026-07-09

### Changed (Community Edition CLI)
- **Non-Blocking Sentinel Warning:** Redesigned the configuration warning banner to display prominently above the TUI menu without blocking the execution of non-scan commands (Audits, Upgrades, Quits).
- **Graceful Scan Rejections:** Attempts to trigger log scans while unconfigured now fail gracefully with a single clean, non-blocking notification instead of aborting the script.

## [1.1.6] - 2026-07-09

### Added (Community Edition CLI)
- **Inline Menu Hints:** Added time-range inline suggestions directly inside the main menu items to improve user navigation.
- **Exit Upsell:** Seamlessly integrated licensing up-sell pathways on application quit to support commercial conversions.

## [1.1.5] - 2026-07-09

### Added (Community Edition CLI)
- **Guided Setup Sentinel:** Introduced CONFIGURED=true flag in .env.example to protect users from running audits or scans with default unconfigured values.
- **Dynamic Multi-Range Submenu:** Enabled time-range segmentation (Last 24 hours, Last 3 days, Last 7 days, Last 14 days, Current month).
- **Cross-Month Date Computations:** Implemented dynamic bash-based calculations for log filters during cross-month transitions.

## [1.1.4] - 2026-07-09

### Fixed (Community Edition CLI)
- **License Proxy Timeouts:** Added strict --connect-timeout 10 and --max-time 15 restraints on API validation requests to prevent persistent connection hangs during proxy outages.

## [1.1.3] - 2026-07-09

### Added (Community Edition CLI)
- **Real Proactive Hardening Audit:** Replaced legacy placeholder audit with live security checks for: SSH configurations, firewall status, fail2ban active jails, unattended package updates, and open internet ports with clear ✓/✗ reporting.

## [1.1.2] - 2026-07-09

### Added (Community Edition CLI)
- Centralized VERSION constant integration and TUI header rendering.

## [1.1.1] - 2026-07-09

### Added (Community Edition CLI)
- Interactive, first-run guided configuration experience inside the terminal.
- Fixed global redirects and pricing links to point to the official cybersecurity-analyst/#pricing domain.

## [1.1.0] - 2026-06-17

This is a major feature release focused on improving community accessibility, API reliability, and overall terminal usability.

### Added
- **Developer Gemini API Key Support (cybersecurity_analyst.sh):** Implemented native support for standard developer Gemini API Keys (sourced from Google AI Studio). This allows users to deploy and run the free script instantly without needing a GCP billing project or installing the Google Cloud CLI (gcloud).
- **Global Terminal Command csa (install.sh):** The universal installation script now automatically registers a system-wide csa command wrapper. You can now execute log scans or hardening audits from any directory on your server simply by typing csa.
- **Active Defense Safety Whitelist (remediation/firewall.go - PRO Track):** Integrated a strict IP validation engine that automatically intercepts and filters block requests targeting local loopback (127.0.0.1/::1), server-local interfaces, whitelisted office/developer IPs, or Cloudflare CDN ranges. This ensures zero risk of administrator lockout.
- **Concurrency Worker Pool (scanner/log_watcher.go - PRO Track):** Implemented a decoupled, thread-safe job queue (AIJobQueue with 1,000 capacity) to process log events safely.

### Changed
- **Robust JSON Parsing & Non-Streaming Flow:** Upgraded API requests from :streamGenerateContent to standard :generateContent. This resolves the fragile streaming chunk-by-chunk unmarshaling bug and ensures the entire report is reliably extracted from a single JSON response using jq.

### Fixed
- **Authentication Dependency Check:** Optimized dependency validation to allow running the script without gcloud when GEMINI_API_KEY is present.\n