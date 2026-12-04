# Creating Rust Crates

Rust specifics for each step of the [create-project](SKILL.md) workflow. Verify current stable releases of every tool named here before using it. The model is [fue-rs](https://github.com/dblock/fue-rs).

## 2. Scaffold

- Cargo with edition 2024, a library in `src/lib.rs` with a thin `src/main.rs` for binaries, unit tests beside the code, CLI tests in `tests/`, and an explicit `include` list in `Cargo.toml`.
- Set `rust-version` to the oldest Rust that the runtime dependencies support, and do not use newer language features in `src`, such as let-chains before 1.88.
- Pin development to the current stable release in `rust-toolchain.toml` with the `clippy`, `rustfmt`, and `llvm-tools-preview` components; the last lets `cargo llvm-cov` run without an interactive install prompt.
- Lint with `cargo fmt --check`, `cargo clippy --all-targets -- -D warnings`, [rumdl](https://github.com/rvben/rumdl) for Markdown, and [dylint-spellcheck](https://github.com/dblock/dylint-spellcheck) for spelling in code and Markdown with reviewed `.spellcheck.txt` vocabulary.
- In rumdl, enable `MD063` with `style = "title_case"`, listing lowercase project names in `ignore-words`, and disable `MD013` for single-line paragraphs.
- With clap, pass `about` and `help` as explicit strings, including `#[value(help = "...")]` on value enums, because clap strips the trailing period from doc comments.
- For a command-line tool, add a release profile with `lto = true`, `codegen-units = 1`, and `strip = true`.
- Ignore `target/` and coverage output such as `lcov.info`, and commit `Cargo.lock`.

## 4. Implement With Tests

- HTTP clients: reqwest without default features, enabling only what is needed, such as `rustls` and `json`, with tokio. Test HTTP behavior with wiremock.
- GraphQL APIs: graphql_client typed queries against a vendored schema, with its source commit and license recorded beside it. graphql_client ignores `@include` and `@skip`, so split conditional selections into separate queries, and guard new non-null fields that older recorded responses lack.
- Test the CLI with assert_cmd subprocess tests.
- Measure coverage with `cargo llvm-cov`, adding `< /dev/null` in non-interactive shells.
- When performance matters, add criterion benchmarks against realistic mocked latency, and report measured before-and-after numbers in the PR.

## 6. Configure CI

- Cache with `Swatinem/rust-cache`.
- Test: one job whose `matrix.entry` combines `rust` and `command`. Development dependencies may need newer Rust than the floor, so the `rust-version` floor runs `cargo build --locked` on Linux, and the current release runs `cargo test` on Linux, macOS, and Windows.
- Add a Coverage job that sends `cargo llvm-cov --lcov` output to Coveralls and, when benchmarks exist, a Benchmarks job running `cargo bench --locked --benches -- --test`.
- Lint: Rust (fmt and clippy), Markdown (the `rvben/rumdl` action), and Spelling (Dylint) jobs.
- Package: `cargo package --locked` and a clean `cargo install` of the packaged crate.

## 7. Validate

Package the crate with `cargo package --locked`, and install it with `cargo install --path` from the unpacked `target/package` directory into a temporary root.

## 8. Release Automation

Configure releases with [rust-crate-release](https://github.com/dblock/rust-crate-release): add `release.yml` calling its reusable workflow with the matching `tool-ref`.

- Crates.io Trusted Publishing works only for a crate that already exists. Plan a manual first `cargo publish` of `0.1.0` by the user, then configure the trusted publisher with the trusted-publishers skill, and release `0.1.1` and later through the workflow.
- rust-crate-release rejects release notes that contain only the changelog placeholder, so the `0.1.1` section needs a real entry, such as the prebuilt binaries it is the first to ship.

### Prebuilt Binaries

For command-line crates, add a reusable `binaries.yml` that Package calls on every PR and push without uploading, and that Release calls with the new tag to upload.

- Build each target natively on its own GitHub-hosted runner, verifying current runner labels: `aarch64-apple-darwin` on `macos-15`, `x86_64-apple-darwin` on `macos-15-intel`, `aarch64-unknown-linux-musl` on `ubuntu-24.04-arm`, `x86_64-unknown-linux-musl` on `ubuntu-24.04`, and `x86_64-pc-windows-msvc` on `windows-2025`.
- Check that each binary's `--version` matches the crate version, and that musl binaries are statically linked: `file` reports `statically linked` or `static-pie linked`.
- Publish `<name>-<version>-<target>.tar.gz` (`.zip` on Windows) containing README, CHANGELOG, and LICENSE, with a `.sha256` file for each archive.

### Homebrew

Publish a formula to the shared [dblock/homebrew-tap](https://github.com/dblock/homebrew-tap), generated from the release's `.sha256` files by its updater and scheduled update workflow, so users run `brew install dblock/tap/<name>`. `brew tap` clones a local tap directory, so the update workflow commits generated formulae before auditing, installing, and testing them, and pushes only after those pass. Document Homebrew, the release downloads, and `cargo install <crate>` in README's Installation.

## 10. Logo

Generate the logo from `examples/logo.rs` with `cargo run --example logo`. Mark that example `test = true` with a test that compares its output with the committed asset, and add `<asset> text eol=lf` to `.gitattributes` so the comparison passes on Windows.

## 11. Benchmarks

Use [criterion](https://github.com/bheisler/criterion.rs), run with `cargo bench`, with the `--test` invocation above as the quick CI profile.
