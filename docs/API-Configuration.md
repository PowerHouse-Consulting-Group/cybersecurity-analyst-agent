# LLM Provider & API Configuration

The CyberSecurity Analyst Agent is provider-agnostic. Pick **one** `LLM_PROVIDER`
in `/opt/ai-soc/.env`. With `local` (Ollama/LM Studio) **zero data leaves your
server**; with cloud providers the log summary is **PII-scrubbed locally**
(IPv4/IPv6, emails, credentials) before transmission. Model lineup verified
against vendor docs 2027-01-01 — see [Compatibility.md](Compatibility.md).

## Option A — Google Gemini Developer API key (recommended, default)

1. Create a key at https://aistudio.google.com/ (your own Google account —
   no registration with PowerHouse).
2. In `.env`:
   ```bash
   LLM_PROVIDER="gemini"
   GEMINI_API_KEY="your-key"
   MODEL_ID="gemini-4-carbon"
   ```
3. The key is sent via the `x-goog-api-key` header to
   `https://generativelanguage.googleapis.com/v1beta/models/<MODEL_ID>:generateContent`.

**Model notes (verified 2027-01-01):**
- `gemini-4-carbon` — latest Gemini-4 reasoning model; strongest cybersecurity
  analysis; **requires a paid-tier Gemini key** (not on the free tier).
- Budget / free-tier GA alternatives: `gemini-3.5-flash-lite`, `gemini-3.8-flash`
  (`gemini-2.5-flash-lite` remains served for legacy accounts).
- Faster Gemini-4 options: `gemini-4-neon`, `gemini-helium`.
- Retired — do not use: `gemini-1.5-*`, `gemini-2.0-flash*`, `gemini-3-pro-preview`.

## Option B — Google Cloud Vertex AI (enterprise fallback)

Used automatically when `LLM_PROVIDER="gemini"` and `GEMINI_API_KEY` is empty.
Requires the authenticated `gcloud` CLI; the script mints short-lived tokens
via `gcloud auth print-access-token` and calls
`https://aiplatform.googleapis.com/v1/projects/<PROJECT_ID>/locations/global/publishers/google/models/<MODEL_ID>:generateContent`.

### 1. Create a Service Account
1. Google Cloud Console → **IAM & Admin > Service Accounts** → **Create**
   (e.g., `ai-soc-agent`).
2. Grant the **Vertex AI User** role (least privilege — inference only).
3. Create and download a **JSON key**.

### 2. Secure the JSON key on the server
```bash
mv secure-sa-key.json /root/.gcp-sa-key.json
chmod 400 /root/.gcp-sa-key.json
chown root:root /root/.gcp-sa-key.json
```

### 3. Authenticate the CLI
```bash
gcloud auth login --cred-file=/root/.gcp-sa-key.json
gcloud config set project [YOUR-PROJECT-ID]
gcloud auth list
```

### 4. Configure `.env`
```bash
LLM_PROVIDER="gemini"
GEMINI_API_KEY=""
PROJECT_ID="your-gcp-project-id"
MODEL_ID="gemini-4-carbon"
```
`gemini-4-carbon` verified GA on `locations/global` (metadata HTTP 200,
`:countTokens` HTTP 200, 2027-01-01).

## Option C — OpenAI

```bash
LLM_PROVIDER="openai"
OPENAI_API_KEY="sk-..."
OPENAI_API_URL="https://api.openai.com/v1/chat/completions"
OPENAI_MODEL_ID="gpt-6-luna"
```
`gpt-4o`/`gpt-4o-mini` are deprecated (announced 2026-10-14; replacement
`gpt-6-luna`). Cybersecurity-specialized models: `gpt-6.2-cyber`, `gpt-6-cyber`,
`gpt-5.6-cyber`.

## Option D — Anthropic Claude

```bash
LLM_PROVIDER="claude"
CLAUDE_API_KEY="sk-ant-..."
CLAUDE_MODEL_ID="claude-haiku-5-5"   # or claude-sonnet-5-6 for deeper analysis
```
Calls `https://api.anthropic.com/v1/messages` with `anthropic-version: 2023-06-01`
(still supported; the payload sends no removed sampling parameters).
`claude-3-5-sonnet-*` and `claude-3-haiku-*` are retired.

## Option E — xAI (Grok)

```bash
LLM_PROVIDER="xai"
XAI_API_KEY="xai-..."
XAI_MODEL_ID="grok-4.7"
```
OpenAI-compatible Chat Completions at `https://api.grok.com/v1/chat/completions`
(override with `XAI_API_URL` if needed). Keys: https://console.x.ai.
`grok-beta`/`grok-2` are long retired.

## Option F — Local / airgapped (Ollama or LM Studio) — ZERO EGRESS

```bash
LLM_PROVIDER="local"
# Ollama (default if OPENAI_API_URL unset):
OPENAI_API_URL="http://localhost:11434/v1/chat/completions"
OPENAI_MODEL_ID="llama3.1"        # any model you have pulled
OPENAI_API_KEY="ollama"           # required by the API shape; ignored by Ollama
```
LM Studio: `OPENAI_API_URL="http://localhost:1234/v1/chat/completions"` with a
loaded model identifier. Both expose OpenAI-compatible Chat Completions
(vendor docs: docs.ollama.com/api/openai-compatibility,
lmstudio.ai/docs/developer/openai-compat).

## Timeouts & reliability

All LLM calls use `--connect-timeout ${API_CONNECT_TIMEOUT:-15}` and
`--max-time ${API_TIMEOUT:-120}` and check the HTTP status; non-200 responses
produce a clear, scrubbed error instead of a silent empty report.

---

> 🏢 **Secure Integrations & IAM Configuration**
> Setting up cloud IAM roles, managing JSON keys securely, and configuring network boundaries can introduce severe vulnerabilities if executed incorrectly.
>
> Let **PowerHouse Consulting** deploy this architecture for you. We provide uncompromising infrastructure security, active bot-mitigation suites, and strict access-control configurations.
> 👉 **[Schedule a Custom Deployment](https://powerhouseconsulting.group/infrastructure-security)**

---

## License & Ownership

**IP License holder and point of contact:**

**PowerHouse Consulting Group Pte Ltd**  
160 Robinson Road  
SBF Center Unit #24-09,  
068914, Singapore  
ACRA UEN 202108925N  

📧 **Contact:** support (at) powerhouseconsulting.group
