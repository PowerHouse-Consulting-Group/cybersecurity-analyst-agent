#!/bin/bash

# =================================================================
# Gemini CLI - AI Cybersecurity Log Analyst
# Modularized with Nginx Support & Interactive CLI Mode
# =================================================================
# IP License holder and point of contact:
# PowerHouse Consulting Group Pte Ltd
# 160 Robinson Road
# SBF Center Unit #24-09,
# 068914, Singapore
# ACRA UEN 202108925N
# support (at) powerhouseconsulting.group
# =================================================================

# --- Global Variables ---
# shellcheck disable=SC2154  # err is assigned inside the EXIT trap
# shellcheck disable=SC1090  # .env path is runtime-determined (SCRIPT_DIR)
# shellcheck disable=SC2155  # local X=$(...) return values are intentionally unused
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ENV_FILE="${SCRIPT_DIR}/.env"
# Lock lives next to the script when writable (root installs); per-UID /tmp
# fallback keeps non-root invocations working without cross-user lock collisions.
if [ -w "$SCRIPT_DIR" ]; then
    LOCKFILE="${SCRIPT_DIR}/.csa.lock"
else
    LOCKFILE="/tmp/csa-$(id -u).lock"
fi
VERSION="v1.3.0"
umask 077
JSON_PAYLOAD_FILE=$(mktemp /tmp/gemini_payload.XXXXXX.json)
RAW_RESPONSE_FILE=$(mktemp /tmp/gemini_response.XXXXXX.json)
CURRENT_MONTH=$(date +'%b')
DATE_PATTERN="^${CURRENT_MONTH}"
INTERACTIVE=1
CONFIG_VALID=true
SUMMARY_DATA=""
FINAL_REPORT=""
SCRIPT_MSG=""
REMEDIATION_FILE=""
REMEDIATION_REJECTED=""
LOCK_OWNED=0

# Ensure cleanup on exit. Only remove the lockfile if THIS process owns it
# (a second instance exiting must not delete the running instance's lock).
trap 'err=$?; if [ "$LOCK_OWNED" = "1" ] && [ "$(cat "$LOCKFILE" 2>/dev/null)" = "$$" ]; then rm -f "$LOCKFILE"; fi; rm -f "$JSON_PAYLOAD_FILE" "$RAW_RESPONSE_FILE"; exit $err' INT TERM EXIT

# --- Functions ---

# Print messages conditionally based on interactive mode
log_info() {
    echo -e "[INFO] $1"
}

log_error() {
    echo -e "[ERROR] $1" >&2
}

scrub_pii() {
    local input="$1"
    # Mask IPv4 addresses
    input=$(printf '%s' "$input" | sed -E 's/([0-9]{1,3}\.){3}[0-9]{1,3}/[REDACTED_IP]/g')
    # Mask IPv6 addresses (full, mid-compression, and leading-compression forms).
    # Clock times like 12:34:56 are deliberately NOT matched.
    input=$(printf '%s' "$input" | sed -E 's/([0-9A-Fa-f]{1,4}:){3,7}[0-9A-Fa-f]{1,4}/[REDACTED_IPV6]/g')
    input=$(printf '%s' "$input" | sed -E 's/([0-9A-Fa-f]{1,4}:){1,6}:[0-9A-Fa-f]{0,4}/[REDACTED_IPV6]/g')
    input=$(printf '%s' "$input" | sed -E 's/::([0-9A-Fa-f]{1,4}:){0,6}[0-9A-Fa-f]{0,4}/[REDACTED_IPV6]/g')
    # Mask standard Email addresses
    input=$(printf '%s' "$input" | sed -E 's/[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/[REDACTED_EMAIL]/g')
    # Mask credential/key material (password=, token=, api_key=, Bearer tokens,
    # AWS access key IDs, private key headers)
    input=$(printf '%s' "$input" | sed -E 's/((password|passwd|pwd|secret|token|api[_-]?key|access[_-]?key|private[_-]?key)[[:space:]]*[=:][[:space:]]*)[^[:space:],;"]+/\1[REDACTED_SECRET]/Ig')
    input=$(printf '%s' "$input" | sed -E 's/(Bearer[[:space:]]+)[A-Za-z0-9._~+\/-]+={0,2}/\1[REDACTED_SECRET]/g')
    input=$(printf '%s' "$input" | sed -E 's/AKIA[0-9A-Z]{16}/[REDACTED_SECRET]/g')
    input=$(printf '%s' "$input" | sed -E 's/-----BEGIN [A-Z ]*PRIVATE KEY-----/[REDACTED_PRIVATE_KEY]/g')
    printf '%s\n' "$input"
}

# 1. Configuration Loader
load_config() {
    CONFIG_VALID=true  # optimistic default

    if [ ! -f "$ENV_FILE" ]; then
        # First run: copy example and guide — must exit, no .env to source
        echo -e "\n\e[1;33m━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━\e[0m"
        echo -e "\e[1;37m  ⚙️  FIRST-TIME SETUP — Configuration Required\e[0m"
        echo -e "\e[1;33m━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━\e[0m"
        echo -e "\n\e[1;36m[INFO]\e[0m No configuration file found at \e[1;33m$ENV_FILE\e[0m"
        echo -e "\e[1;36m[INFO]\e[0m Creating default .env from template..."
        cp "${SCRIPT_DIR}/.env.example" "$ENV_FILE"
        echo -e "\e[1;32m[OK]\e[0m Created: \e[1;33m$ENV_FILE\e[0m"
        echo -e "\n\e[1;37mYou MUST configure the following before running scans:\e[0m"
        echo -e "  \e[1;32m1.\e[0m \e[1;37mCONFIGURED=true\e[0m   — Set this to \e[1;32mtrue\e[0m at the top of the file"
        echo -e "  \e[1;32m2.\e[0m \e[1;37mYOUR_EMAIL\e[0m        — Where reports are sent"
        echo -e "  \e[1;32m3.\e[0m \e[1;37mLLM_PROVIDER\e[0m      — AI provider (gemini, openai, claude, xai, local)"
        echo -e "  \e[1;32m4.\e[0m \e[1;37mMODEL_ID\e[0m          — AI model to use"
        echo -e "  \e[1;32m5.\e[0m \e[1;37mAPI Key\e[0m           — Your provider's API key"
        echo -e "  \e[1;32m6.\e[0m \e[1;37mLog Paths\e[0m         — Paths to your server logs"
        echo -e "\n\e[1;36mEdit the file:\e[0m"
        echo -e "  \e[1;33mnano $ENV_FILE\e[0m"
        echo -e "\n\e[1;36mThen re-run:\e[0m"
        echo -e "  \e[1;33mcsa\e[0m"
        echo -e "\e[1;33m━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━\e[0m\n"
        exit 1
    fi

    set -a
    source "$ENV_FILE"
    set +a

    # Sentinel: flag as unconfigured if user hasn't set CONFIGURED=true
    if [ "$CONFIGURED" != "true" ]; then
        CONFIG_VALID=false
    fi

    # Validate Required Variables
    local REQUIRED_VARS=("YOUR_EMAIL" "MODEL_ID")
    for VAR in "${REQUIRED_VARS[@]}"; do
        if [ -z "${!VAR}" ]; then
            CONFIG_VALID=false
        fi
    done

    # Gemini credential check
    if [[ "$LLM_PROVIDER" == "gemini" ]] && [ -z "$GEMINI_API_KEY" ] && [ -z "$PROJECT_ID" ]; then
        CONFIG_VALID=false
    fi

    # Setup Defaults
    KEYWORDS="${KEYWORDS:-error|warning|denied|blocked|failed|crashed|critical}"
    TOP_N="${TOP_N:-20}"
    MAX_LINE_LENGTH="${MAX_LINE_LENGTH:-500}"
    REMEDIATION_DIR="${REMEDIATION_DIR:-/opt/ai-soc/remediation_scripts}"
    NOISE_FILTER="${NOISE_FILTER:-favicon\\.ico|robots\\.txt|apple-touch-icon|AH00124|AH01071|File does not exist: /var/www/html}"
    WHITELIST_IPS="${WHITELIST_IPS:-}"
    API_CONNECT_TIMEOUT="${API_CONNECT_TIMEOUT:-15}"
    API_TIMEOUT="${API_TIMEOUT:-120}"

    # Provider-specific defaults & credential validation
    if [[ "$LLM_PROVIDER" == "local" ]]; then
        # Ollama OpenAI-compatible endpoint by default; LM Studio users set
        # OPENAI_API_URL="http://localhost:1234/v1/chat/completions"
        OPENAI_API_URL="${OPENAI_API_URL:-http://localhost:11434/v1/chat/completions}"
        OPENAI_MODEL_ID="${OPENAI_MODEL_ID:-llama3.1}"
        OPENAI_API_KEY="${OPENAI_API_KEY:-ollama}"  # required by API shape; ignored by Ollama
    elif [[ "$LLM_PROVIDER" == "openai" ]]; then
        OPENAI_API_URL="${OPENAI_API_URL:-https://api.openai.com/v1/chat/completions}"
        OPENAI_MODEL_ID="${OPENAI_MODEL_ID:-gpt-6-luna}"
        [ -z "$OPENAI_API_KEY" ] && CONFIG_VALID=false
    elif [[ "$LLM_PROVIDER" == "xai" ]]; then
        [ -z "$XAI_API_KEY" ] && CONFIG_VALID=false
    elif [[ "$LLM_PROVIDER" == "claude" ]]; then
        CLAUDE_MODEL_ID="${CLAUDE_MODEL_ID:-claude-haiku-5-5}"
        [ -z "$CLAUDE_API_KEY" ] && CONFIG_VALID=false
    fi
}

