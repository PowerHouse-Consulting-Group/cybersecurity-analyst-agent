# Compatibility Matrix & Verification Evidence

Community Edition v1.3.0. All claims below were verified on **2027-01-01** against
official vendor documentation plus a second-party source or live probe
(tech-claims gate §3d). Re-verify before each release.

## Runtime requirements

The agent runtime is **pure Bash + jq + curl** — no Python, no compiled
dependencies. (Python 3 appears only in `tests/mock_llm_server.py`, a test
fixture; CI installs it for the mock-transport tests.)

| Component | Minimum | Notes |
|---|---|---|
| Bash | 4.4+ | Arrays, `${var,,}`-free; regex `=~`, indirect expansion. EL8 ships 4.4; EL9/Ubuntu/Debian ship 5.x |
| jq | 1.6+ | `-R -s` and `-j` flags (available since 1.5/1.6) |
| curl | 7.61+ | `--connect-timeout`, `--max-time`, `-w %{http_code}`, `-H` headers |
| GNU coreutils | distro default | `date -d` (GNU syntax), `cut`, `sort`, `uniq`, `head`, `mktemp`, `install` |
| util-linux | distro default | `nice`, `ionice` (low-priority log scanning) |
| systemd | optional | `journalctl` only when `USE_JOURNALCTL=true` |
| MTA (sendmail) | cron mode only | `/usr/sbin/sendmail` for emailed reports; not needed interactively |
| gcloud CLI | optional | Only for the Vertex AI fallback when `GEMINI_API_KEY` is empty |

## Operating systems

| OS | Bash | jq | Status |
|---|---|---|---|
| AlmaLinux 8 (8.10 verified live on ptr) | 4.4.20 | 1.6 (AppStream — **no EPEL needed**) | ✅ CI container + live host |
| AlmaLinux 9 | 5.1 | 1.6 (AppStream) | ✅ CI container |
| Rocky Linux 9 | 5.1 | 1.6 (AppStream, RHEL-compatible) | ✅ by RHEL lineage; not separately CI-tested |
| Ubuntu 22.04 LTS | 5.1 | 1.6 | ✅ CI container |
| Ubuntu 24.04 LTS | 5.2 | 1.7.1 | ✅ CI container |
| Debian 12 | 5.2 | 1.6 | ✅ CI container |
| Debian 13 | 5.2 | 1.7.1 | ✅ CI container |

CentOS 7/8 are EOL and not supported. macOS is not a target (GNU `date -d`,
`ionice`, systemd assumptions).

**EL9 minimal-image note:** AlmaLinux/Rocky 9 minimal cloud images ship
`curl-minimal`, which conflicts with the full `curl` package. `install.sh`
only installs *missing* binaries (`curl-minimal` provides `/usr/bin/curl`),
so real hosts never hit the conflict; CI uses `--allowerasing` in disposable
containers. Verified via CI run on PR #1 (2027-01-01).

### Sources (vendor + second-party)

