#!/bin/bash
# Checks the claims in the README: no network code, no reading of file contents, short list of side effects.
#   scripts/audit.sh                 checks the source
#   scripts/audit.sh "PondoSweep.app"    also checks a built app
set -euo pipefail
APP="${1:-}"; [ -n "$APP" ] && APP="$(cd "$APP" && pwd)"
cd "$(dirname "$0")/.."
fail=0

forbid() { # description, pattern
  if grep -rnE "$2" Sources Package.swift; then echo "FAIL  $1"; fail=1; else echo "ok    $1"; fi
}
only() { # description, pattern, expected number of uses
  local n; n=$(grep -rhE "$2" Sources | wc -l | tr -d ' ')
  if [ "$n" = "$3" ]; then echo "ok    $1 ($n)"; else echo "FAIL  $1: expected $3, found $n"; grep -rnE "$2" Sources || true; fail=1; fi
}

echo "== Source"
forbid "no network APIs" 'URLSession|URLRequest|NWConnection|NWPathMonitor|CFSocket|CFStream|WKWebView|import (Network|WebKit|CFNetwork|MultipeerConnectivity)|[^a-zA-Z](socket|connect|getaddrinfo)\('
forbid "no third-party packages" '\.package\('
forbid "no reading of file contents" '(String|Data|NSData|NSImage)\(contentsOf|FileHandle\(for|InputStream\(|fopen\(|mmap\(|contents\(atPath|AsyncBytes|\.resourceBytes'
forbid "no permanent deletion" 'removeItem|unlink\(|rmdir\(|unlinkat\('
forbid "no scripts or privilege escalation" 'NSAppleScript|osascript|AuthorizationExecute|SMAppService|SMJobBless|/bin/(ba|z)?sh'
only "moves to the Trash in one place" 'trashItem\(' 1
only "runs one external tool" 'Process\(\)' 1
only "that tool is Apple's diskutil" 'executableURL = URL\(fileURLWithPath: "/usr/sbin/diskutil"\)' 1
only "writes a file only in diagnostics builds" '\.write\(' 1
only "saves one preference (map or classic view)" 'UserDefaults\.standard\.set\(' 1
only "opens a descriptor only to test access" 'Darwin\.open\(' 1

if [ -n "$APP" ]; then
  echo "== App: $APP"
  BIN="$APP/Contents/MacOS/PondoSweep"
  # Whole outputs first: with pipefail, `cmd | grep -q` can fail just because grep stopped early.
  libs=$(otool -L "$BIN"); symbols=$(nm -u "$BIN"); text=$(strings -a - "$BIN")
  signature=$(codesign -dv "$APP" 2>&1); entitlements=$(codesign -d --entitlements - "$APP" 2>/dev/null || true)
  check() { # description, text to search, pattern, yes = must be there / no = must not
    local found=no; grep -qE -- "$3" <<<"$2" && found=yes
    if [ "$found" = "$4" ]; then echo "ok    $1"; else echo "FAIL  $1"; fail=1; fi
  }
  check "links no network framework" "$libs" '/(Network|CFNetwork|WebKit)\.framework' no
  check "imports no network symbols" "$symbols" 'URLSession|_socket$|_connect$|_getaddrinfo$|_nw_' no
  check "contains no diagnostics modes" "$text" '#locked|unreadable=' no
  check "hardened runtime on" "$signature" 'flags=.*runtime' yes
  check "asks for no entitlements" "$entitlements" 'Key' no
fi
exit $fail