check_dependencies() {
    local missing_deps=0
    
    if ! command -v jq &> /dev/null; then
        log_error "Critical dependency missing: 'jq'."
        log_error "Please install it via your package manager (e.g., sudo apt install jq or sudo dnf install jq)."
        missing_deps=1
    fi
    
    if ! command -v curl &> /dev/null; then
        log_error "Critical dependency missing: 'curl'."
        log_error "Please install it via your package manager."
        missing_deps=1
    fi
    
    if [[ "$LLM_PROVIDER" == "gemini" ]] && [ -z "$GEMINI_API_KEY" ] && ! command -v gcloud &> /dev/null; then
        log_error "Critical dependency missing: 'gcloud' CLI."
        log_error "You selected 'gemini' as the LLM_PROVIDER but did not configure GEMINI_API_KEY. This requires the Google Cloud CLI (gcloud) to be installed and authenticated on this server for Vertex AI."
        missing_deps=1
    fi
    
    if [ "$INTERACTIVE" -eq 0 ] && [ ! -x "/usr/sbin/sendmail" ]; then
        log_error "Critical dependency missing: '/usr/sbin/sendmail'."
        log_error "Cron (non-interactive) mode requires a working Mail Transfer Agent (MTA) like Postfix or Exim to send email reports."
        missing_deps=1
    fi

    if [ "$missing_deps" -eq 1 ]; then
        log_error "Exiting due to missing dependencies."
        exit 1
    fi
}

# 2. Parse Server Logs
parse_logs() {
    local LOG_SINCE="${1:-7 days ago}"
    local LOG_MTIME="${2:-7}"
    local RANGE_LABEL="${3:-Last 7 days}"

    # Compute DATE_PATTERN for syslog/mail.log grep
    if [[ "$LOG_SINCE" =~ ago ]]; then
        # Relative range: compute start month abbreviation
        DATE_PATTERN="^$(date -d "$LOG_SINCE" +'%b' 2>/dev/null || date +'%b')"
        # If start month differs from current month, include both
        local CURRENT_MONTH_ABBR=$(date +'%b')
        if [ "$DATE_PATTERN" != "^$CURRENT_MONTH_ABBR" ]; then
            DATE_PATTERN="^($CURRENT_MONTH_ABBR|$(date -d "$LOG_SINCE" +'%b' 2>/dev/null))"
        fi
    else
        # Absolute range (e.g. "Jul 01"): use the month from LOG_SINCE
        DATE_PATTERN="^$(echo "$LOG_SINCE" | awk '{print $1}')"
    fi

    log_info "Starting log analysis for: ${RANGE_LABEL}"

    # Apache Logs
    if [[ -n "$APACHE_LOG_DIR" && -d "$APACHE_LOG_DIR" ]]; then
        log_info "--> Analyzing Apache/ModSecurity Logs in $APACHE_LOG_DIR..."
        APACHE_ERRORS=$(nice -n 19 ionice -c 2 -n 7 sudo find "$APACHE_LOG_DIR" -type f -name "*.error.log" -mtime -${LOG_MTIME} \
            -exec nice -n 19 ionice -c 2 -n 7 grep -H -E "$KEYWORDS" {} + 2>/dev/null \
            | grep -vE "$NOISE_FILTER" \
            | cut -c 1-"$MAX_LINE_LENGTH" \
            | sort \
            | uniq -c \
            | sort -nr \
            | head -n "$TOP_N")

        if [ -n "$APACHE_ERRORS" ]; then
            SUMMARY_DATA+="### Top Apache Web Server Errors (Count | FilePath:LogLine):\n${APACHE_ERRORS}\n\n"
        fi
    fi

    # Nginx Logs
    if [[ -n "$NGINX_LOG_DIR" && -d "$NGINX_LOG_DIR" ]]; then
        log_info "--> Analyzing Nginx Logs in $NGINX_LOG_DIR..."
        NGINX_ERRORS=$(nice -n 19 ionice -c 2 -n 7 sudo find "$NGINX_LOG_DIR" -type f -name "*.error.log" -mtime -${LOG_MTIME} \
            -exec nice -n 19 ionice -c 2 -n 7 grep -H -E "$KEYWORDS" {} + 2>/dev/null \
            | grep -vE "$NOISE_FILTER" \
            | cut -c 1-"$MAX_LINE_LENGTH" \
            | sort \
            | uniq -c \
            | sort -nr \
            | head -n "$TOP_N")

        if [ -n "$NGINX_ERRORS" ]; then
            SUMMARY_DATA+="### Top Nginx Web Server Errors (Count | FilePath:LogLine):\n${NGINX_ERRORS}\n\n"
        fi
    fi

    # System & Firewall Logs
    if [[ -n "$SYSTEM_LOG_PATH" && -f "$SYSTEM_LOG_PATH" ]]; then
        log_info "--> Analyzing System & Firewall Logs ($SYSTEM_LOG_PATH)..."
        SYSTEM_ERRORS=$(nice -n 19 ionice -c 2 -n 7 sudo grep -E "$DATE_PATTERN" "$SYSTEM_LOG_PATH" 2>/dev/null \
            | grep -iE "$KEYWORDS" \
            | cut -c 1-"$MAX_LINE_LENGTH" \
            | sort \
            | uniq -c \
            | sort -nr \
            | head -n "$TOP_N")

        if [ -n "$SYSTEM_ERRORS" ]; then
            SUMMARY_DATA+="### Top System/Firewall Events (Count | Message):\n${SYSTEM_ERRORS}\n\n"
        fi
    fi

    # Journalctl Logs (systemd)
    if [[ "$USE_JOURNALCTL" == "true" ]]; then
        log_info "--> Analyzing Journalctl System Logs (${RANGE_LABEL})..."
        JOURNAL_ERRORS=$(nice -n 19 ionice -c 2 -n 7 journalctl -p 0..3 --since "${LOG_SINCE}" --no-pager 2>/dev/null \
            | grep -vE "$NOISE_FILTER" \
            | cut -c 1-"$MAX_LINE_LENGTH" \
            | sort \
            | uniq -c \
            | sort -nr \
            | head -n "$TOP_N")

        if [ -n "$JOURNAL_ERRORS" ]; then
            SUMMARY_DATA+="### Top Journalctl Priority Events (Count | Message):\n${JOURNAL_ERRORS}\n\n"
        fi
    fi

    # MySQL/MariaDB Slow Query Logs
    local SLOW_LOG="$MYSQL_SLOW_LOG_PATH"
    if [[ -z "$SLOW_LOG" ]]; then
        # Auto-detect if empty
        SLOW_LOG=$(mysql -e "SHOW VARIABLES LIKE 'slow_query_log_file';" -sN 2>/dev/null | awk '{print $2}')
    fi

    if [[ -n "$SLOW_LOG" && -f "$SLOW_LOG" ]]; then
        log_info "--> Analyzing MySQL/MariaDB Slow Query Logs ($SLOW_LOG)..."
        MYSQL_ERRORS=$(nice -n 19 ionice -c 2 -n 7 sudo tail -n 5000 "$SLOW_LOG" 2>/dev/null \
            | grep -iE "User@Host|Query_time|SET timestamp" -A 1 \
            | grep -vE "\-\-" \
            | head -n 1000 \
            | cut -c 1-"$MAX_LINE_LENGTH")

        if [ -n "$MYSQL_ERRORS" ]; then
            SUMMARY_DATA+="### MySQL/MariaDB Slow Query Samples:\n${MYSQL_ERRORS}\n\n"
        fi
    fi

    # Mail Logs
    if [[ -n "$MAIL_LOG_PATH" && -f "$MAIL_LOG_PATH" ]]; then
        log_info "--> Analyzing Mail Logs ($MAIL_LOG_PATH)..."
        MAIL_ERRORS=$(nice -n 19 ionice -c 2 -n 7 sudo grep -E "$DATE_PATTERN" "$MAIL_LOG_PATH" 2>/dev/null \
            | grep -iE "$KEYWORDS" \
            | cut -c 1-"$MAX_LINE_LENGTH" \
            | sort \
            | uniq -c \
            | sort -nr \
            | head -n "$TOP_N")

        if [ -n "$MAIL_ERRORS" ]; then
            SUMMARY_DATA+="### Top Mail Log Events (Count | Message):\n${MAIL_ERRORS}\n\n"
        fi
    fi

    if [ -z "$SUMMARY_DATA" ]; then
        log_info "Pre-check complete. No new notable events found for ${RANGE_LABEL}."
        exit 0
    fi
}