- jq package availability/version per distro: Repology project `jq`
  (https://repology.org/project/jq/versions — second-party aggregator),
  fetched 2027-01-01: almalinux_8 1.6, almalinux_9 1.6, debian_12 1.6,
  debian_13 1.7.1, ubuntu_22_04 1.6, ubuntu_24_04 1.7.1.
- Bash versions per distro: Repology project `bash`
  (https://repology.org/project/bash/versions), fetched 2027-01-01:
  almalinux_8 4.4.p20, almalinux_9 5.1.p8, ubuntu_22_04 5.1,
  ubuntu_24_04 5.2.p21, debian_12 5.2.p15, debian_13 5.2.p37.
- Live first-party check on AlmaLinux 8.10 (ptr.powerhouseconsulting.group):
  `dnf list jq` → `jq-1.6-12.el8_10` from **appstream** (installed);
  `bash-4.4.20-6.el8_10`, `curl-7.61.1-34.el8_10.21`.
- CI: `.github/workflows/benchmark.yml` runs the full bats suite inside
  almalinux:8, almalinux:9, ubuntu:22.04, ubuntu:24.04, debian:12, debian:13
  containers on every PR.

## LLM provider API currency (verified 2027-01-01)

| Provider | Endpoint used | Default model | Vendor source | Verification |
|---|---|---|---|---|
| Google Gemini (Developer API) | `generativelanguage.googleapis.com/v1beta/models/<id>:generateContent` | `gemini-4-carbon` | https://aistudio.google.com/docs/models/gemini-4-carbon (stable model code, Nov 2026 update; **paid tier only**) | Model listed GA in vendor catalog; **live Vertex probe** (same model, Google-managed): metadata HTTP 200 `launchStage: GA`, `:countTokens` HTTP 200 on `projects/powerhouseconsulting/locations/global` as cwp-backup-bot, 2027-01-01. Developer-API live probe not performed (no developer key on the audit host) — catalog + Vertex evidence cited instead. Aligns with PRO config (task t_f8ddfbab, 2026-12-28). |
| Google Gemini (Vertex fallback) | `aiplatform.googleapis.com/v1/projects/<p>/locations/global/publishers/google/models/<id>:generateContent` | `gemini-4-carbon` | https://cloud.google.com/vertex-ai/docs | Live probe as above (HTTP 200 / GA). |
| OpenAI | `api.openai.com/v1/chat/completions` | `gpt-6-luna` | https://developers.openai.com/api/docs/models | `gpt-4o`/`gpt-4o-mini` **deprecated 2026-10-14**, replacement `gpt-6-luna` (https://developers.openai.com/api/docs/deprecations). Chat Completions not listed under endpoint deprecations. Cyber-specialized options: `gpt-6.2-cyber`, `gpt-6-cyber`, `gpt-5.6-cyber`. |
| Anthropic Claude | `api.anthropic.com/v1/messages` (`anthropic-version: 2023-06-01`) | `claude-haiku-5-5` | https://platform.claude.com/docs/en/models/overview | `claude-3-5-sonnet-20240620` **retired 2025-10-28**; `claude-3-haiku-20240307` retired 2026-04-20 (https://platform.claude.com/docs/en/about-claude/model-deprecations). `2023-06-01` API version still listed/supported (https://platform.claude.com/docs/en/api/versioning); payload sends no removed sampling params. |
| xAI (Grok) | `api.grok.com/v1/chat/completions` (OpenAI-compatible) | `grok-4.7` | https://docs.grok.com/developers/quickstart + https://docs.grok.com/developers/models | `/v1/chat/completions` present in vendor OpenAPI (https://docs.grok.com/openapi.json, fetched 2027-01-01). `grok-beta`/`grok-2` no longer listed. |
| Ollama (local) | `http://localhost:11434/v1/chat/completions` | user-pulled (e.g. `llama3.1`) | https://docs.ollama.com/api/openai-compatibility | Vendor documents OpenAI-compatible chat completions; API key required but ignored. Zero egress. |
| LM Studio (local) | `http://localhost:1234/v1/chat/completions` | user-loaded | https://lmstudio.ai/docs/developer/openai-compat | Vendor documents `/v1/chat/completions` on port 1234. Zero egress. |

### Retired defaults replaced by this release

| Old default | Status (vendor docs, 2027-01-01) | Replacement |
|---|---|---|
| `gemini-1.5-pro` | Not listed in current catalog/deprecation tables (1.5 family removed; 2.0-flash shut down 2026-06-01 per deprecations page) | `gemini-4-carbon` |
| `gemini-3-pro-preview` (stale buildroot copy) | **Shut down 2026-03-09** (deprecations page) | removed with buildroot |
| `gpt-4o` | Deprecated 2026-10-14 | `gpt-6-luna` |
| `claude-3-5-sonnet-20240620` | Retired 2025-10-28 | `claude-haiku-5-5` |
| `grok-beta` / `grok-2` (README claim) | Not listed | `grok-4.7` |

### Gemini free-tier note (positioning)

`gemini-4-carbon` is **not available on the Gemini free tier** (vendor pricing
table). The tool itself remains free, GPL-3.0, no registration — users bring
their own key. Free-running options documented in `.env.example` and README:
budget GA models (`gemini-3.5-flash-lite`, `gemini-3.8-flash`,
`gemini-2.5-flash-lite` for legacy accounts) or fully local Ollama/LM Studio
(zero egress, zero API cost).

## Cloudflare IP ranges (embedded allowlist protection)

Static copies of https://www.cloudflare.com/ips-v4/ (15 ranges) and
https://www.cloudflare.com/ips-v6/ (7 ranges), fetched 2027-01-01, embedded in
`cybersecurity_analyst.sh` (`CLOUDFLARE_IPV4` / `CLOUDFLARE_IPV6`). Embedded
statically **by design**: runtime fetching would violate zero-egress.
Cloudflare publishes changes at those URLs; re-verify at each release.

## Test evidence

- `bats tests/` → **38/38 pass** on AlmaLinux 8.10 / Bash 4.4.20 / jq 1.6
  (2027-01-01, audit host). Includes a mock-endpoint transport test asserting
  the outbound payload contains `[REDACTED_IP]`/`[REDACTED_EMAIL]`/
  `[REDACTED_SECRET]` and **no** raw IP, email, or password.
- ShellCheck v0.10.0 (`-S warning`) → clean on both scripts (2027-01-01).
- CI matrix (6 distros) runs the same suite on every PR.
