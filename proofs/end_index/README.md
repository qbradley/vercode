# Source-linked proof of `end_index`

This fixture proves the actual `end_index` body from `vercode/src/lib.rs`.
`generate.py` copies that function and `InvalidEncoding` verbatim into a
dependency-free Rust file. It records source and fixture hashes. `verify.py`
regenerates the fixture on every run, rejects tainted verification, and checks
that neither source nor fixture changed during the proof.

The production Rust and Cargo dependencies are unchanged.

## Contract and scope

For every triple of 64-bit `usize` inputs and every valid caller memory:

- Return `Ok(start + len)` exactly when the mathematical sum is at most
  `buf_len`. This also requires that the sum fits in `usize`.
- Otherwise return `Err(InvalidEncoding)`.
- Terminate normally, without a panic, undefined behavior, or changes to caller
  memory.

`Spec.lean` states this contract independently of the implementation's control
flow. `Proof.lean` proves Anneal's generated `Expected.claim`. The target is
`x86_64-unknown-linux-gnu`, edition 2024, with panic unwinding and overflow checks
disabled. The explicit `checked_add` must still reject overflow.

This is a selected-function proof, not a proof of vercode or the error type's
derived trait methods. Anneal is Stage 0 alpha software. Its compiler capture,
experimental Profile v2 semantics, Lean foundation, and build environment remain
trusted. The result does not establish source-to-deployed-binary correspondence.

## Required Anneal patch

Upstream `cargo-anneal 0.2.0-alpha.17` rejects `Option::ok_or` during capture.
`anneal-option-ok-or.patch` adds explicit capture, concrete semantics, and
symbolic-execution support. It admits integer payloads and drop-free fieldless
struct errors. Both outcomes and invalid operands have focused model tests.
There are no assumed calls or proof bypasses.

The patch applies to Anneal commit
`463c29e117dba5b3771164a3e0d2640035c7384c`
(`anneal-v0.2.0-alpha.17`). It is a local trusted-model extension, not an upstream
release or an independent Rust-to-Lean correspondence proof.

## Build the proof tools

Use x86-64 Linux with glibc, a C linker, Cargo, Python 3, and enough disk space for
Anneal's pinned toolchain (about 904 MB compressed). Install the official CLI and
run `cargo anneal setup` with a dedicated `XDG_CACHE_HOME`. Keep tooling and
compiled Lean caches outside this checkout.

```sh
cargo install --locked --root /path/to/anneal-cli --jobs 2 cargo-anneal@0.2.0-alpha.17
XDG_CACHE_HOME=/path/to/anneal-cache /path/to/anneal-cli/bin/cargo-anneal setup </dev/null
```

Set `V` to this checkout, `T` to the toolchain directory printed by `setup`,
`A` to a new Anneal checkout, and `B` to a new build directory outside both
checkouts. All four paths must be absolute.

```sh
git clone --depth 1 --branch anneal-v0.2.0-alpha.17 https://github.com/google/anneal.git "$A"
test "$(git -C "$A" rev-parse HEAD)" = 463c29e117dba5b3771164a3e0d2640035c7384c
git -C "$A" apply --check "$V/proofs/end_index/anneal-option-ok-or.patch"
git -C "$A" apply "$V/proofs/end_index/anneal-option-ok-or.patch"
mkdir -p "$B/cargo" "$B/scratch"
(
  cd "$A"
  export CARGO_HOME="$B/cargo" CARGO_TARGET_DIR="$B/target" TMPDIR="$B/scratch"
  export RUSTC="$T/rust/bin/rustc" LD_LIBRARY_PATH="$T/rust/lib"
  unset RUSTC_BOOTSTRAP
  "$T/rust/bin/cargo" fetch --locked
  "$T/rust/bin/cargo" rustc --offline --locked -j2 \
    -p anneal-rustc-capture --bin anneal-rustc-capture -- \
    -Clink-arg=-Wl,-rpath,"$T/rust/lib" \
    -Clink-arg=-Wl,-rpath,"$T/rust/lib/rustlib/x86_64-unknown-linux-gnu/lib"
  "$T/rust/bin/cargo" build --offline --locked -j2 \
    -p cargo-anneal --no-default-features
)
```

## Verify

```sh
PATH="$B/target/debug:$PATH" TMPDIR="$B/scratch" XDG_CACHE_HOME="$B/cli-cache" \
python3 -B "$V/proofs/end_index/verify.py" \
  --capture "$B/target/debug/anneal-rustc-capture" \
  --sysroot "$T/rust" --lean "$T/lean/bin/lean" \
  --olean-cache-dir "$B/olean-cache"
```

Success requires exit zero and `selected_unit_verified` with no taint.
The receipt is `target/anneal/end_index/receipt.json`; captured MIR and replay
evidence are in `target/anneal/end_index_artifacts`. A successful run replays
4,464 declarations, with no `sorry` and only the foundation axiom `propext`.
Generated files and tool outputs are not checked in.

Run the source-link and runner regressions separately:

```sh
python3 -B -m unittest discover -s proofs/end_index -p 'test_*.py'
```

## Negative control

An isolated fixture changing only `if end > buf_len` to `if end >= buf_len`
fails the unchanged proof. This is not a timeout or an unsupported operation.
`Mutation.lean` independently proves that the mutant returns `Err` for
`(start, len, buf_len) = (1, 1, 2)`, contradicting the required `Ok(2)`.
It is not part of the production verification request.

To repeat the control, copy `Spec.lean`, `Proof.lean`, and `request.json` into a
fresh directory with the same `proofs/end_index` and `target/anneal/end_index`
layout. Generate its Rust file with `generate.py --output`, change that one
comparison only in the generated file, and run the patched verifier directly
with `--export-lean-lib`. Require `proof_failed`, then run the pinned Lean
compiler on `Mutation.lean` with `LEAN_PATH` set to the failed run's
`artifacts/lean-lib`. This last check establishes a semantic counterexample,
not merely a proof that no longer matches the captured syntax.
