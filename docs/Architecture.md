# The Fortress Architecture: AI Log Analyst

The **Autonomous AI Cybersecurity Log Analyst** acts as a lightweight, read-only daemon on your Linux servers. Instead of running heavy agents that consume resources, this script leverages built-in Linux utilities to stream pre-filtered log data to Google's Gemini AI for deep-code and behavioral analysis.

## Core Data Flow

1.  **Ingestion & Aggregation**: The script uses `find`, `grep`, and `nice` (to ensure low I/O priority) to scan local web and system logs (Apache, Nginx, `/var/log/syslog`, `/var/log/maillog`) for critical threat keywords (`error`, `denied`, `crashed`).
2.  **Noise Reduction**: A robust regex filter (`NOISE_FILTER`) strips out benign events (e.g., missing `favicon.ico` or basic 404s).
3.  **Truncation**: To optimize for API token limits and prevent payload injection, massive log entries are truncated to `MAX_LINE_LENGTH` (default: 500 characters).
4.  **PII Scrubbing**: Before any transmission, the local scrubber masks IPv4/IPv6 addresses, emails, and credential material (`scrub_pii`). With `LLM_PROVIDER="local"` nothing leaves the server at all.
5.  **AI Intelligence (Multi-LLM)**: The sanitized summary is structured into JSON and sent to the configured provider — Gemini (Developer API key or Vertex AI fallback), OpenAI, Anthropic Claude, xAI/Grok, or a local Ollama/LM Studio engine — with connect/max timeouts and HTTP status checks.
6.  **Remediation Generation**: The model outputs a Markdown report plus a proposed Bash remediation script (`csf`/`ufw`/`iptables` blocks, guarded `chmod`/`chown`).
7.  **Allowlist + IP-Safety Validation**: Every proposal is validated in both modes: exact command shapes only, shell metacharacters rejected, and block targets screened against loopback/RFC1918/CGNAT/Cloudflare/`WHITELIST_IPS`. Failures are quarantined (`*.sh.rejected`, not executable).
8.  **Action/Notification**: 
    - In **Interactive Mode**, the IT administrator reviews the validated script and explicitly confirms before execution.
    - In **Cron Mode** (`--cron`), the Markdown report and script location are emailed to the configured CISO/IT Operations team; nothing is auto-executed.

## High-Availability Integration

While this agent is highly capable as a standalone tool, it performs best when integrated into **High-Availability VPS Architectures** featuring upstream edge caching and Enterprise Web Application Firewalls (WAFs) like Cloudflare.

The Analyst agent monitors the "origin" server, catching sophisticated threats that bypass the edge layer (e.g., Application-level exploits, malicious PHP uploads, brute-force SSH attempts).

---

> 🏢 **Require a Custom Integration?**
> Integrating this SOC agent into custom architectures requires precision tuning. Let **PowerHouse Consulting** deploy this for you securely.
> 👉 **[Schedule a Deep-Code Diagnostic & Custom Deployment](https://powerhouseconsulting.group/infrastructure-security)**

---

## License & Ownership

**IP License holder and point of contact:**

**PowerHouse Consulting Group Pte Ltd**  
160 Robinson Road  
SBF Center Unit #24-09,  
068914, Singapore  
ACRA UEN 202108925N  

📧 **Contact:** support (at) powerhouseconsulting.group

## 🛡️ Security Safeguards & Zero Trust Automation

This agent is built with **Zero Trust Automation** principles to ensure it cannot compromise your server's integrity:
- **Explicit Permission Mandate:** The AI operates as an advisory tool. It proposes remediations as purely executable Bash scripts that *require* a human System Administrator's explicit confirmation before execution.
- **Database Protection:** The AI is strictly forbidden from executing raw database queries or modifications (MySQL, MariaDB, PostgreSQL). All DB-related fixes are provided as manual text instructions.
- **Core System Integrity:** The AI is restricted from proposing modifications to core OS files (e.g., `/etc/passwd`, `/etc/sudoers`) and blocked from using destructive commands (`rm -rf`, `truncate`).
- **Safe Network Abstraction:** The agent relies on safe firewall wrappers (`csf`, `ufw`) and will never execute raw `iptables --flush` commands that could sever administrative access.
