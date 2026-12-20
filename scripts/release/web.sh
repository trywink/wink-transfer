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
  files: ['index.mjs', 'index.d.mts', 'internal/wink.mjs', 'wink_transfer.wasm', 'THIRD_PARTY_NOTICES.md'],
}, null, 2) + '\n');
JS

export CARGO_TARGET_DIR="${CARGO_TARGET_DIR:-$root/target-web}"
export CARGO_PROFILE_RELEASE_OPT_LEVEL=s
export CARGO_PROFILE_RELEASE_LTO=fat
export CARGO_PROFILE_RELEASE_CODEGEN_UNITS=1
export CARGO_PROFILE_RELEASE_PANIC=abort
export CARGO_PROFILE_RELEASE_STRIP=symbols

cd "$root"
cargo build --locked --release --target wasm32-unknown-unknown -j 2
wasm="$CARGO_TARGET_DIR/wasm32-unknown-unknown/release/wink_transfer.wasm"
node bindings/wasm/smoke.mjs "$wasm"
mkdir -p "$stage/internal"
cp "$wasm" LICENSE bindings/wasm/index.mjs bindings/wasm/index.d.mts "$stage/"
cp bindings/wasm/internal/wink.mjs "$stage/internal/"
if [ -f THIRD_PARTY_NOTICES.md ]; then
    cp THIRD_PARTY_NOTICES.md "$stage/"
fi
cd "$stage"
cat > README.md <<'DOC'
# Wink Transfer

Use a dedicated module worker on HTTPS or localhost. Before calling the worker, save your file at the root of the origin private file system (OPFS) and close its writer.

## Vite

```js
import { loadWinkTransfer, Media } from '@trywink/transfer';
import wasmUrl from '@trywink/transfer/wink_transfer.wasm?url';

const transfer = await loadWinkTransfer(wasmUrl);
const packet = await transfer.compress(Media.png('capture.png'));
const restored = await transfer.restore(packet);
self.postMessage({packet: packet.name, image: restored.input});
```

Await one file operation at a time. Remove the generated files from OPFS after their last use.

## Static hosting

Extract the archive with `tar -xzf archive.tgz --strip-components=1 -C public/wink` after creating the destination directory. Serve the JavaScript modules and WASM binary together. Use the following imports in place of the Vite imports.

```js
import { loadWinkTransfer, Media } from '/wink/index.mjs';
const wasmUrl = '/wink/wink_transfer.wasm';
```
DOC
npm pack --ignore-scripts --offline --silent >/dev/null
mv -f "trywink-transfer-$version.tgz" "$out/wink-transfer-web-$version.tgz"
