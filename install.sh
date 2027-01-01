#!/bin/bash
# =================================================================
# CyberSecurity Analyst Agent — Community Edition installer
# Copyright (C) 2026 PowerHouse Consulting Group Pte Ltd
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Free forever. No registration, no credit card, no telemetry.
# This installer downloads the agent from GitHub over HTTPS and
# installs it to /opt/ai-soc with a system-wide 'csa' command.
#
# Usage:
#   curl -fsSL https://powerhouseconsulting.group/cybersecurity-analyst-agent/install.sh | sudo bash
#   ... | sudo bash -s -- --source gads-q1        (optional install-source tag, local only)
#   ... | sudo bash -s -- --version v1.3.0        (pin a specific release tag)
#
# Environment overrides:
#   CSA_VERSION        git ref to install (default: latest GitHub release tag, fallback main)
#   CSA_INSTALL_SOURCE optional attribution tag [A-Za-z0-9_-]{1,64}; stored locally, never transmitted
# =================================================================
set -euo pipefail

REPO="PowerHouse-Consulting-Group/cybersecurity-analyst-agent"
INSTALL_DIR="/opt/ai-soc"
CSA_VERSION="${CSA_VERSION:-}"
INSTALL_SOURCE="${CSA_INSTALL_SOURCE:-}"

usage() {
    cat <<'USAGE'
CyberSecurity Analyst Agent — Community Edition installer

Options:
  --source TAG      Record an install-source tag locally in /opt/ai-soc/.install-source
                    (opt-in attribution; nothing is transmitted by the agent).
                    TAG must match [A-Za-z0-9_-]{1,64}.
  --version REF     Install a specific git ref (tag/branch). Default: latest release tag.
  --help, -h        Show this help.

Environment: CSA_VERSION, CSA_INSTALL_SOURCE (same meaning as the flags).
USAGE
}

die() { echo "[ERROR] $*" >&2; exit 1; }

while [[ $# -gt 0 ]]; do
    case "$1" in
        --source)
            [[ $# -ge 2 ]] || die "--source requires a TAG argument"
            INSTALL_SOURCE="$2"; shift 2 ;;
        --source=*) INSTALL_SOURCE="${1#*=}"; shift ;;
        --version)
            [[ $# -ge 2 ]] || die "--version requires a REF argument"
            CSA_VERSION="$2"; shift 2 ;;
        --version=*) CSA_VERSION="${1#*=}"; shift ;;
        --help|-h) usage; exit 0 ;;
        *) die "Unknown option: $1 (see --help)" ;;
    esac
done

if [ -n "$INSTALL_SOURCE" ] && ! [[ "$INSTALL_SOURCE" =~ ^[A-Za-z0-9_-]{1,64}$ ]]; then
    die "Invalid --source tag '$INSTALL_SOURCE' (allowed: A-Z a-z 0-9 _ - , max 64 chars)"
fi

echo "Installing CyberSecurity Analyst Agent — Community Edition..."

# --- Privilege handling (root or sudo) ---
SUDO=""
if [ "$(id -u)" -ne 0 ]; then
    command -v sudo >/dev/null 2>&1 || die "Not root and 'sudo' not found. Re-run as root or install sudo."
    SUDO="sudo"
fi

# --- Dependencies ---
echo "Checking required dependencies (jq, curl)..."
NEEDED=()
command -v jq   >/dev/null 2>&1 || NEEDED+=(jq)
command -v curl >/dev/null 2>&1 || NEEDED+=(curl)
if [ "${#NEEDED[@]}" -gt 0 ]; then
    echo "Installing missing packages: ${NEEDED[*]}"
    if command -v apt-get >/dev/null 2>&1; then
        $SUDO apt-get update && $SUDO apt-get install -y "${NEEDED[@]}"
    elif command -v dnf >/dev/null 2>&1; then
        $SUDO dnf install -y "${NEEDED[@]}"
    elif command -v yum >/dev/null 2>&1; then
        $SUDO yum install -y "${NEEDED[@]}"
    else
        die "No supported package manager (apt-get/dnf/yum). Install 'jq' and 'curl' manually, then re-run."
    fi
fi
command -v jq   >/dev/null 2>&1 || die "jq still missing after install attempt."
command -v curl >/dev/null 2>&1 || die "curl still missing after install attempt."