# 3. Analyze with AI (Multi-LLM Support)
analyze_with_ai() {
    local PROMPT=$(cat <<'EOP'
You are a Senior Linux Server Cybersecurity Analyst.
Your goal is to digest the provided server logs from the last week and produce a concise, high-value intelligence report for the Chief Information Security Officer (CISO).

**Directives:**
1.  **Identify the TOP 3 Critical Issues:** Do not list everything. Pick the 3 most dangerous or impactful events (e.g., active intrusions, root compromises, mass exploits, critical service failures). Ignore routine noise.
2.  **Analysis, Not Description:** For each of the Top 3, explain *what* the attacker is trying to do and *why* it matters.
3.  **Actionable Remediation:** Provide exact `csf` commands, file edits, or checks to mitigate these 3 issues.
4.  **Brevity is Key:** Keep the response short and dense. No fluff.

**5. Remediation Script (Proposed - Pending Admin Approval):**
At the very end of your response, include a **purely executable BASH script block** wrapped in ````bash ... ````.
- **EXPLICIT PERMISSION MANDATE:** You are an advisory tool. You must not assume this script will be run automatically. It is a PROPOSAL for the System Administrator.
- **NEVER TOUCH DATABASES:** You are strictly forbidden from generating commands that modify databases (e.g., mysql, mariadb, pgsql). Any DB schema changes must be provided as text instructions for manual review only.
- **CORE SYSTEM INTEGRITY:** Do not propose modifications to core Linux system files (/etc/passwd, /etc/sudoers, etc.) or destructive commands (`rm`, `truncate`).
- **SAFETY FIRST:** Use `csf` or `ufw` for blocking. Add clear comments explaining exactly what each action does so the Admin can audit it.
- **ALLOWLIST CONSTRAINT:** Only these command shapes pass the automated scanner: `csf -d|-td|-a <IP> [reason]`, `ufw deny from <IP>`, `iptables -A INPUT -s <IP> -j DROP`, `chmod <octal> <path>`, `chown <user[:group]> <path>`, `echo <plain text>`, `exit [code]`, and `#` comments. No shell metacharacters (; | & $ ` > <), no command substitution, no other binaries. Never target loopback, private, link-local, whitelisted, or Cloudflare IPs.
- Start the block with `#!/bin/bash`.

**Format:**
# 🛡️ Senior Analyst Security Briefing (Weekly)
**Date:** (Insert Date)

## 🚨 Top 3 Critical Priorities
... (Analysis) ...

## 📉 Routine Noise Summary
... (Summary) ...

```bash
#!/bin/bash
# Auto-generated remediation script
# ... commands ...
```

Here is the log data:
EOP
)

    local SCRUBBED_DATA=$(scrub_pii "$SUMMARY_DATA")
    local JSON_TEXT_CONTENT=$(printf "%s\n\n%s" "$PROMPT" "$SCRUBBED_DATA" | jq -R -s '.')
    local CONNECT_TIMEOUT="${API_CONNECT_TIMEOUT:-15}"
    local MAX_TIME="${API_TIMEOUT:-120}"
    local HTTP_CODE="000"
    log_info "Sending summarized logs to $LLM_PROVIDER for analysis (PII scrubbed locally before transmission)..."

    case "$LLM_PROVIDER" in
        "gemini")
            cat <<EOF > "$JSON_PAYLOAD_FILE"
{
  "contents": [{
    "role": "user",
    "parts": [{ "text": ${JSON_TEXT_CONTENT} }]
  }]
}
EOF
            if [ -n "$GEMINI_API_KEY" ]; then
                # Developer Gemini API (Google AI Studio key).
                # Key travels in a header, never in the URL query string.
                HTTP_CODE=$(curl -sS -o "$RAW_RESPONSE_FILE" -w '%{http_code}' \
                    --connect-timeout "$CONNECT_TIMEOUT" --max-time "$MAX_TIME" \
                    -X POST -H "Content-Type: application/json" \
                    -H "x-goog-api-key: ${GEMINI_API_KEY}" \
                    "https://generativelanguage.googleapis.com/v1beta/models/${MODEL_ID}:generateContent" \
                    -d @"$JSON_PAYLOAD_FILE" 2>/dev/null) || HTTP_CODE="000"
            else
                # Fallback: GCP Vertex AI (requires authenticated gcloud CLI)
                HTTP_CODE=$(curl -sS -o "$RAW_RESPONSE_FILE" -w '%{http_code}' \
                    --connect-timeout "$CONNECT_TIMEOUT" --max-time "$MAX_TIME" \
                    -X POST -H "Authorization: Bearer $(gcloud auth print-access-token 2>/dev/null)" -H "Content-Type: application/json" \
                    "https://aiplatform.googleapis.com/v1/projects/${PROJECT_ID}/locations/global/publishers/google/models/${MODEL_ID}:generateContent" \
                    -d @"$JSON_PAYLOAD_FILE" 2>/dev/null) || HTTP_CODE="000"
            fi
            FINAL_REPORT=$(jq -j '.candidates[0].content.parts[0].text' "$RAW_RESPONSE_FILE" 2>/dev/null)
            ;;

        "openai"|"local"|"xai")
            # OpenAI-compatible Chat Completions (OpenAI, xAI/Grok, Ollama, LM Studio)
            local API_URL API_KEY API_MODEL
            if [ "$LLM_PROVIDER" = "xai" ]; then
                API_URL="${XAI_API_URL:-https://api.grok.com/v1/chat/completions}"
                API_KEY="$XAI_API_KEY"
                API_MODEL="${XAI_MODEL_ID:-grok-4.7}"
            else
                API_URL="$OPENAI_API_URL"
                API_KEY="$OPENAI_API_KEY"
                API_MODEL="$OPENAI_MODEL_ID"
            fi
            cat <<EOF > "$JSON_PAYLOAD_FILE"
{
  "model": "${API_MODEL}",
  "messages": [
    {
      "role": "user",
      "content": ${JSON_TEXT_CONTENT}
    }
  ]
}
EOF
            HTTP_CODE=$(curl -sS -o "$RAW_RESPONSE_FILE" -w '%{http_code}' \
                --connect-timeout "$CONNECT_TIMEOUT" --max-time "$MAX_TIME" \
                -X POST -H "Authorization: Bearer ${API_KEY}" -H "Content-Type: application/json" \
                "$API_URL" -d @"$JSON_PAYLOAD_FILE" 2>/dev/null) || HTTP_CODE="000"
            FINAL_REPORT=$(jq -j '.choices[0].message.content' "$RAW_RESPONSE_FILE" 2>/dev/null)
            ;;

        "claude")
            cat <<EOF > "$JSON_PAYLOAD_FILE"
{
  "model": "${CLAUDE_MODEL_ID}",
  "max_tokens": 4096,
  "messages": [
    {
      "role": "user",
      "content": ${JSON_TEXT_CONTENT}
    }
  ]
}
EOF
            HTTP_CODE=$(curl -sS -o "$RAW_RESPONSE_FILE" -w '%{http_code}' \
                --connect-timeout "$CONNECT_TIMEOUT" --max-time "$MAX_TIME" \
                -X POST -H "x-api-key: ${CLAUDE_API_KEY}" -H "anthropic-version: 2023-06-01" -H "Content-Type: application/json" \
                "https://api.anthropic.com/v1/messages" -d @"$JSON_PAYLOAD_FILE" 2>/dev/null) || HTTP_CODE="000"
            FINAL_REPORT=$(jq -j '.content[0].text' "$RAW_RESPONSE_FILE" 2>/dev/null)
            ;;

        *)
            log_error "Unknown LLM_PROVIDER: $LLM_PROVIDER (supported: gemini, openai, claude, xai, local)"
            exit 1
            ;;
    esac

    if [[ "$HTTP_CODE" != "200" || -z "$FINAL_REPORT" || "$FINAL_REPORT" == "null" ]]; then
        # Defense in depth: scrub + truncate the raw error body before display/email.
        local ERROR_DETAILS=$(scrub_pii "$(head -c 2000 "$RAW_RESPONSE_FILE" 2>/dev/null)")
        FINAL_REPORT="Failed to get a valid analysis from the API (HTTP ${HTTP_CODE}). Truncated, scrubbed API response:\n----------------------------------------\n${ERROR_DETAILS}"
        log_error "API Error occurred during communication with $LLM_PROVIDER (HTTP ${HTTP_CODE})."
        return 1
    fi
}

