#!/bin/bash

if [ -n "$1" ]; then
    NEW_VERSION="$1"
else
    read -p "Enter new version: " NEW_VERSION
fi

if [ -z "$NEW_VERSION" ]; then
    echo "No version provided. Exiting."
    exit 1
fi

if ! [[ "$NEW_VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    echo "Invalid version format: $NEW_VERSION (expected X.Y.Z)"
    exit 1
fi

update_file() {
    local file="$1"
    local token="$2"
    local current next

    current=$(grep -oE "[${token}]=[0-9]+\.[0-9]+\.[0-9]+" "$file")
    if [ -z "$current" ]; then
        current=$(grep -oE "${token}[ ]*:[ ]*[0-9]+\.[0-9]+\.[0-9]+" "$file")
    fi

    next=${current#*=}
    [ "$next" = "$current" ] && next=${next#*:}
    current_ver=${next// /}

    if [ -z "$current_ver" ]; then
        echo "ERROR: no version found for \"$token\" in $file"
        return 1
    fi

    sed "s/${current_ver}/${NEW_VERSION}/g" "$file" > "$file.tmp" && mv "$file.tmp" "$file"
    echo "Updated $file: $current_ver -> $NEW_VERSION"
}

# Download the new release tarball and compute its SHA256 first, so a failed
# download aborts before any file is modified. The Dockerfile pins this hash
# and verifies the download with `sha256sum -c`; a version bump without a
# matching hash fails the build.
sha256_of() {
    if command -v sha256sum >/dev/null 2>&1; then
        sha256sum "$1" | awk '{print $1}'
    else
        shasum -a 256 "$1" | awk '{print $1}'
    fi
}

TMP_TARBALL=$(mktemp)
trap 'rm -f "$TMP_TARBALL"' EXIT
if ! curl -fSL "https://github.com/rabbitmq/rabbitmq-server/releases/download/v${NEW_VERSION}/rabbitmq-server-generic-unix-${NEW_VERSION}.tar.xz" -o "$TMP_TARBALL"; then
    echo "ERROR: failed to download RabbitMQ ${NEW_VERSION} tarball. Aborting without changes."
    exit 1
fi
NEW_SHA256=$(sha256_of "$TMP_TARBALL")
if ! [[ "$NEW_SHA256" =~ ^[0-9a-f]{64}$ ]]; then
    echo "ERROR: could not compute SHA256 for RabbitMQ ${NEW_VERSION} tarball. Aborting without changes."
    exit 1
fi
echo "RabbitMQ ${NEW_VERSION} SHA256: ${NEW_SHA256}"

exit_code=0
update_file "Dockerfile" "RABBITMQ_VERSION" || exit_code=1
update_file ".github/workflows/deploy.yml" "IMAGE_TAG" || exit_code=1

if [ "$exit_code" -eq 0 ]; then
    sed -E "s/^(ARG RABBITMQ_SHA256=)[0-9a-f]{64}/\1${NEW_SHA256}/" "Dockerfile" > "Dockerfile.tmp" && mv "Dockerfile.tmp" "Dockerfile"
    if grep -q "RABBITMQ_SHA256=${NEW_SHA256}" "Dockerfile"; then
        echo "Updated Dockerfile: RABBITMQ_SHA256 -> ${NEW_SHA256}"
    else
        echo "ERROR: failed to update RABBITMQ_SHA256 in Dockerfile"
        exit_code=1
    fi
    # Keep the OCI image version label in sync with the pinned version.
    sed -E "s/(^[[:space:]]*version=\")[0-9]+\.[0-9]+\.[0-9]+(\")/\1${NEW_VERSION}\2/" "Dockerfile" > "Dockerfile.tmp" && mv "Dockerfile.tmp" "Dockerfile"
fi

[ "$exit_code" -eq 0 ] && echo "Done." || echo "Finished with errors."
exit "$exit_code"