# --- Resolve version (latest release tag by default; reproducible installs) ---
if [ -z "$CSA_VERSION" ]; then
    CSA_VERSION=$(curl -fsSL --connect-timeout 15 --max-time 30 \
        "https://api.github.com/repos/$REPO/releases/latest" 2>/dev/null \
        | jq -r '.tag_name // empty' 2>/dev/null) || CSA_VERSION=""
    if [ -z "$CSA_VERSION" ]; then
        echo "[WARN] Could not resolve latest release tag (GitHub API unreachable/rate-limited). Falling back to 'main'."
        CSA_VERSION="main"
    fi
fi
echo "Installing ref: $CSA_VERSION"

# --- Download to a private temp dir, validate BEFORE touching /opt ---
TMP_DIR=$(mktemp -d /tmp/csa_install.XXXXXX)
trap 'rm -rf "$TMP_DIR"' EXIT
BASE="https://raw.githubusercontent.com/$REPO/$CSA_VERSION"
curl -fsSL --retry 3 --connect-timeout 15 --max-time 60 "$BASE/cybersecurity_analyst.sh" -o "$TMP_DIR/cybersecurity_analyst.sh" \
    || die "Download failed: $BASE/cybersecurity_analyst.sh (nothing installed)"
curl -fsSL --retry 3 --connect-timeout 15 --max-time 60 "$BASE/.env.example" -o "$TMP_DIR/.env.example" \
    || die "Download failed: $BASE/.env.example (nothing installed)"
bash -n "$TMP_DIR/cybersecurity_analyst.sh" || die "Downloaded script failed syntax validation — aborting (nothing installed)."
head -n 1 "$TMP_DIR/cybersecurity_analyst.sh" | grep -q '^#!/bin/bash' || die "Downloaded file is not a bash script (proxy error page?) — aborting."

# --- Install (idempotent: preserves an existing .env) ---
$SUDO mkdir -p "$INSTALL_DIR"
$SUDO install -m 755 "$TMP_DIR/cybersecurity_analyst.sh" "$INSTALL_DIR/cybersecurity_analyst.sh"
$SUDO install -m 644 "$TMP_DIR/.env.example" "$INSTALL_DIR/.env.example"
if [ ! -f "$INSTALL_DIR/.env" ]; then
    # .env holds API keys: mode 600, owned by the invoking (sudo) user when present.
    ENV_OWNER_OPT=()
    if [ -n "${SUDO_USER:-}" ] && [ "${SUDO_USER}" != "root" ]; then
        ENV_OWNER_OPT=(-o "$SUDO_USER")
    fi
    $SUDO install -m 600 "${ENV_OWNER_OPT[@]}" "$TMP_DIR/.env.example" "$INSTALL_DIR/.env"
    echo "Created $INSTALL_DIR/.env (mode 600) — edit it before running scans."
else
    echo "Preserving existing $INSTALL_DIR/.env"
fi

# --- Optional install-source tag (LOCAL ONLY — no telemetry, no network call) ---
if [ -n "$INSTALL_SOURCE" ]; then
    printf '%s\n' "$INSTALL_SOURCE" | $SUDO tee "$INSTALL_DIR/.install-source" >/dev/null
    $SUDO chmod 644 "$INSTALL_DIR/.install-source"
    echo "Recorded install source '$INSTALL_SOURCE' in $INSTALL_DIR/.install-source (local only)."
fi

# --- System-wide 'csa' wrapper ---
echo "Creating system-wide terminal shortcut: 'csa'..."
$SUDO tee /usr/local/bin/csa > /dev/null << 'EOF'
#!/bin/bash
# CyberSecurity Analyst Agent — Community Edition CLI shortcut
exec /opt/ai-soc/cybersecurity_analyst.sh "$@"
EOF
$SUDO chmod 755 /usr/local/bin/csa

# --- Post-install smoke check ---
$SUDO /opt/ai-soc/cybersecurity_analyst.sh --version || die "Installed script failed its --version smoke check."

echo ""
echo "Installation complete!"
echo "  1. Configure:  sudo nano $INSTALL_DIR/.env   (set CONFIGURED=true, provider, key, log paths)"
echo "  2. Run:        csa"
echo "Docs: https://github.com/$REPO"
echo "Privacy: no telemetry. With a local LLM (Ollama/LM Studio) zero data leaves your server;"
echo "         with cloud providers, logs are PII-scrubbed locally before transmission."
