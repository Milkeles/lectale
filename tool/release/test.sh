#!/bin/sh
set -eu

release_tool=$(cd "$(dirname "$0")" && pwd)
script=$release_tool/sign-and-verify.sh
tag=lectale-v1.2.3
umask 077
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' 0
trap 'exit 1' HUP INT TERM

openssl genpkey -algorithm ED25519 -out "$scratch/key.pem"
openssl pkey -in "$scratch/key.pem" -pubout -outform DER -out "$scratch/public.der"
tail -c 32 "$scratch/public.der" | openssl base64 -A > "$scratch/public.b64"
sh "$release_tool/public-key-to-pem.sh" "$scratch/public.b64" > "$scratch/public.pem"
openssl genpkey -algorithm ED25519 -out "$scratch/other.pem"
openssl genpkey -algorithm EC -pkeyopt ec_paramgen_curve:P-256 -out "$scratch/ec.pem"

mkdir "$scratch/assets"
cd "$scratch/assets"
printf 'first\n' > first.zip
printf 'second\n' > second.apk

verify() {
    sh "$script" verify "$1" "$scratch/public.pem" first.zip second.apk
}

expect_failure() {
    case_name=$1
    reason=$2
    shift 2
    if "$@" > "$scratch/failure.log" 2>&1; then
        printf 'FAIL: accepted %s\n' "$case_name" >&2
        exit 1
    fi
    if ! grep -Fxq -- "$reason" "$scratch/failure.log"; then
        printf 'FAIL: %s did not report "%s"\n' "$case_name" "$reason" >&2
        cat "$scratch/failure.log" >&2
        exit 1
    fi
    printf 'PASS: rejected %s (%s)\n' "$case_name" "$reason"
}

sh "$script" sign "$tag" "$scratch/key.pem" first.zip second.apk
verify "$tag"
# Verify the wire format independently of the release script.
printf '%s\n' "$tag" > "$scratch/message"
cat SHA256SUMS >> "$scratch/message"
openssl base64 -d -A -in SHA256SUMS.sig -out "$scratch/signature"
openssl pkeyutl -verify -rawin -pubin -inkey "$scratch/public.pem" \
    -in "$scratch/message" -sigfile "$scratch/signature" > /dev/null
printf '%s\n' 'PASS: generated and verified both checksum files'

printf 'First\n' > first.zip
expect_failure 'a changed asset byte' 'Asset checksums do not match SHA256SUMS.' verify "$tag"
printf 'first\n' > first.zip

cp SHA256SUMS "$scratch/original-sums"
sed '1s/first.zip/other.zip/' "$scratch/original-sums" > SHA256SUMS
expect_failure 'a changed checksum line' 'Checksum signature verification failed.' verify "$tag"
mv "$scratch/original-sums" SHA256SUMS

expect_failure 'the wrong tag' 'Checksum signature verification failed.' verify lectale-v1.2.4

mv SHA256SUMS.sig "$scratch/original-signature"
expect_failure 'a missing signature' 'Missing SHA256SUMS.sig.' verify "$tag"
mv "$scratch/original-signature" SHA256SUMS.sig

touch extra.zip
expect_failure 'an extra file' 'Unexpected asset: extra.zip' verify "$tag"
rm extra.zip

for bad_name in ../x -x .x; do
    expect_failure "asset name $bad_name" "Invalid asset name: $bad_name" \
        sh "$script" verify "$tag" "$scratch/public.pem" "$bad_name"
done

expect_failure 'a non-Ed25519 key' 'Expected an Ed25519 key.' \
    sh "$script" sign "$tag" "$scratch/ec.pem" first.zip second.apk

sh "$script" sign "$tag" "$scratch/other.pem" first.zip second.apk
expect_failure 'a signature from another key' 'Checksum signature verification failed.' verify "$tag"

printf '%s\n' PUBLIC_KEY_NOT_SET > "$scratch/placeholder.b64"
expect_failure 'the public key placeholder' 'public key not set' \
    sh "$release_tool/public-key-to-pem.sh" "$scratch/placeholder.b64"
