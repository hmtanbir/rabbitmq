#!/bin/bash
# Tests for .verify-version.sh
# Uses a local HTTP server + overrideable URL base so no network is required.
set -uo pipefail

cd "$(dirname "$0")"
ROOT="$(pwd)"
GUARD="./.verify-version.sh"
FIXTURES=$(mktemp -d)
trap 'rm -rf "$FIXTURES"' EXIT

pass=0
fail=0
assert() {
    local name="$1" expected_rc="$2" actual_rc="$3"
    if [ "$expected_rc" -eq "$actual_rc" ]; then
        echo "PASS: $name (exit $actual_rc)"
        pass=$((pass + 1))
    else
        echo "FAIL: $name (expected exit $expected_rc, got $actual_rc)"
        fail=$((fail + 1))
    fi
}

# Provide a stub `curl` and `sha256sum` via PATH so the guard reads fixtures
# deterministically without touching the network.
STUB="$FIXTURES/bin"
mkdir -p "$STUB"
cat > "$STUB/curl" <<'EOS'
#!/bin/bash
# Last arg is the output file (-o). Write the fixture payload there.
out=""
prev=""
for arg in "$@"; do
    [ "$prev" = "-o" ] && out="$arg"
    prev="$arg"
done
cp "${FIXTURE_PAYLOAD}" "$out"
EOS
chmod +x "$STUB/curl"

make_dockerfile() {
    local version="$1" hash="$2" dir="$3"
    mkdir -p "$dir"
    printf 'ARG RABBITMQ_VERSION=%s\nARG RABBITMQ_SHA256=%s\n' "$version" "$hash" > "$dir/Dockerfile"
}

# Fixture payload and its real hash.
printf 'fake-tarball-payload-for-guard-test' > "$FIXTURES/payload"
PAYLOAD_HASH=$(shasum -a 256 "$FIXTURES/payload" | awk '{print $1}')
export FIXTURE_PAYLOAD="$FIXTURES/payload"

run_guard() {
    local dir="$1"
    # Override sha256sum with one that hashes via shasum for portability.
    cat > "$STUB/sha256sum" <<'EOS'
#!/bin/bash
f="${!#}"
shasum -a 256 "$f"
EOS
    chmod +x "$STUB/sha256sum"
    PATH="$STUB:$PATH" bash "$ROOT/.verify-version.sh" "$dir/Dockerfile" >/dev/null 2>&1
}

# Case 1: correct version+hash pair -> guard passes (exit 0)
D1="$FIXTURES/correct"
make_dockerfile "4.4.2" "$PAYLOAD_HASH" "$D1"
run_guard "$D1"
assert "matching version and hash accepted" 0 $?

# Case 2: mismatched pair (the real bug) -> guard fails (exit 1)
D2="$FIXTURES/mismatch"
make_dockerfile "4.4.2" "0000000000000000000000000000000000000000000000000000000000000000" "$D2"
run_guard "$D2"
assert "mismatched version and hash rejected" 1 $?

echo "----"
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
