#!/usr/bin/env bash
# Fails if a tracked file holds something that must never be in this public repo:
# a server host name, an IP address, a personal email, or a long token-like string.
# Lines that are allowed to match go in scripts/privacy-allow.txt (fixed strings).
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"
allow=scripts/privacy-allow.txt
bad=0
check() { # name, extended regex
  local hits
  hits=$(git ls-files -z | grep -zv -e '^scripts/privacy-check.sh$' -e '^scripts/privacy-allow.txt$' -e '\.png$' \
    | xargs -0 grep -nIE -e "$2" 2>/dev/null | { [ -s "$allow" ] && grep -vFf "$allow" || cat; } || true)
  if [ -n "$hits" ]; then echo "privacy-check: $1"; echo "$hits"; bad=1; fi
}
check "server host name" 'duckdns|ts\.net|tail[0-9a-f]{6}'
check "IPv4 address" '(^|[^0-9.])([0-9]{1,3}\.){3}[0-9]{1,3}([^0-9.]|$)'
check "email address" '[A-Za-z0-9._%+-]+@([A-Za-z0-9-]+\.)+[A-Za-z]{2,}'
# Token-like: a run of 40 or more key characters that mixes letters and digits (plain long identifiers pass).
tok=$(git ls-files -z | grep -zv -e '^scripts/privacy-check.sh$' -e '^scripts/privacy-allow.txt$' -e '\.png$' \
  | xargs -0 grep -noIE -e '[A-Za-z0-9+/_-]{40,}' 2>/dev/null | grep -E ':[^:]*[0-9][^:]*$' | grep -E ':[^:]*[A-Za-z][^:]*$' \
  | { [ -s "$allow" ] && grep -vFf "$allow" || cat; } || true)
if [ -n "$tok" ]; then echo "privacy-check: token-like string"; echo "$tok"; bad=1; fi
[ "$bad" -eq 0 ] && echo "privacy-check: clean"
exit "$bad"
