# Creating JavaScript Packages

JavaScript specifics for each step of the [create-project](SKILL.md) workflow. Verify current stable releases, compatibility, and documented configuration of every tool named here instead of inventing APIs.

## 1. Define and Agree

An npm `E404` can indicate an unpublished name, but not that npm will accept it. Example: [scoped npm naming without changing the repository or command](https://github.com/dblock/oxlint-plugin-spellcheck/pull/15).

## 2. Scaffold

- npm with a committed `package-lock.json`, `node --test`, and ESM by default; use CommonJS when host compatibility requires it. Define exports, engines, and scripts, and separate runtime, peer, and development dependencies.
- Ignore `node_modules/`, `coverage/`, and generated package tarballs.
- Lint source, embedded JavaScript, and Markdown with ESLint, all in `npm run lint`:
  - `@eslint/markdown`, using separate Markdown-source and code-block processor invocations when needed.
  - `eslint-plugin-markdown-preferences` for Markdown style, with its `heading-casing` rule for title-case headings.
  - `eslint-plugin-markdown-preferences-paragraph` with `width: "nowrap"` for single-line paragraphs.
  - `eslint-plugin-prose-spellcheck`, configuring `prose-spellcheck/spellcheck` with reviewed `.spellcheck.txt` vocabulary and keeping `@cspell/dict-en_us` explicitly when supplying dictionaries.
  - `eslint-plugin-markdown-links` for missing local paths.
  - `eslint-plugin-markdown-links-unlinked`, so every Markdown page is reachable from `README.md`, adding other entry points that readers or agents open directly as `roots`.
- Follow the [ESLint documentation linting example](https://github.com/dblock/eslint-plugin-markdown-preferences-paragraph/pull/4).

## 4. Implement With Tests

- Native ESLint Markdown uses mdast and source positions, not ESTree `Program` and `range`. Reconcile synchronous rule creation with asynchronous preparation, such as loading dictionaries.
- Test the actual `npm pack --json` and `npm view --json` shapes across supported npm versions: npm 11 prints an array for `npm pack --json`, and npm 12 an object keyed by package name.
- Under `npx -c` wrappers, inherited `npm_config_call` and `npm_config_package` can break nested `npm exec`. Use a clean runtime `PATH` or remove only those variables; do not change project code to accommodate the wrapper.

## 7. Validate

Create the tarball with `npm pack`.

## 8. Release Automation

Configure releases with [npm-package-release](https://github.com/dblock/npm-package-release), following its README and detailed usage guide. Never publish a version manually.

Keep the checked-in version at an unpublished `0.1.0`. npm configures a trusted publisher only for an existing package, so a deprecated `0.0.0` placeholder reserves the name, and the release workflow publishes the first real version through npm Trusted Publishing.

In the PR:

- Install `npm-package-release` as an exact development dependency. Do not add a `release` npm script, which could publish by accident.
- Add `npr.config.js` exporting a `createReleaseWorkflow(services)` builder with the changelog class matching the project's format (`IntrideaChangelog` for `## 0.1.0 (Next)`), a validator that runs the packed-consumer check against the exact archive (`PACKAGE_ARCHIVE`), and `releaseReferences` for files that pin the released version, such as README install snippets or workflow and action version pins that callers reference by tag.
- Add `release.yml` calling `dblock/npm-package-release/.github/workflows/release.yml` at the tag matching the dependency, with `contents: write` and `id-token: write`. Upgrade the dependency and the tag together.
- Add a release test that runs the real workflow builder with npm-package-release's testing services, simulated publication and hosting, and a local Git remote, checking the dated changelog, tag, next development commit, version pins, and byte-identical archives.
- The release workflow uses its own npm version, so packed-consumer tests must accept every supported `npm pack --json` shape, and Package CI must include an entry on the npm version that `release.yml` passes.

Before the first real release, dry-run with `npr reserve --dry-run`, `npr trust --dry-run`, and `npr prepare` in an isolated clone with a local bare remote.

### Reserve and Trust

npm requires browser 2FA for publish, deprecate, and trust, which a non-interactive agent shell cannot complete. With authorization:

1. Have the user run `npm login` and then `npm exec --offline -- npr bootstrap` from the package checkout in their own terminal, previewing first with `--dry-run`. For a package that already exists on npm, use `npr trust` instead.
2. Check that `npm trust list` shows the actual owner and repository, `release.yml`, environment `release`, and direct publication, not stage-only.
3. Dispatch the first release promptly, once authorized: a new publisher must publish successfully within two days or it expires.
4. npm may still be processing the new placeholder when `npr bootstrap` deprecates it, leaving it without a deprecation notice. Deprecating `0.0.0` after the first release instead is optional and does not affect publication.

### After a Dispatch

A dispatch is not confirmation of publication. Verify:

- The workflow run.
- The explicit version on npm, with provenance.
- Matching SHA-1 and SHA-512 checksums for the registry tarball, the GitHub Release asset, and the retained artifacts.
- The tag on the release commit, the GitHub Release, and the next development commit.

A failed validation publishes nothing, so fix it in a PR and dispatch again. Inspect recovery artifacts before retrying an ambiguous run. Examples: [release automation](https://github.com/dblock/eslint-plugin-markdown-links-unlinked/pull/11) and [npm 12 pack output](https://github.com/dblock/eslint-plugin-markdown-links-unlinked/pull/12).

## 10. Logo

Generate or render artwork with a JavaScript script.

## 11. Benchmarks

Use [`tinybench`](https://github.com/tinylibs/tinybench) or a verified current alternative, run with `npm run bench`.