# --- Remediation Safety: IP filters + strict command allowlist ---
# Cloudflare CDN ranges — embedded static copy (zero-egress: no runtime fetch).
# Source: https://www.cloudflare.com/ips-v4/ and https://www.cloudflare.com/ips-v6/
# Verified: 2027-01-01. Re-verify periodically against those URLs.
CLOUDFLARE_IPV4=(
    173.245.48.0/20 103.21.244.0/22 103.22.200.0/22 103.31.4.0/22
    141.101.64.0/18 108.162.192.0/18 190.93.240.0/20 188.114.96.0/20
    197.234.240.0/22 198.41.128.0/17 162.158.0.0/15 104.16.0.0/13
    104.24.0.0/14 172.64.0.0/13 131.0.72.0/22
)
CLOUDFLARE_IPV6=(
    2400:cb00::/32 2606:4700::/32 2803:f800::/32 2405:b500::/32
    2405:8100::/32 2a06:98c0::/29 2c0f:f248::/32
)
# Networks that must never receive block rules (loopback, private, link-local,
# CGNAT, multicast, reserved). WHITELIST_IPS (.env) is enforced on top.
PROTECTED_IPV4=(
    0.0.0.0/8 127.0.0.0/8 10.0.0.0/8 172.16.0.0/12 192.168.0.0/16
    169.254.0.0/16 100.64.0.0/10 224.0.0.0/4 240.0.0.0/4 255.255.255.255/32
)

# shellcheck disable=SC2206  # intentional IFS='.' splitting of validated dotted-quad
is_ipv4() {
    [[ "$1" =~ ^[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}$ ]] || return 1
    local IFS='.'
    local o=($1) x
    for x in "${o[@]}"; do [ "$((10#$x))" -le 255 ] || return 1; done
    return 0
}

