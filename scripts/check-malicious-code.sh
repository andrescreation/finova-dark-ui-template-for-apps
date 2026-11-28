#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

echo "=== [1/4] Scanning for Forbidden Dropped Files & Directories ==="
if [ -d ".vscode" ] || [ -d ".idea" ]; then
  echo "[FAIL] Forbidden IDE folder (.vscode or .idea) detected!"
  exit 1
fi

FORBIDDEN_EXT=$(find . -maxdepth 4 \
  -not -path './.git/*' \
  -not -path './node_modules/*' \
  -not -path './.next/*' \
  \( -iname '*.bat' -o -iname '*.cmd' -o -iname '*.ps1' -o -iname '*.vbs' -o -iname '*.exe' -o -iname '*.dll' -o -iname '*.scr' -o -iname '*.msi' -o -iname '*.com' -o -iname '*.pif' \) || true)

if [ -n "$FORBIDDEN_EXT" ]; then
  echo "[FAIL] Forbidden executable/script artifact detected:"
  echo "$FORBIDDEN_EXT"
  exit 1
fi

UNAUTHORIZED_SH=$(find . -maxdepth 4 \
  -not -path './.git/*' \
  -not -path './node_modules/*' \
  -not -path './.next/*' \
  -not -path './scripts/*' \
  -iname '*.sh' || true)

if [ -n "$UNAUTHORIZED_SH" ]; then
  echo "[FAIL] Unauthorized shell script outside scripts/ detected:"
  echo "$UNAUTHORIZED_SH"
  exit 1
fi

echo "=== [2/4] Scanning for Remote Code Injection & Arbitrary Execution ==="
INJECTION_HITS=$(grep -rnE \
  --exclude-dir={.git,node_modules,.next} \
  --exclude="check-malicious-code.sh" \
  '(\beval\s*\(|new\s+Function\s*\(|child_process|execSync|spawnSync|setTimeout\s*\(\s*["'\''`]|setInterval\s*\(\s*["'\''`]|curl\s+[^|]*\|\s*(ba)?sh|wget\s+[^|]*\|\s*(ba)?sh|dangerouslySetInnerHTML)' \
  app/ components/ hooks/ lib/ 2>/dev/null || true)

if [ -n "$INJECTION_HITS" ]; then
  echo "[FAIL] Potential code injection or unsafe execution sink detected:"
  echo "$INJECTION_HITS"
  exit 1
fi

echo "=== [3/4] Scanning for Obfuscated or Malformed Code ==="
OBFUSCATION_HITS=$(grep -rnE \
  --exclude-dir={.git,node_modules,.next} \
  --exclude="check-malicious-code.sh" \
  --exclude="pnpm-lock.yaml" \
  '((\\x[0-9a-fA-F]{2}){8,}|(\\u00[0-9a-fA-F]{2}){8,}|Buffer\.from\([^)]+,[^)]*base64[^)]*\)\s*\.toString\(\))' \
  app/ components/ hooks/ lib/ 2>/dev/null || true)

if [ -n "$OBFUSCATION_HITS" ]; then
  echo "[FAIL] Obfuscated escape chain or base64 code execution detected:"
  echo "$OBFUSCATION_HITS"
  exit 1
fi

# Check for Trojan Source bidirectional Unicode characters
BIDI_HITS=$(grep -rnP \
  --exclude-dir={.git,node_modules,.next} \
  '[\x{202A}-\x{202E}\x{2066}-\x{2069}]' \
  app/ components/ hooks/ lib/ scripts/ 2>/dev/null || true)

if [ -n "$BIDI_HITS" ]; then
  echo "[FAIL] Trojan-Source bidirectional Unicode characters detected:"
  echo "$BIDI_HITS"
  exit 1
fi

# Check for single-line obfuscated blobs (>4,000 chars) in source files
LONG_LINES=$(find app components hooks lib -type f \( -name '*.ts' -o -name '*.tsx' -o -name '*.js' -o -name '*.mjs' \) -exec awk 'length($0) > 4000 { print FILENAME ":" FNR " (length " length($0) ")" }' {} +)
if [ -n "$LONG_LINES" ]; then
  echo "[FAIL] Single-line obfuscated blob (>4000 chars) detected:"
  echo "$LONG_LINES"
  exit 1
fi

echo "=== [4/4] Scanning Supply-Chain & Secret Leaks ==="
LIFECYCLE_HOOKS=$(grep -E '"(preinstall|install|postinstall|prepare)"\s*:' package.json || true)
if [ -n "$LIFECYCLE_HOOKS" ]; then
  echo "[FAIL] Forbidden lifecycle hook in package.json:"
  echo "$LIFECYCLE_HOOKS"
  exit 1
fi

if [ -f "pnpm-lock.yaml" ]; then
  UNSAFE_LOCK=$(grep -nE '(\bhttp://|git\+|file://|tarball:\s*http:)' pnpm-lock.yaml || true)
  if [ -n "$UNSAFE_LOCK" ]; then
    echo "[FAIL] Non-HTTPS or unsafe tarball URL in pnpm-lock.yaml:"
    echo "$UNSAFE_LOCK"
    exit 1
  fi
fi

SECRET_HITS=$(grep -rnE \
  --exclude-dir={.git,node_modules,.next} \
  --exclude="check-malicious-code.sh" \
  --exclude="mandatory.md" \
  --exclude="architecture-log.md" \
  '(sk_live_[0-9a-zA-Z]+|service_role\s*[:=]\s*["'\''][^"'\'']+["'\'']|ghp_[0-9a-zA-Z]{20,}|AIza[0-9A-Za-z\-_]{35}|-----BEGIN (RSA |EC |OPENSSH |)PRIVATE KEY-----)' \
  . 2>/dev/null || true)

if [ -n "$SECRET_HITS" ]; then
  echo "[FAIL] Hardcoded secret prefix detected:"
  echo "$SECRET_HITS"
  exit 1
fi

echo "[PASS] All 4 anti-malware, anti-obfuscation, and supply-chain gates passed with 0 findings."
exit 0
