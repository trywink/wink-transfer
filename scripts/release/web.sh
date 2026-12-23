#!/bin/sh
set -eu

if [ "$#" -ne 2 ] || [ -z "$1" ]; then
    echo "Usage: $0 OUT_DIR VERSION" >&2
    exit 2
fi
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
mkdir -p "$1"
out=$(CDPATH= cd -- "$1" && pwd)
version=${2#v}
stage=$(mktemp -d "$out/.web-XXXXXXXX")
trap 'rm -rf "$stage"' EXIT

cd "$stage"
node --input-type=module - "$version" <<'JS'
import {writeFileSync} from 'node:fs';
const version = process.argv[2];
if (!/^(?:0|[1-9]\d*)(?:\.(?:0|[1-9]\d*)){2}(?:-[a-zA-Z0-9-]+(?:\.[a-zA-Z0-9-]+)*)?$/.test(version) ||
    version.split(/-(.*)/)[1]?.split('.').some(id => /^0\d+$/.test(id))) {
  throw Error('Expected an npm version such as 0.1.0 or 0.1.0-rc.1');
}
writeFileSync('package.json', JSON.stringify({
  name: '@trywink/transfer',
  version,
  description: 'Compress and restore media files in browser workers with Wink Transfer.',
  license: 'MIT',
  repository: {type: 'git', url: 'git+https://github.com/trywink/wink-transfer.git'},
  type: 'module',
  types: './index.d.mts',
  exports: {
    '.': {types: './index.d.mts', import: './index.mjs'},
    './wink_transfer.wasm': './wink_transfer.wasm',
  },
  files: ['index.mjs', 'index.d.mts', 'internal/wink.mjs', 'wink_transfer.wasm',
          'internal/mediabunny.min.mjs', 'internal/mediabunny.LICENSE', 'internal/mediabunny.SOURCE.md',
          'example.html', 'example.worker.mjs', 'THIRD_PARTY_NOTICES.md'],
}, null, 2) + '\n');
JS

export CARGO_TARGET_DIR="${CARGO_TARGET_DIR:-$root/target-web}"
export CARGO_PROFILE_RELEASE_OPT_LEVEL=s
export CARGO_PROFILE_RELEASE_LTO=fat
export CARGO_PROFILE_RELEASE_CODEGEN_UNITS=1
export CARGO_PROFILE_RELEASE_PANIC=abort
export CARGO_PROFILE_RELEASE_STRIP=symbols

cd "$root"
# Apple ar discards WebAssembly objects. Use LLVM for the bundled zlib.
if [ -z "${AR_wasm32_unknown_unknown:-}" ]; then
    if command -v llvm-ar >/dev/null 2>&1; then
        AR_wasm32_unknown_unknown=$(command -v llvm-ar)
    elif command -v brew >/dev/null 2>&1 && [ -x "$(brew --prefix llvm)/bin/llvm-ar" ]; then
        AR_wasm32_unknown_unknown="$(brew --prefix llvm)/bin/llvm-ar"
    else
        echo "Install LLVM with llvm-ar before building the web archive." >&2
        exit 1
    fi
    export AR_wasm32_unknown_unknown
    clang_path="$(dirname "$AR_wasm32_unknown_unknown")/clang"
    if [ -x "$clang_path" ] && [ -z "${CC_wasm32_unknown_unknown:-}" ]; then
        export CC_wasm32_unknown_unknown="$clang_path"
    fi
fi
cargo build --locked --release --target wasm32-unknown-unknown -j 2
wasm="$CARGO_TARGET_DIR/wasm32-unknown-unknown/release/wink_transfer.wasm"
node bindings/wasm/smoke.mjs "$wasm"
mkdir -p "$stage/internal"
cp "$wasm" LICENSE bindings/wasm/index.mjs bindings/wasm/index.d.mts "$stage/"
cp bindings/wasm/internal/wink.mjs "$stage/internal/"
# Separate, unmodified container adapter. Verify the archive before reading any member.
source_url=https://registry.npmjs.org/mediabunny/-/mediabunny-1.66.8.tgz
digest=250b5175d647f969745d4eab351d39a3a0bd2039eac1c0444ebe87e4d301b2c2
archive="$stage/mediabunny.tgz"
if [ -n "${WINK_MEDIABUNNY_TGZ:-}" ]; then
    cp "$WINK_MEDIABUNNY_TGZ" "$archive"
else
    curl -fsSL --proto '=https' --retry 3 --speed-limit 10000 --speed-time 15 "$source_url" -o "$archive"
fi
node --input-type=module - "$archive" "$digest" <<'JS'
import {readFileSync} from 'node:fs';
import {createHash} from 'node:crypto';
const [, , path, digest] = process.argv;
if (createHash('sha256').update(readFileSync(path)).digest('hex') !== digest)
    throw Error('Mediabunny archive checksum mismatch');
JS
tar -xOf "$archive" package/dist/bundles/mediabunny.min.mjs > "$stage/internal/mediabunny.min.mjs"
tar -xOf "$archive" package/LICENSE > "$stage/internal/mediabunny.LICENSE"
cat > "$stage/internal/mediabunny.SOURCE.md" <<DOC
# Mediabunny 1.66.8

Copyright (c) 2026-present, Vanilagy and contributors.

The unmodified mediabunny.min.mjs module is distributed under the
[Mozilla Public License 2.0](mediabunny.LICENSE). The corresponding TypeScript
source is in package/src in the [upstream archive]($source_url).

Archive SHA-256 $digest
DOC
if [ -f THIRD_PARTY_NOTICES.md ]; then
    cp THIRD_PARTY_NOTICES.md "$stage/"
fi
cp bindings/wasm/example.html bindings/wasm/example.worker.mjs bindings/wasm/README.md "$stage/"
cd "$stage"
npm pack --ignore-scripts --offline --silent >/dev/null
mv -f "trywink-transfer-$version.tgz" "$out/wink-transfer-web-$version.tgz"
