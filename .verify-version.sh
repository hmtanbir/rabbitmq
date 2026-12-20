#!/bin/bash
# Guard: verify that the SHA256 pinned in the Dockerfile actually matches the
# RabbitMQ tarball for the pinned RABBITMQ_VERSION. A version bump that forgets
# to update the hash (or vice versa) fails here instead of in a remote build.
set -euo pipefail

dockerfile="${1:-$(dirname "$0")/Dockerfile}"

version=$(grep -oE '^ARG RABBITMQ_VERSION=[0-9]+\.[0-9]+\.[0-9]+' "$dockerfile" | cut -d= -f2)
expected=$(grep -oE '^ARG RABBITMQ_SHA256=[0-9a-f]{64}' "$dockerfile" | cut -d= -f2)

if [ -z "${version:-}" ] || [ -z "${expected:-}" ]; then
    echo "ERROR: could not read RABBITMQ_VERSION / RABBITMQ_SHA256 from Dockerfile" >&2
    exit 1
fi

url="https://github.com/rabbitmq/rabbitmq-server/releases/download/v${version}/rabbitmq-server-generic-unix-${version}.tar.xz"
tmp=$(mktemp)
trap 'rm -f "$tmp"' EXIT

echo "Verifying RabbitMQ ${version} (expected SHA256 ${expected})"
curl -fSL "$url" -o "$tmp"

if command -v sha256sum >/dev/null 2>&1; then
    actual=$(sha256sum "$tmp" | awk '{print $1}')
else
    actual=$(shasum -a 256 "$tmp" | awk '{print $1}')
fi

if [ "$actual" != "$expected" ]; then
    echo "ERROR: checksum mismatch for RabbitMQ ${version}" >&2
    echo "  pinned:   ${expected}" >&2
    echo "  actual:   ${actual}" >&2
    echo "  The RABBITMQ_SHA256 in the Dockerfile does not match the ${version} tarball." >&2
    exit 1
fi

echo "OK: pinned SHA256 matches RabbitMQ ${version} tarball"
