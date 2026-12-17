#!/bin/sh
# Exercise the real coordinator with a local downloader fixture; no network.
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
fixture=$(mktemp -d)
trap 'rm -rf "$fixture"' EXIT HUP INT TERM
mkdir -p "$fixture/tools"
cat > "$fixture/tools/curl" <<'SH'
#!/bin/sh
while [ $# -gt 0 ]; do
    if [ "$1" = -o ]; then cp "$INSTALL_FIXTURE/one.sh" "$2"; exit 0; fi
    shift
done
exit 1
SH
cat > "$fixture/one.sh" <<'SH'
#!/bin/sh
set -eu
if [ "${FAIL_TOOL:-}" = "$HANZO_INSTALL_BIN" ]; then
    echo "$HANZO_INSTALL_BIN: simulated download failure" >&2
    exit 1
fi
if [ "${PASSED_PROVENANCE:-}" = "$HANZO_INSTALL_BIN" ]; then
    echo "$HANZO_INSTALL_BIN: provenance: hanzoai/gen/.github/workflows/release.yml built gen-darwin-arm64.tar.gz"
fi
if [ "${UNVERIFIED_TOOL:-}" = "$HANZO_INSTALL_BIN" ]; then
    echo "$HANZO_INSTALL_BIN: provenance not checked (fixture verifier too old)"
fi
if [ "${EXPECT_STRICT:-0}" = 1 ]; then
    [ "${HANZO_INSTALL_STRICT:-0}" = 1 ] || exit 1
fi
printf '%s' "${HANZO_INSTALL_VARIANT:-}" > "$INSTALL_FIXTURE/variant.$HANZO_INSTALL_BIN"
mkdir -p "$HANZO_INSTALL_PREFIX"
printf '#!/bin/sh\necho "%s 1.2.3"\n' "$HANZO_INSTALL_BIN" > "$HANZO_INSTALL_PREFIX/$HANZO_INSTALL_BIN"
chmod +x "$HANZO_INSTALL_PREFIX/$HANZO_INSTALL_BIN"
if [ -n "$HANZO_INSTALL_ALIAS" ]; then
    ln -sf "$HANZO_INSTALL_BIN" "$HANZO_INSTALL_PREFIX/$HANZO_INSTALL_ALIAS"
fi
printf '%s: %s is not on PATH — add it:\n  export PATH="%s:$PATH"\n' "$HANZO_INSTALL_BIN" "$HANZO_INSTALL_PREFIX" "$HANZO_INSTALL_PREFIX"
SH
chmod +x "$fixture/tools/curl"
export INSTALL_FIXTURE="$fixture"
PATH="$fixture/tools:$PATH"
export PATH

for shell in sh bash; do
    for invalid in --strcit --dir; do
        if "$shell" "$root/public/install.sh" "$invalid" > "$fixture/invalid.log" 2>&1; then exit 1; fi
        grep -q 'see --help' "$fixture/invalid.log"
    done
    if "$shell" "$root/public/install.sh" --dir "$fixture/mixed" hanzo hanzo-bot > "$fixture/mixed.log" 2>&1; then exit 1; fi
    grep -q 'source is public' "$fixture/mixed.log"
    [ ! -e "$fixture/mixed/hanzo" ]
    PASSED_PROVENANCE=gen "$shell" "$root/public/install.sh" --dir "$fixture/all" > "$fixture/all.log" 2>&1
    grep -q 'Installed and available.*hanzo hanzod hanzozt hanzo-gen hanzo-mcp hanzo-cloud$' "$fixture/all.log"
    if grep -q 'dev' "$fixture/all.log"; then exit 1; fi
    "$fixture/all/dev" --version | grep -q 'dev 1.2.3'
    [ ! -e "$fixture/all/hanzo-dev" ]
    if grep -q 'same build' "$fixture/all.log"; then exit 1; fi
    if grep -q 'provenance:' "$fixture/all.log"; then exit 1; fi
    [ ! -e "$fixture/all/hanzo-engine" ]
    "$fixture/all/hanzod" --version | grep -q 'hanzod 1.2.3'
    "$fixture/all/hanzo-node" --version | grep -q 'hanzod 1.2.3'
    "$fixture/all/hanzozt" --version | grep -q 'zt 1.2.3'
    "$fixture/all/hanzo-zt" --version | grep -q 'zt 1.2.3'
    "$fixture/all/hanzo-cloud" --version | grep -q 'hanzo-cloud 1.2.3'
    "$fixture/all/cloud" --version | grep -q 'hanzo-cloud 1.2.3'
    "$shell" "$root/public/install.sh" --dir "$fixture/installed" hanzo dev gen > "$fixture/success.log" 2>&1
    grep -q 'ready' "$fixture/success.log"
    [ "$(grep -c 'export PATH=' "$fixture/success.log")" -eq 1 ]
    grep -q 'Installed and available.*hanzo hanzo-gen hanzo-mcp$' "$fixture/success.log"
    "$fixture/installed/hanzo-mcp" --version | grep -q 'hanzo-mcp 1.2.3'
    "$fixture/installed/dev" --version | grep -q 'dev 1.2.3'
    [ ! -e "$fixture/installed/hanzo-dev" ]
    "$fixture/installed/hanzo-gen" --version | grep -q 'gen 1.2.3'

    UNVERIFIED_TOOL=gen "$shell" "$root/public/install.sh" --dir "$fixture/warning" hanzo-gen > "$fixture/warning.log" 2>&1
    grep -q 'installed; provenance unverified' "$fixture/warning.log"
    if grep -q '✓ hanzo-gen' "$fixture/warning.log"; then exit 1; fi
    EXPECT_STRICT=1 "$shell" "$root/public/install.sh" --strict --dir "$fixture/strict" hanzo > "$fixture/strict.log" 2>&1
    "$fixture/strict/dev" --version | grep -q 'dev 1.2.3'
    if "$shell" "$root/public/install.sh" --dir "$fixture/hidden" hanzo-dev > "$fixture/hidden.log" 2>&1; then exit 1; fi
    grep -q 'no such tool' "$fixture/hidden.log"
    if FAIL_TOOL=dev "$shell" "$root/public/install.sh" --dir "$fixture/engine" hanzo > "$fixture/engine.log" 2>&1; then exit 1; fi
    grep -q 'did not install' "$fixture/engine.log"
    grep -q '✗ dev' "$fixture/engine.log"

    if FAIL_TOOL=gen "$shell" "$root/public/install.sh" --dir "$fixture/partial" hanzo dev gen > "$fixture/partial.log" 2>&1; then
        echo "$shell: a partial install incorrectly returned success" >&2
        exit 1
    fi
    grep -q 'simulated download failure' "$fixture/partial.log"
    grep -q 'Installed and available.*hanzo hanzo-mcp$' "$fixture/partial.log"
    grep -q 'tools listed as installed above still work' "$fixture/partial.log"
    grep -q 'incomplete' "$fixture/partial.log"
    if grep -q 'ready' "$fixture/partial.log"; then exit 1; fi
    [ "$(grep -c 'export PATH=' "$fixture/partial.log")" -eq 1 ]
    "$fixture/partial/dev" --version | grep -q 'dev 1.2.3'

    # engine: opt-in, and the build follows the machine.
    mkdir -p "$fixture/gpu" "$fixture/nogpu"
    printf '#!/bin/sh\ncase "$1" in -m) echo aarch64;; *) echo Linux;; esac\n' > "$fixture/gpu/uname"
    printf '#!/bin/sh\necho "$FAKE_CAP"\n' > "$fixture/gpu/nvidia-smi"
    cp "$fixture/gpu/uname" "$fixture/nogpu/uname"
    chmod +x "$fixture/gpu/uname" "$fixture/gpu/nvidia-smi" "$fixture/nogpu/uname"
    FAKE_CAP=12.0 PATH="$fixture/gpu:$PATH" "$shell" "$root/public/install.sh" --dir "$fixture/e120" engine > "$fixture/e120.log" 2>&1
    [ "$(cat "$fixture/variant.hanzo-engine")" = cuda-sm120 ]
    FAKE_CAP=12.1 PATH="$fixture/gpu:$PATH" "$shell" "$root/public/install.sh" --dir "$fixture/e121" hanzo-engine > "$fixture/e121.log" 2>&1
    [ "$(cat "$fixture/variant.hanzo-engine")" = cuda-sm121 ]
    FAKE_CAP=8.9 PATH="$fixture/gpu:$PATH" "$shell" "$root/public/install.sh" --dir "$fixture/e89" engine > "$fixture/e89.log" 2>&1
    [ -z "$(cat "$fixture/variant.hanzo-engine")" ]
    grep -q 'no CUDA build is published for sm_89' "$fixture/e89.log"
    PATH="$fixture/nogpu:$PATH" "$shell" "$root/public/install.sh" --dir "$fixture/ecpu" engine > "$fixture/ecpu.log" 2>&1
    [ -z "$(cat "$fixture/variant.hanzo-engine")" ]
    HANZO_ENGINE_VARIANT=cpu FAKE_CAP=12.0 PATH="$fixture/gpu:$PATH" "$shell" "$root/public/install.sh" --dir "$fixture/eforce" engine > "$fixture/eforce.log" 2>&1
    [ -z "$(cat "$fixture/variant.hanzo-engine")" ]
    "$fixture/ecpu/hanzo-engine" --version | grep -q 'hanzo-engine 1.2.3'
    echo "$shell: full and partial installation output passed"
done
