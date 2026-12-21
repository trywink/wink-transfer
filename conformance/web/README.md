# Browser conformance

Run from the repository root with Node.js 22 or newer and the [web release archive](https://github.com/trywink/wink-transfer/releases). Use a fresh test directory. Each invocation launches a dedicated browser worker in a temporary profile with its own loopback origin. The profile allows WebKit to use OPFS. The harness reads inputs as streams and sends output in chunks of at most 4 MiB.

## Install on Linux CI

```sh
npm install --prefix conformance/web --no-save --ignore-scripts --no-audit --no-fund playwright-core@1.66.1
node conformance/web/node_modules/playwright-core/cli.js install --with-deps chromium firefox webkit
```

Install just the browser used by the job if preferred. For `BROWSER=chrome` or `BROWSER=msedge`, use the corresponding installed browser channel. The WebKit job tests the Playwright WebKit build. It does not launch Safari.

## Run

Set `WINK_WEB` to the extracted package directory containing `index.mjs`, `internal/wink.mjs` `internal/mediabunny.min.mjs` and `wink_transfer.wasm`. Set `ROOT` to the absolute directory containing `input/cases.tsv` and its fixture files. The following example uses a POSIX shell.

```sh
export WINK_WEB="$PWD/package"
export BROWSER=chromium
node conformance/web/run.mjs "$ROOT" encode "$BROWSER"
# Wait for every sender to finish and collect their packets under ROOT/packets.
node conformance/web/run.mjs "$ROOT" decode "$BROWSER"
```

Choose a distinct ID for each sender or receiver. Encode writes `packets/ID/CASE.wnkt`. Decode reads every sender, checks the restored media kind and track count, then writes `restored/ID/SENDER/CASE/main` and any separate `audio`. Compare those outputs to the original fixtures using the shared verifier.

Set `WINK_CONVERSIONS=1` during encoding to try the optional conversions on the generated WAV, JPEG and MOV fixtures. Video runs with and without audio. The log distinguishes restored files from unavailable encoders and unsupported inputs.
