#!/bin/sh
# ADR-0013: sign or verify a checksum manifest for an explicit list of assets.
# Run from the asset directory. Keys are PEM files, and asset arguments are basenames.
set -eu
export LC_ALL=C

if [ "$#" -lt 4 ]; then
    printf '%s\n' 'Usage: sign-and-verify.sh sign|verify TAG KEY.pem ASSET...' >&2
    exit 2
fi
mode=$1
tag=$2
key=$3
shift 3

case "$tag" in
    lectale-v?*) ;;
    *) printf '%s\n' 'Invalid release tag.' >&2; exit 2 ;;
esac
case "$tag" in
    *[!A-Za-z0-9._+-]*) printf '%s\n' 'Invalid release tag.' >&2; exit 2 ;;
esac

for asset do
    case "$asset" in
        ''|[-.]*|*[!A-Za-z0-9._-]*|SHA256SUMS|SHA256SUMS.sig)
            printf 'Invalid asset name: %s\n' "$asset" >&2
            exit 2
            ;;
    esac
    [ -f "$asset" ] || { printf 'Missing asset: %s\n' "$asset" >&2; exit 1; }
done

# Check the directory as well as the arguments, including hidden entries.
for entry in * .[!.]* ..?*; do
    [ -e "$entry" ] || [ -L "$entry" ] || continue
    case "$entry" in
        SHA256SUMS|SHA256SUMS.sig) continue ;;
    esac
    for asset do
        [ "$entry" != "$asset" ] || break
    done
    if [ "$entry" != "$asset" ]; then
        printf 'Unexpected asset: %s\n' "$entry" >&2
        exit 1
    fi
done

umask 077
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' 0
trap 'exit 1' HUP INT TERM

case "$mode" in
    sign)
        openssl pkey -in "$key" -pubout -out "$scratch/public.pem"
        public_key=$scratch/public.pem
        ;;
    verify)
        public_key=$key
        ;;
    *)
        printf 'Unknown mode: %s\n' "$mode" >&2
        exit 2
        ;;
esac

key_info=$(openssl pkey -pubin -in "$public_key" -text_pub -noout)
case "$key_info" in
    'ED25519 Public-Key:'*) ;;
    *) printf '%s\n' 'Expected an Ed25519 key.' >&2; exit 1 ;;
esac

# Build the expected manifest from the requested files so verification also
# rejects a signed manifest with missing, extra or reordered entries.
for asset do
    digest=$(openssl dgst -sha256 -r "$asset")
    printf '%s  %s\n' "${digest%% *}" "$asset"
done > "$scratch/SHA256SUMS"

if [ "$mode" = sign ]; then
    { printf '%s\n' "$tag"; cat "$scratch/SHA256SUMS"; } > "$scratch/message"
    openssl pkeyutl -sign -rawin -inkey "$key" \
        -in "$scratch/message" -out "$scratch/signature"
    openssl base64 -A -in "$scratch/signature" -out "$scratch/SHA256SUMS.sig"
    mv "$scratch/SHA256SUMS" "$scratch/SHA256SUMS.sig" .
else
    [ -f SHA256SUMS ] || { printf '%s\n' 'Missing SHA256SUMS.' >&2; exit 1; }
    [ -f SHA256SUMS.sig ] || { printf '%s\n' 'Missing SHA256SUMS.sig.' >&2; exit 1; }
    { printf '%s\n' "$tag"; cat SHA256SUMS; } > "$scratch/message"
    openssl base64 -d -A -in SHA256SUMS.sig -out "$scratch/signature"
    if ! openssl pkeyutl -verify -rawin -pubin -inkey "$public_key" \
        -in "$scratch/message" -sigfile "$scratch/signature" > /dev/null; then
        printf '%s\n' 'Checksum signature verification failed.' >&2
        exit 1
    fi
    if ! cmp -s "$scratch/SHA256SUMS" SHA256SUMS; then
        printf '%s\n' 'Asset checksums do not match SHA256SUMS.' >&2
        exit 1
    fi
fi
