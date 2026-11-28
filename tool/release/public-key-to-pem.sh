#!/bin/sh
# Convert the raw Ed25519 public key from the runbook to PEM (ADR-0013).
set -eu
export LC_ALL=C

key=$(cat "$1")
case "$key" in
    ''|PUBLIC_KEY_NOT_SET) printf '%s\n' 'public key not set' >&2; exit 1 ;;
esac
if ! printf '%s\n' "$key" | grep -Eq '^[A-Za-z0-9+/]{43}=$'; then
    printf '%s\n' 'Expected a base64-encoded 32-byte Ed25519 public key.' >&2
    exit 1
fi

# RFC 8410 SubjectPublicKeyInfo header for a 32-byte Ed25519 key.
{
    printf '\060\052\060\005\006\003\053\145\160\003\041\000'
    printf '%s' "$key" | openssl base64 -d -A
} | openssl pkey -pubin -inform DER -pubout