# shellcheck disable=SC2206  # intentional IFS='.' splitting of validated dotted-quads
ipv4_in_cidr() {
    local ip="$1" net="${2%/*}" bits="${2#*/}"
    local IFS='.'
    local a=($ip) b=($net)
    local ipn=$(( (10#${a[0]}<<24) | (10#${a[1]}<<16) | (10#${a[2]}<<8) | 10#${a[3]} ))
    local nn=$(( (10#${b[0]}<<24) | (10#${b[1]}<<16) | (10#${b[2]}<<8) | 10#${b[3]} ))
    local mask=$(( bits == 0 ? 0 : (0xFFFFFFFF << (32 - bits)) & 0xFFFFFFFF ))
    [ $(( ipn & mask )) -eq $(( nn & mask )) ]
}

# shellcheck disable=SC2178,SC2128  # false positive: 'a' here is a function-local string, distinct from ipv4_in_cidr's array
ipv6_expand() {
    # Print 32 lowercase hex chars (no colons) for a valid IPv6 address; else return 1.
    local a="$1"
    [[ "$a" =~ ^[0-9A-Fa-f:]+$ ]] || return 1
    local parts=()
    if [[ "$a" == *"::"* ]]; then
        local head="${a%%::*}" tail="${a#*::}"
        [[ "$head" == *::* || "$tail" == *::* ]] && return 1
        local h=() t=()
        [ -n "$head" ] && IFS=':' read -ra h <<< "$head"
        [ -n "$tail" ] && IFS=':' read -ra t <<< "$tail"
        local fill=$(( 8 - ${#h[@]} - ${#t[@]} ))
        [ "$fill" -ge 0 ] || return 1
        parts=("${h[@]}")
        local i; for ((i=0; i<fill; i++)); do parts+=(0); done
        parts+=("${t[@]}")
    else
        IFS=':' read -ra parts <<< "$a"
    fi
    [ "${#parts[@]}" -eq 8 ] || return 1
    local out="" p
    for p in "${parts[@]}"; do
        [[ "$p" =~ ^[0-9A-Fa-f]{1,4}$ ]] || return 1
        out+=$(printf '%04x' "$((16#$p))")
    done
    printf '%s' "$out"
}

ipv6_in_cidr() {
    local ip="$1" net="${2%/*}" bits="${2#*/}"
    local e1 e2
    e1=$(ipv6_expand "$ip") || return 1
    e2=$(ipv6_expand "$net") || return 1
    local full=$(( bits / 4 )) rem=$(( bits % 4 ))
    [ "${e1:0:full}" = "${e2:0:full}" ] || return 1
    if [ "$rem" -gt 0 ]; then
        local n1=$(( 16#${e1:full:1} )) n2=$(( 16#${e2:full:1} ))
        [ $(( n1 >> (4 - rem) )) -eq $(( n2 >> (4 - rem) )) ] || return 1
    fi
    return 0
}

# shellcheck disable=SC2206  # intentional IFS=', ' splitting of WHITELIST_IPS
is_safe_ip() {
    # Returns 0 only if the IP may receive a block rule.
    local ip="$1" c w
    if is_ipv4 "$ip"; then
        for c in "${PROTECTED_IPV4[@]}" "${CLOUDFLARE_IPV4[@]}"; do
            ipv4_in_cidr "$ip" "$c" && return 1
        done
        local IFS=', '
        local wl=(${WHITELIST_IPS:-})
        for w in "${wl[@]}"; do
            [ "$ip" = "$w" ] && return 1
        done
        return 0
    fi
    local e
    e=$(ipv6_expand "$ip") || return 1
    case "$e" in
        00000000000000000000000000000000|00000000000000000000000000000001) return 1 ;;
    esac
    # IPv4-mapped ::ffff:a.b.c.d — apply the IPv4 rules to the embedded address
    if [ "${e:0:24}" = "00000000000000000000ffff" ]; then
        local m="${e:24:8}"
        local mapped="$((16#${m:0:2})).$((16#${m:2:2})).$((16#${m:4:2})).$((16#${m:6:2}))"
        is_safe_ip "$mapped" && return 0 || return 1
    fi
    # fc00::/7 (ULA) including fe80::/10 link-local
    case "${e:0:2}" in fc|fd|fe|ff) return 1 ;; esac
    for c in "${CLOUDFLARE_IPV6[@]}"; do
        ipv6_in_cidr "$ip" "$c" && return 1
    done
    local IFS=', '
    local wl=(${WHITELIST_IPS:-})
    for w in "${wl[@]}"; do
        [ -n "$w" ] || continue
        if [[ "$w" == *:* ]]; then
            local ew; ew=$(ipv6_expand "$w") || continue
            [ "$e" = "$ew" ] && return 1
        fi
    done
    return 0
}

path_safe() {
    # chmod/chown targets: absolute, no traversal/space/quotes, not core system paths.
    local p="$1" prot
    [[ "$p" == /* ]] || return 1
    [[ "$p" == *..* ]] && return 1
    [[ "$p" == *[[:space:]]* ]] && return 1
    [[ "$p" == *\"* || "$p" == *\'* ]] && return 1
    for prot in /etc/passwd /etc/shadow /etc/group /etc/gshadow /etc/sudoers /etc/ssh /boot /bin /sbin /usr /lib /lib64 /etc/cron /var/spool/cron /etc/systemd /etc/pam.d /etc/security /root/.ssh /opt/ai-soc; do
        [[ "$p" == "$prot" || "$p" == "$prot"/* ]] && return 1
    done
    return 0
}

validate_remediation() {
    # Strict allowlist scanner. Every non-comment line must match an approved
    # command shape; IP-bearing rules must also pass is_safe_ip. Fails closed.
    local file="$1" line rest ip mode owner path lineno=0
    while IFS= read -r line || [ -n "$line" ]; do
        lineno=$(( lineno + 1 ))
        [[ "$line" =~ ^[[:space:]]*$ ]] && continue
        [[ "$line" =~ ^[[:space:]]*# ]] && continue
        # Reject substitution, chaining, redirection, backgrounding anywhere.
        case "$line" in
            *'$'*|*'`'*|*';'*|*'|'*|*'&'*|*'>'*|*'<'*)
                log_error "allowlist: line $lineno contains shell metacharacters: $line"; return 1 ;;
        esac
        # Trim leading whitespace; strip an optional sudo prefix.
        line="${line#"${line%%[![:space:]]*}"}"
        [ "$line" = "sudo" ] && { log_error "allowlist: bare sudo at line $lineno"; return 1; }
        [[ "$line" == "sudo "* ]] && line="${line#sudo }"
        case "$line" in
            "csf -d "*|"csf -td "*|"csf -a "*)
                rest="${line#csf -}"; rest="${rest#* }"; ip="${rest%% *}"
                ;;
            "ufw deny from "*)
                ip="${line#ufw deny from }"; ip="${ip%% *}"
                ;;
            "iptables -A INPUT -s "*"-j DROP")
                ip="${line#iptables -A INPUT -s }"; ip="${ip%% *}"
                ;;
            "chmod "*)
                rest="${line#chmod }"; mode="${rest%% *}"; path="${rest#* }"
                [[ "$mode" =~ ^[0-7]{3,4}$ ]] || { log_error "allowlist: bad chmod mode at line $lineno"; return 1; }
                path_safe "$path" || { log_error "allowlist: chmod on protected/invalid path at line $lineno: $path"; return 1; }
                continue ;;
            "chown "*)
                rest="${line#chown }"; owner="${rest%% *}"; path="${rest#* }"
                [[ "$owner" =~ ^[a-z_][a-z0-9_-]*(:[a-z_][a-z0-9_-]*)?$ ]] || { log_error "allowlist: bad chown owner at line $lineno"; return 1; }
                path_safe "$path" || { log_error "allowlist: chown on protected/invalid path at line $lineno: $path"; return 1; }
                continue ;;
            "echo "*) continue ;;
            "exit") continue ;;
            "exit "*)
                [[ "$line" =~ ^exit\ [0-9]{1,3}$ ]] || { log_error "allowlist: bad exit at line $lineno"; return 1; }
                continue ;;
            *)
                log_error "allowlist: unauthorized command at line $lineno: $line"; return 1 ;;
        esac
        # IP-bearing rule: validate syntax, then safety.
        if is_ipv4 "$ip" || ipv6_expand "$ip" >/dev/null 2>&1; then
            if ! is_safe_ip "$ip"; then
                log_error "allowlist: refusing to block protected/whitelisted/Cloudflare IP at line $lineno: $ip"
                return 1
            fi
        else
            log_error "allowlist: invalid IP at line $lineno: $ip"
            return 1
        fi
    done < "$file"
    return 0
}

# 4. Extract and Process Remediation Script
process_remediation() {
    mkdir -p "$REMEDIATION_DIR"
    REMEDIATION_FILE="${REMEDIATION_DIR}/remediation_$(date +%F_%H%M%S).sh"
    REMEDIATION_REJECTED=""

    # Extract content between ```bash and ``` lines
    printf '%s\n' "$FINAL_REPORT" | sed -n '/^```bash$/,/^```$/p' | sed '1d;$d' > "$REMEDIATION_FILE"

    if [ -s "$REMEDIATION_FILE" ]; then
        sed -i '1i #!/bin/bash
# --- WARNING: AUTO-GENERATED SCRIPT ---
# Review carefully before running!
# Generated by CyberSecurity Analyst Agent (Community Edition)
' "$REMEDIATION_FILE"
        # Strict allowlist + IP-safety validation BEFORE the file becomes executable.
        if validate_remediation "$REMEDIATION_FILE"; then
            chmod 700 "$REMEDIATION_FILE"
            SCRIPT_MSG="<br><hr><h3>🤖 Auto-Remediation Script Generated (allowlist-validated)</h3><p>An actionable bash script has been created at: <b>$REMEDIATION_FILE</b></p><p>Please review it and run: <code>bash $REMEDIATION_FILE</code> to apply fixes.</p>"
            log_info "Remediation script generated at: $REMEDIATION_FILE"
        else
            REMEDIATION_REJECTED="${REMEDIATION_FILE}.rejected"
            mv "$REMEDIATION_FILE" "$REMEDIATION_REJECTED"
            chmod 600 "$REMEDIATION_REJECTED"
            REMEDIATION_FILE=""
            SCRIPT_MSG="<br><hr><h3>🚫 Remediation Script REJECTED by Allowlist Scanner</h3><p>The AI proposal contained unauthorized commands or protected IPs. It was quarantined (not executable) at: <b>$REMEDIATION_REJECTED</b></p>"
            log_error "CRITICAL SECURITY ALERT: AI-generated remediation failed the allowlist/IP-safety scan."
            log_error "Quarantined for manual review: $REMEDIATION_REJECTED"
        fi
    else
        rm -f "$REMEDIATION_FILE"
        REMEDIATION_FILE=""
    fi
}

# 5. Send Report / Handle Interactive Mode
handle_output() {
    if [ "$INTERACTIVE" -eq 1 ]; then
        echo -e "
========================================================"
        echo -e "🛡️  GEMINI AI SOC REPORT"
        echo -e "========================================================
"
        
        # Display report to terminal (raw markdown for clarity)
        echo -e "$FINAL_REPORT"

        if [ -n "$REMEDIATION_FILE" ]; then
            echo -e "\n--------------------------------------------------------"
            echo -e "⚠️  AUTO-REMEDIATION SCRIPT GENERATED (allowlist-validated)"
            echo -e "Location: $REMEDIATION_FILE"
            echo -e "--------------------------------------------------------\n"
            cat "$REMEDIATION_FILE"
            echo -e "\n"
            # Validation already ran in process_remediation (strict command
            # allowlist + IP-safety filter). Human approval is still mandatory.
            echo -e "\n\e[33m⚠️ WARNING: You are about to execute an AI-generated script with ROOT privileges."
            echo -e "The script passed the strict allowlist and IP-safety scanner, but prompt-injected or obfuscated payloads may still exist."
            echo -e "Review the commands above carefully for any malicious arguments or suspicious network activity.\e[0m\n"
            local confirm="n"
            read -p "Do you explicitly trust and want to execute this remediation script now? (y/N): " confirm || confirm="n"
            if [[ "$confirm" =~ ^[Yy]$ ]]; then
                log_info "Executing remediation script..."
                sudo bash "$REMEDIATION_FILE"
                log_info "Execution complete."
            else
                log_info "Execution aborted. You can run it manually later."
            fi
        elif [ -n "$REMEDIATION_REJECTED" ]; then
            echo -e "\n\e[31m🚫 REMEDIATION SCRIPT REJECTED BY ALLOWLIST SCANNER\e[0m"
            echo -e "The AI proposal contained unauthorized commands or protected IPs."
            echo -e "Quarantined for manual review (NOT executable): $REMEDIATION_REJECTED"
        fi
    else
        # Cron/Non-Interactive Mode - Send Email
        local CONTENT_TYPE="text/html"
        local HTML_BODY=""

        if command -v markdown &> /dev/null; then
            HTML_BODY=$(echo "$FINAL_REPORT" | markdown)
            HTML_BODY="${HTML_BODY}${SCRIPT_MSG}"
        else
            HTML_BODY="<html><body><h3>Markdown renderer not found. Raw Report:</h3><pre>${FINAL_REPORT}</pre>${SCRIPT_MSG}</body></html>"
        fi

        (
            echo "To: $YOUR_EMAIL"
            echo "Subject: Weekly Server Security Briefing for $(hostname)"
            echo "MIME-Version: 1.0"
            echo "Content-Type: $CONTENT_TYPE"
            echo ""
            echo "$HTML_BODY"
        ) | /usr/sbin/sendmail -t
        
        log_info "Log analysis complete. Report sent to $YOUR_EMAIL."
    fi

    if [ "$INTERACTIVE" -eq 1 ]; then
        display_pro_upsell
    fi
}

# --- PRO Features Upsell Dashboard ---
display_pro_upsell() {
    echo -e "\n\e[1;36m┌──────────────────────────────────────────────────────────────────────────┐\e[0m"
    echo -e "\e[1;36m│\e[0m \e[1;37m🚀 UPGRADE TO CYBERSECURITY ANALYST PRO FOR ENTERPRISE DEFENSE\e[0m         \e[1;36m│\e[0m"
    echo -e "\e[1;36m├──────────────────────────────────────────────────────────────────────────┤\e[0m"
    echo -e "\e[1;36m│\e[0m \e[1;32m[PRO FEATURE]\e[0m \e[1;37mAI Threat Insight & OSINT Enrichment\e[0m                       \e[1;36m│\e[0m"
    echo -e "\e[1;36m│\e[0m \e[0;90mAuto-enrich attacker IPs via Shodan & AbuseIPDB for deep context.        \e[1;36m│\e[0m"
    echo -e "\e[1;36m│\e[0m                                                                          \e[1;36m│\e[0m"
    echo -e "\e[1;36m│\e[0m \e[1;32m[PRO FEATURE]\e[0m \e[1;37mBlast Radius Timeline Correlation\e[0m                          \e[1;36m│\e[0m"
    echo -e "\e[1;36m│\e[0m \e[0;90mCross-correlate Nginx, Auth, and DB logs 5 mins before/after breaches.   \e[1;36m│\e[0m"
    echo -e "\e[1;36m│\e[0m                                                                          \e[1;36m│\e[0m"
    echo -e "\e[1;36m│\e[0m \e[1;32m[PRO FEATURE]\e[0m \e[1;37mActive Deception & SSH Tarpitting\e[0m                          \e[1;36m│\e[0m"
    echo -e "\e[1;36m│\e[0m \e[0;90mRoute attackers to endlessh honeypots instead of just dropping packets.  \e[1;36m│\e[0m"
    echo -e "\e[1;36m│\e[0m                                                                          \e[1;36m│\e[0m"
    echo -e "\e[1;36m│\e[0m \e[1;32m[PRO FEATURE]\e[0m \e[1;37mMITRE ATT&CK Mapping & Compliance PDFs\e[0m                    \e[1;36m│\e[0m"
    echo -e "\e[1;36m│\e[0m \e[0;90m1-Click executive reports for SOC2, PCI-DSS, and ISO27001 audits.        \e[1;36m│\e[0m"
    echo -e "\e[1;36m│\e[0m                                                                          \e[1;36m│\e[0m"
    echo -e "\e[1;36m│\e[0m \e[1;32m[PRO FEATURE]\e[0m \e[1;37mCross-Server Global Fleet Defense\e[0m                         \e[1;36m│\e[0m"
    echo -e "\e[1;36m│\e[0m \e[0;90mSync firewall blocks across your entire server cluster instantly.        \e[1;36m│\e[0m"
    echo -e "\e[1;36m├──────────────────────────────────────────────────────────────────────────┤\e[0m"
    echo -e "\e[1;35m│\e[0m \e[1;33m👉 GET PRO TODAY: https://powerhouseconsulting.group/cybersecurity-analyst/#pricing\e[0m \e[1;35m│\e[0m"
    echo -e "\e[1;36m└──────────────────────────────────────────────────────────────────────────┘\e[0m\n"
}

# --- Header Logo ---
display_header() {
    # Design System: Cyberpunk Retro Terminal
    # Matrix Green / Neon Magenta / Cyan
    echo -e "\e[1;35m===========================================================================\e[0m"
    echo -e "\e[1;36m   ______      __                 \e[1;35m_____                      _ __       "
    echo -e "\e[1;36m  / ____/_  __/ /_  ___  _____   \e[1;35m/ ___/___  ________  ______(_) /___  __"
    echo -e "\e[1;36m / /   / / / / __ \/ _ \/ ___/   \e[1;35m\__ \/ _ \/ ___/ / / / ___/ / __/ / / /"
    echo -e "\e[1;36m/ /___/ /_/ / /_/ /  __/ /      \e[1;35m___/ /  __/ /__/ /_/ / /  / / /_/ /_/ / "
    echo -e "\e[1;36m\____/\__, /_.___/\___/_/      \e[1;35m/____/\___/\___/\__,_/_/  /_/\__/\__, /  "
    echo -e "\e[1;36m     /____/                                                    \e[1;35m/____/   \e[0m"
    echo -e "\e[1;35m===========================================================================\e[0m"
    echo -e "\e[1;37m        AI Cybersecurity Log Analyst - \e[1;32mCommunity Edition \e[1;36m$VERSION\e[0m"
    echo -e "\n"
}

interactive_menu() {
    while true; do
        echo -e "\n\e[1;35m[\e[1;36m SYSTEM MAIN MENU \e[1;35m]\e[0m"
        
        # Show config warning if .env not configured
        if [ "$CONFIG_VALID" != "true" ]; then
            echo -e "\e[1;31m━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━\e[0m"
            echo -e "\e[1;37m  ⚠️  .env NOT CONFIGURED — Edit \e[1;33m$ENV_FILE\e[0m \e[1;37mand set \e[1;32mCONFIGURED=true\e[0m"
            echo -e "\e[1;31m━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━\e[0m"
        fi
        
        echo -e "\e[1;36m>\e[0m \e[1;32m1)\e[0m \e[1;37mStart Live Log Scan\e[0m"
        echo -e "   \e[0;90mTime ranges: 24h | 3d | 7d | 14d | Current month\e[0m"
        echo -e "\e[1;36m>\e[0m \e[1;32m2)\e[0m \e[1;37mProactive Hardening Audit\e[0m"
        echo -e "\e[1;36m>\e[0m \e[1;35m3)\e[0m \e[1;33m🔥 Upgrade to PRO Version (Activate License Key)\e[0m"
        echo -e "\e[1;36m>\e[0m \e[1;32m4)\e[0m \e[1;37mQuit Application\e[0m"
        echo -e "\e[1;35m-------------------------------------------------\e[0m"
        read -p "$(echo -e "\e[1;36m[INPUT]\e[0m Select an option [1-4]: ")" choice || { echo; log_info "Input closed (EOF). Exiting."; exit 0; }
        case $choice in
            1)
                if [ "$CONFIG_VALID" != "true" ]; then
                    echo -e "\e[1;31m[ERROR]\e[0m Configure .env first — edit \e[1;33m$ENV_FILE\e[0m and set \e[1;32mCONFIGURED=true\e[0m\n"
                    continue
                fi
                # Time-range submenu
                echo -e "\n\e[1;35m[ \e[1;36mSELECT TIME RANGE \e[1;35m]\e[0m"
                echo -e "\e[1;36m>\e[0m \e[1;32m1)\e[0m \e[1;37mLast 24 hours\e[0m"
                echo -e "\e[1;36m>\e[0m \e[1;32m2)\e[0m \e[1;37mLast 3 days\e[0m"
                echo -e "\e[1;36m>\e[0m \e[1;32m3)\e[0m \e[1;37mLast 7 days\e[0m"
                echo -e "\e[1;36m>\e[0m \e[1;32m4)\e[0m \e[1;37mLast 14 days\e[0m"
                echo -e "\e[1;36m>\e[0m \e[1;32m5)\e[0m \e[1;37mCurrent month\e[0m"
                echo -e "\e[1;36m>\e[0m \e[1;32m6)\e[0m \e[1;37mCancel\e[0m"
                echo -e "\e[1;35m-------------------------------------------------\e[0m"
                read -p "$(echo -e "\e[1;36m[INPUT]\e[0m Select time range [1-6]: ")" range_choice || { echo; log_info "Input closed (EOF). Exiting."; exit 0; }
                case $range_choice in
                    1) LOG_SINCE="24 hours ago"; LOG_MTIME="1"; RANGE_LABEL="Last 24 hours" ;;
                    2) LOG_SINCE="3 days ago";  LOG_MTIME="3"; RANGE_LABEL="Last 3 days" ;;
                    3) LOG_SINCE="7 days ago";  LOG_MTIME="7"; RANGE_LABEL="Last 7 days" ;;
                    4) LOG_SINCE="14 days ago"; LOG_MTIME="14"; RANGE_LABEL="Last 14 days" ;;
                    5) LOG_SINCE="$(date +'%b') 01"; LOG_MTIME="$(date +%d)"; RANGE_LABEL="Current month ($(date +'%b %Y'))" ;;
                    6) echo -e "\e[1;33m[INFO] Scan cancelled. Returning to menu...\e[0m"; continue ;;
                    *) echo -e "\e[1;31m[ERROR] Invalid selection. Returning to menu...\e[0m"; continue ;;
                esac
                
                echo -e "\n\e[1;33m[INFO] Starting Live Log Scan — ${RANGE_LABEL}. Press Ctrl+C to interrupt and return to menu.\e[0m\n"
                (
                    trap 'echo -e "\n\e[1;33m[INFO] Scan interrupted by user. Returning to menu...\e[0m"; exit 130' INT
                    parse_logs "$LOG_SINCE" "$LOG_MTIME" "$RANGE_LABEL"
                    if analyze_with_ai; then
                        process_remediation
                        handle_output
                    fi
                )
                ;;
            2)
                echo -e "\n\e[1;35m[ \e[1;36mAUDIT INITIATED \e[1;35m]\e[0m Scanning system configuration...\n"
                
                local issues=0
                
                # Check SSH config (main file + sshd_config.d drop-ins used by
                # EL9/Ubuntu 22.04+; heuristic grep — 'sshd -T' is authoritative)
                echo -ne "  SSH root login disabled... "
                if grep -qE "^[[:space:]]*PermitRootLogin[[:space:]]+no" /etc/ssh/sshd_config /etc/ssh/sshd_config.d/*.conf 2>/dev/null; then
                    echo -e "\e[1;32m✓\e[0m"
                else
                    echo -e "\e[1;31m✗\e[0m (root login allowed)"
                    ((issues++))
                fi
                
                echo -ne "  SSH password auth disabled... "
                if grep -qE "^[[:space:]]*PasswordAuthentication[[:space:]]+no" /etc/ssh/sshd_config /etc/ssh/sshd_config.d/*.conf 2>/dev/null; then
                    echo -e "\e[1;32m✓\e[0m"
                else
                    echo -e "\e[1;31m✗\e[0m (password auth enabled)"
                    ((issues++))
                fi
                
                # Check firewall
                echo -ne "  Firewall active... "
                if command -v ufw &>/dev/null && ufw status | grep -q "Status: active" 2>/dev/null; then
                    echo -e "\e[1;32m✓\e[0m (UFW)"
                elif command -v csf &>/dev/null && csf -l &>/dev/null 2>&1; then
                    echo -e "\e[1;32m✓\e[0m (CSF)"
                elif command -v iptables &>/dev/null && iptables -L -n | grep -q "DROP\|REJECT" 2>/dev/null; then
                    echo -e "\e[1;32m✓\e[0m (iptables)"
                else
                    echo -e "\e[1;31m✗\e[0m (no active firewall detected)"
                    ((issues++))
                fi
                
                # Check fail2ban
                echo -ne "  Fail2ban active... "
                if systemctl is-active fail2ban &>/dev/null 2>&1; then
                    echo -e "\e[1;32m✓\e[0m"
                else
                    echo -e "\e[1;31m✗\e[0m (not running)"
                    ((issues++))
                fi
                
                # Check unattended-upgrades
                echo -ne "  Unattended security updates... "
                if systemctl is-active unattended-upgrades &>/dev/null 2>&1 || systemctl is-active dnf-automatic &>/dev/null 2>&1; then
                    echo -e "\e[1;32m✓\e[0m"
                else
                    echo -e "\e[1;33m!\e[0m (not installed — recommended)"
                fi
                
                # Check open ports
                echo -ne "  Open ports audit... "
                local open_ports=$(ss -tlnp 2>/dev/null | awk 'NR>1{print $4}' | sed 's/.*://' | sort -nu | tr '\n' ' ')
                if [ -n "$open_ports" ]; then
                    echo -e "\e[1;33m$open_ports\e[0m"
                else
                    echo -e "\e[1;32m✓\e[0m (minimal exposure)"
                fi
                
                echo ""
                if [ "$issues" -eq 0 ]; then
                    echo -e "\e[1;32m✅ No critical hardening issues detected. Your server is running in Stealth Mode.\e[0m"
                else
                    echo -e "\e[1;33m⚠️  $issues hardening issue(s) found. Review the ✗ items above.\e[0m"
                fi
                ;;
            3)
                echo -e "\n\e[1;35m===========================================================================\e[0m"
                echo -e "\e[1;37m🌟 UPGRADE TO CYBERSECURITY ANALYST PRO — ENTERPRISE DEFENSE\e[0m"
                echo -e "\e[1;35m===========================================================================\e[0m"
                echo -e "Our Go-based on-premise PRO dashboard runs directly in your SSH terminal and"
                echo -e "features real-time log scanning, asynchronous AI deep insight context, Slack/Discord"
                echo -e "notifications, and 1-click active IP blocking (CSF/UFW).\n"
                echo -e "How to Upgrade:"
                echo -e "1. Purchase a subscription at: \e[1;33mhttps://powerhouseconsulting.group/cybersecurity-analyst/#pricing\e[0m"
                echo -e "2. Copy your PRO-XXXX-XXXX-XXXX license key sent to your email."
                echo -e "3. Enter your license key below to instantly upgrade and activate PRO.\n"
                read -p "$(echo -e "\e[1;36m[INPUT]\e[0m Enter your License Key (or press Enter to cancel): ")" key || key=""
                if [ -n "$key" ]; then
                    echo -e "\n\e[1;32m[INFO] Contacting PowerHouse validation server...\e[0m"
                    PRO_TMP=$(mktemp /tmp/csa_pro_install.XXXXXX.sh)
                    if curl -fsSL --connect-timeout 10 --max-time 15 "https://ptr.powerhouseconsulting.group/api/dist/install.sh" -o "$PRO_TMP" 2>/dev/null && bash -n "$PRO_TMP" 2>/dev/null; then
                        sudo bash "$PRO_TMP" -- --key "$key"
                        rm -f "$PRO_TMP"
                        exit 0
                    else
                        echo -e "\n\e[1;31m[ERROR] Could not reach the PowerHouse validation server.\e[0m"
                        echo -e "This may be due to network restrictions or the server being temporarily unavailable."
                        echo -e "Please verify your license key and try again, or contact support@powerhouseconsulting.group"
                        echo -e "\nPress Enter to return to the menu..."
                        read || true
                        rm -f "$PRO_TMP"
                    fi
                else
                    echo -e "\n\e[1;33m[INFO] Activation cancelled. Returning to menu...\e[0m"
                fi
                ;;
            4)
                echo -e "\n\e[1;32m[INFO]\e[0m Thank you for using CyberSecurity Analyst Community Edition.\n"
                echo -e "\e[1;33m      ⚡ Upgrade to PRO for real-time monitoring, fleet management,\e[0m"
                echo -e "\e[1;33m         and 1-click active blocking.\e[0m"
                echo -e "\e[1;36m      → https://powerhouseconsulting.group/cybersecurity-analyst/#pricing\e[0m\n"
                exit 0
                ;;
            *)
                log_error "Invalid option selected."
                ;;
        esac
    done
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then

# --- Main Execution Flow ---

# Fast paths that must work without lock/config (used by installer smoke check)
for arg in "$@"; do
    case "$arg" in
        --version|-V)
            echo "CyberSecurity Analyst Agent — Community Edition $VERSION"
            exit 0 ;;
        --help|-h)
            echo "CyberSecurity Analyst Agent — Community Edition $VERSION"
            echo ""
            echo "Usage: csa [OPTION]"
            echo "  (no option)        Interactive TUI menu"
            echo "  --cron, -c         Non-interactive scan; emails report (requires MTA)"
            echo "  --interactive, -i  Force interactive mode"
            echo "  --trial            Show the PRO 14-day free trial link (Stripe)"
            echo "  --activate KEY     Activate a PRO license key"
            echo "  --version, -V      Print version"
            echo "  --help, -h         Show this help"
            echo ""
            echo "Configuration: ${ENV_FILE}"
            echo "Docs: https://github.com/PowerHouse-Consulting-Group/cybersecurity-analyst-agent"
            exit 0 ;;
    esac
done

# Acquire lock (PID-aware; stale locks left by crashes/SIGKILL are reclaimed).
if [ -e "$LOCKFILE" ]; then
    OLD_PID=$(cat "$LOCKFILE" 2>/dev/null)
    if [ -n "$OLD_PID" ] && kill -0 "$OLD_PID" 2>/dev/null; then
        log_error "Script is already running (PID $OLD_PID, lockfile: $LOCKFILE)."
        exit 1
    fi
    log_info "Reclaiming stale lockfile (PID ${OLD_PID:-unknown} is not running)."
    rm -f "$LOCKFILE"
fi
if ! echo $$ > "$LOCKFILE" 2>/dev/null; then
    log_error "Cannot create lockfile $LOCKFILE — check directory permissions (use sudo for /opt/ai-soc installs)."
    exit 1
fi
LOCK_OWNED=1

# Parse CLI Arguments
while [[ "$#" -gt 0 ]]; do
    case $1 in
        --cron|-c) INTERACTIVE=0 ;;
        --interactive|-i) INTERACTIVE=1 ;;
        --version|-V)
            echo "CyberSecurity Analyst Agent — Community Edition $VERSION"
            exit 0
            ;;
        --help|-h)
            echo "CyberSecurity Analyst Agent — Community Edition $VERSION"
            echo ""
            echo "Usage: csa [OPTION]"
            echo "  (no option)        Interactive TUI menu"
            echo "  --cron, -c         Non-interactive scan; emails report (requires MTA)"
            echo "  --interactive, -i  Force interactive mode"
            echo "  --trial            Show the PRO 14-day free trial link (Stripe)"
            echo "  --activate KEY     Activate a PRO license key"
            echo "  --version, -V      Print version"
            echo "  --help, -h         Show this help"
            echo ""
            echo "Configuration: ${ENV_FILE}"
            echo "Docs: https://github.com/PowerHouse-Consulting-Group/cybersecurity-analyst-agent"
            exit 0
            ;;
        --trial)
            log_info "Initiating CyberSecurity Analyst PRO 14-Day Free Trial..."
            echo -e "\n\033[1;33m======================================================================\033[0m"
            echo -e "         \033[1;32m🛡️  CyberSecurity Analyst PRO - 14-Day Free Trial  🛡️\033[0m"
            echo -e "\033[1;33m======================================================================\033[0m"
            echo -e "Unlock the Go-compiled master daemon, visual Terminal UI, Slack/Telegram"
            echo -e "alerts, and 1-click active firewall blocking."
            echo -e "No commitments. Cancel anytime during the trial. Stripe handles secure billing.\n"

            TRIAL_URL="https://buy.stripe.com/00wdRa3mqesC9Z0gWG0co03"
            # Opt-in install attribution (default OFF — zero telemetry).
            # Only when the admin set CSA_ATTRIBUTION_OPTIN=true in .env AND the
            # installer recorded a source tag in .install-source does the tag ride
            # the checkout URL as Stripe client_reference_id. Nothing is sent from
            # this server; the URL opens in the user's own browser, as before.
            OPTIN_FLAG=$(grep -E '^CSA_ATTRIBUTION_OPTIN=' "$ENV_FILE" 2>/dev/null | tail -1 | cut -d= -f2 | tr -d '"' | tr -d "'" | tr -d '[:space:]')
            if [ "$OPTIN_FLAG" = "true" ] && [ -f "${SCRIPT_DIR}/.install-source" ]; then
                INSTALL_SOURCE=$(tr -cd 'A-Za-z0-9_-' < "${SCRIPT_DIR}/.install-source" | cut -c1-64)
                if [ -n "$INSTALL_SOURCE" ]; then
                    TRIAL_URL="${TRIAL_URL}?client_reference_id=csaa-${INSTALL_SOURCE}"
                    log_info "Opt-in attribution enabled: install source '${INSTALL_SOURCE}' attached to checkout URL."
                fi
            fi

            echo -e "\033[1;36mSecure Stripe Trial Link:\033[0m ${TRIAL_URL}"
            echo -e "\033[1;33m======================================================================\033[0m\n"

            # Attempt to open browser if xdg-open/open is available
            if command -v xdg-open &>/dev/null; then
                xdg-open "$TRIAL_URL" &>/dev/null
                log_info "Opening Stripe Secure Checkout in your default browser..."
            elif command -v open &>/dev/null; then
                open "$TRIAL_URL" &>/dev/null
                log_info "Opening Stripe Secure Checkout in your default browser..."
            else
                log_info "Please copy-paste the secure Stripe Link above to start your trial."
            fi

            echo -e "\nAfter starting your trial, you will receive your PRO License Key via email."
            echo -e "Activate your node instantly with:"
            echo -e "  \033[1;32mcsa --activate <YOUR_LICENSE_KEY>\033[0m\n"
            exit 0
            ;;
        --activate|--upgrade)
            if [ -z "${2:-}" ]; then
                log_error "Error: --activate requires a <LICENSE_KEY>"
                exit 1
            fi
            LICENSE_KEY="$2"
            shift
            log_info "Upgrade initiated. Contacting Powerhouse Distribution Server..."
            PRO_TMP=$(mktemp /tmp/csa_pro_install.XXXXXX.sh)
            if curl -fsSL --connect-timeout 10 --max-time 15 "https://ptr.powerhouseconsulting.group/api/dist/install.sh" -o "$PRO_TMP" 2>/dev/null && bash -n "$PRO_TMP" 2>/dev/null; then
                sudo bash "$PRO_TMP" -- --key "$LICENSE_KEY"
                rm -f "$PRO_TMP"
                exit 0
            else
                log_error "Could not reach the PowerHouse validation server (connection timeout or server unreachable)."
                log_error "Please verify your license key and network connectivity, or contact support@powerhouseconsulting.group"
                rm -f "$PRO_TMP"
                exit 1
            fi
            ;;
        *) log_error "Unknown parameter passed: $1 (see --help)"; exit 1 ;;
    esac
    shift
done

if [ "$INTERACTIVE" -eq 1 ]; then
    display_header
    load_config
    check_dependencies
    interactive_menu
else
    load_config
    if [ "$CONFIG_VALID" != "true" ]; then
        log_error "Cannot run cron scan: .env not configured. Set CONFIGURED=true in $ENV_FILE"
        exit 1
    fi
    check_dependencies
    parse_logs
    if analyze_with_ai; then
        process_remediation
        handle_output
    fi
fi

fi
