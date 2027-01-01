# Faster CI Playbook

This playbook is for the [improve-ci](SKILL.md) skill. It lists changes that made CI faster in other projects, and when each one does not work. The goal is to shorten how long a pull request waits. Total runner minutes come second.

## How to Use It

- Find the critical path first. It is the chain of jobs that finishes last. A change anywhere else does not shorten the wait.
- Separate queue time from run time. Compare each job's created time, start time and end time.
- Take the median of several runs. One source saw runners differ by up to 1.6x ([`weblens #265`](https://github.com/ethanrous/weblens/pull/265)).
- Compare warm runs with warm runs. The first run after a cache key changes is cold.
- Do not drop tests, platforms or runtime versions. Do not weaken required checks. Do not move to paid runners.
- Follow the bars in the skill's Limits section. A change that adds a gem, library, or test runner must cut the wait by at least 40%. Those entries say **Adds a dependency**. A sweep never adds infrastructure; see [Tools That Need Infrastructure](#tools-that-need-infrastructure).
- The examples use version tags to stay short. Pin actions the way the repository already does, at their current release. When it has a `.github/workflows/actions.lock`, name actions by exact version tag and run `gh actions-lock` after adding or changing a `uses:` or adding a workflow, as described under Lock GitHub Actions in [update-dependencies](../update-dependencies/SKILL.md).

Evidence labels:

- **Measured (CI)**: the source gives before and after times from CI.
- **Measured (local)**: the source gives before and after times from a developer machine only.
- **Unproven**: no before and after time was found. The change may still be worth trying.

Most numbers are one project's own report, often from one or two runs. Treat them as a sign that the change can work, not as a forecast.

Limits checked in official docs on 2026-12-25:

- Standard runners have 4 CPUs and 16 GB in public repositories, and 2 CPUs and 8 GB in private ones. This holds for x64 and arm64 Linux. macOS arm64 has 3 CPUs and 7 GB. [Runner reference](https://docs.github.com/en/actions/reference/runners/github-hosted-runners).
- The Free plan runs 20 jobs at once, and 5 on macOS. [Limits](https://docs.github.com/en/actions/reference/limits).
- The default cache limit is 10 GB per repository. Entries unused for 7 days are removed. [Caching reference](https://docs.github.com/en/actions/reference/workflows-and-actions/dependency-caching).

## 1. Let the Default Branch Fill the Caches

**Symptom.** The first run of each pull request logs a cache miss, and the second run hits. The workflow runs only on `pull_request`, or runs on the default branch are often cancelled. The repository's cache list is full of `refs/pull/...` entries and is close to 10 GB.

**Change.** Run the same jobs on pushes to the default branch. Save caches only there. Let pull requests restore only.

```yaml
- uses: Swatinem/rust-cache@v2
  with:
    save-if: ${{ github.ref == 'refs/heads/main' }}
```

For other tools, use `actions/cache/restore` in every run and `actions/cache/save` only on the default branch. `gradle/actions/setup-gradle` already behaves this way by default.

**When it does not work.** Pull requests that change the lockfile still start from an older cache. A long pull request that changes many dependencies loses its own warm cache. A repository with rare merges may lose the cache after 7 days. It does nothing if the cache was already warm: [`respondedorbot #565`](https://github.com/astrovm/respondedorbot/pull/565) had coverage at 157 to 179 s before, and 153 and 164 s after.

**Evidence.** Measured (CI), but both projects made other changes too.

- [`exam-env #152`](https://github.com/freeCodeCamp/exam-env/pull/152): pull request builds went from "7.4-7.9 min" to "about 3.6 min" warm. It also turned off debug info and skipped tools it did not need.
- [`db-pro #670`](https://github.com/2tsoftwareapp/db-pro/pull/670): Rust checks went from 24m02s to 10m08s with an empty cache, then 5m04s warm. CI had never run on main, and the cache saved the wrong directory. It also moved a release build off pull requests.
- [Caching reference](https://docs.github.com/en/actions/reference/workflows-and-actions/dependency-caching): a pull request can read caches from its own branch, the base branch and the default branch. Other pull requests cannot read its caches.

**Ecosystems.** All.

## 2. Fix a Cache That Hits but Does Not Help

**Symptom.** The log says the cache was restored, but the next step still compiles, installs or checks everything. The step takes as long as a cold one. Restoring a very large cache can also take longer than it saves.

**Change.** Find out why the restored files are not used. Common causes:

- Two jobs share a key but build different things. Give each job its own key.
- The key matches fully but the content is old or partial. Entries cannot be overwritten, so a full match never saves again. Add a version to the key and raise it.
- The key has no `restore-keys`, so any lockfile change starts from nothing.
- The saved path is not where the tool writes.
- The save and restore steps list different paths. The path list is part of the cache's identity, so they never match.
- A cancelled or failed run saved a partial cache. Be careful with `cache-on-failure: true`.

**When it does not work.** The cache may be correct and simply too small a part of the job. Compare the restore time with the time saved. Remove caches that lose.

**Evidence.** Measured (CI).

- [`query #61`](https://github.com/joshblack/query/pull/61): `turbo run build test` went from 5m14s to 3m22s. The Rust cache had been shared with a different job. It also set `opt-level = 1`.
- [`hearth #27`](https://github.com/TheGeeKing/hearth/pull/27): a cancelled run saved a half-built cache under the final key. Later runs took "about 4 min, against 55 s before". The time after the fix is not stated.
- [`yeti-web #2060`](https://github.com/yeti-switch/yeti-web/pull/2060): describes the path mismatch between save and restore. The time after is not stated.
- [`rust-cache #408`](https://github.com/Swatinem/rust-cache/issues/408), open when read: since v2.9.3 a partial match can remove old artifacts. A one-dependency change rebuilt 454 crates, and a job took 50 min instead of 19 to 21. Check the state of this issue before blaming a workflow.

**Ecosystems.** All. Most common in Rust and monorepos.

## 3. Cache Package Downloads With the Setup Action

**Symptom.** `bundle install`, `npm ci` or `dotnet restore` downloads everything on every run. The workflow has no cache input, or it has a hand-written cache of `vendor/bundle` or `node_modules`.

**Change.** Use the cache that the setup action provides.

```yaml
- uses: ruby/setup-ruby@v1
  with:
    bundler-cache: true
```

- Ruby: `bundler-cache: true`. Its documentation discourages caching gems by hand. Remove the separate `bundle install` step.
- Node: `cache: npm`, `yarn` or `pnpm` in `actions/setup-node`. npm is cached automatically when `package.json` names npm as its package manager.
- .NET: `cache: true` in `actions/setup-dotnet`. It needs a `packages.lock.json` file and fails without one. Then run `dotnet restore --locked-mode`.

**When it does not work.** Small dependency sets install as fast as the cache restores. `setup-node` caches downloads, not `node_modules`, so install scripts still run. NuGet advises against committing lock files for shared library projects. SDK version changes can also break locked mode, so pin the SDK in `global.json`.

**Evidence.** Unproven. No pull request with clean times for this change alone was found. Behavior is from the [setup-ruby](https://github.com/ruby/setup-ruby), [setup-node](https://github.com/actions/setup-node) and [setup-dotnet](https://github.com/actions/setup-dotnet) READMEs and the [NuGet lock file documentation](https://learn.microsoft.com/en-us/nuget/consume-packages/package-references-in-project-files).

**Ecosystems.** Ruby, JavaScript, TypeScript, .NET.

## 4. Make Rust Test Builds Cheaper

**Symptom.** `cargo test` spends most of its time on `Compiling` lines. The cache is over 1 GB. Or the build is short, but heavy tests run slowly in an unoptimized build.

**Change.** Try these one at a time.

1. Cache dependencies with `Swatinem/rust-cache`. It leaves out the workspace's own crates and turns off incremental builds.
2. Turn off debug info in CI. Use `line-tables-only` to keep line numbers in backtraces.
3. If tests are heavy on the CPU, optimize dependencies only.

```yaml
env:
  CARGO_PROFILE_DEV_DEBUG: line-tables-only
```

```toml
[profile.dev.package."*"]
opt-level = 3
```

**When it does not work.** Optimized dependencies make cold builds slower, so they need a warm cache. Optimizing the workspace's own crates makes every rebuild slower: in [`playmat #614`](https://github.com/arcanite24/playmat/pull/614) a rebuild went from 30 s to 58 s, though the tests became much faster. Turning off incremental builds is wrong for tools that rebuild many times in one job: in [`olaf-rs #20`](https://github.com/CasHil/olaf-rs/pull/20) a mutation test rebuild went from 18 s to 3.3 s with it on, measured locally. A faster linker may not help: [Depot](https://depot.dev/blog/guide-to-faster-rust-builds-in-ci) found mold 0.7% slower on Zed.

**Evidence.** Measured (CI).

- [`einrad-server #611`](https://github.com/Snapstromegon/einrad-server/pull/611): the job went from 1097–1713 s to 596 and 727 s warm. The cache went from 1.75 GiB to 852 MiB. A cold run took 1078 s.
- [`project_cad #1259`](https://github.com/larissa-3d/project_cad/pull/1259): turning off debug info cut the build from 8m44s to 4m17s warm. The first cold run was slower.
- [`tern #1349`](https://github.com/terndotdev/tern/pull/1349), Windows: `rust-lld` and no debug info cut client test builds from 216 s to 146 s, the mean of two builds.

**Our results.** Measured (CI), with little gain. On [`Azure/double #888`](https://github.com/Azure/double/pull/888), `opt-level = 3` for one slow dependency took one test program from 54 s to 37 s, but another stayed the same, at 119 and 117 s. Local times had promised almost half. The pull request was closed.

**Ecosystems.** Rust.

## 5. Run Rust Tests With Nextest

**Adds a dependency.** The bar is 40%.

**Symptom.** The log shows many `Running tests/...` lines one after another. Each test binary leaves CPUs idle while its slowest test finishes.

**Change.** Install a prebuilt `cargo-nextest`. It runs tests from all binaries at once. Keep doc tests in a separate command, because nextest does not run them.

```yaml
- uses: taiki-e/install-action@v2
  with:
    tool: nextest
- run: cargo nextest run --workspace
- run: cargo test --doc --workspace
```

**When it does not work.** There is little to gain with one or two test binaries, or when the build is most of the job. Each test gets its own process, so counters kept in memory no longer give unique ports or folders. Tests that check timing may need to run alone. Do not compile nextest from source in CI.

**Evidence.** Measured (CI).

- [`project_cad #1259`](https://github.com/larissa-3d/project_cad/pull/1259): the job went from 29m16s to 21m20s with nextest alone. The test step went from about 19m to 11m46s, on 4 cores.
- [Depot](https://depot.dev/blog/guide-to-faster-rust-builds-in-ci), a runner vendor using a paid 8-core runner: 18m34s against 28m36s in total on Zed.
- [corrode](https://corrode.dev/blog/tips-for-faster-ci-builds/): "around 40%" faster in CI, less than the advertised 3x.
- [`kybern #189`](https://github.com/Tresnanda/kybern/pull/189): notes the port clashes that appeared with one process per test.

**Ecosystems.** Rust.

## 6. Restore and Build Once Per Job

**Symptom.** One job runs `dotnet restore`, `dotnet build`, `dotnet test` and `dotnet pack`, and the log shows compilation in more than one of them. Or a job calls `./gradlew` several times. Or a Rust job builds and tests with different profiles or features.

**Change.** Build once and tell later commands to reuse the result. Keep the configuration the same in each command.

```yaml
- run: dotnet restore --locked-mode
- run: dotnet build --no-restore -c Release
- run: dotnet test --no-build -c Release
```

Without a lock file, use plain `dotnet restore`. For Gradle, put the tasks in one call, such as `./gradlew check assemble`, and use `gradle/actions/setup-gradle`. For Rust, drop a `cargo build` that comes before `cargo test` with the same settings, unless something needs the built binary.

**When it does not work.** `--no-build` fails, or tests old output, if the configuration or framework differs from the build. An up-to-date second build costs little, so measure it first. Passing build output to other jobs as an artifact adds upload and download time.

**Evidence.** Unproven for this change alone.

- [dotnet test documentation](https://learn.microsoft.com/en-us/dotnet/core/tools/dotnet-test-vstest): `--no-build` skips the build and also sets `--no-restore`.
- [`orbit #30`](https://github.com/jassycliq/orbit/pull/30): found four Gradle calls in one job of about 7 min. The time after is not stated.
- [`berang #132`](https://github.com/Mona-kecil/berang/pull/132): ran `cargo test` once instead of a build and a test. Its core job went from 133–147 s to 45 s warm, but caching changed too.

**Ecosystems.** .NET, Java, Kotlin, Rust.

## 7. Keep Linter and Type Checker Results Between Runs

**Symptom.** ESLint, Prettier, RuboCop or `tsc` takes 20 s or more on the critical path, even for a one-line change. Or a cache is restored but the time does not drop.

**Change.** Save the tool's own cache with a key that changes on every run, and restore the newest one by prefix. A fixed key is saved once and never refreshed.

```yaml
- uses: actions/cache@v6
  with:
    path: .eslintcache
    key: eslint-${{ hashFiles('package-lock.json', 'eslint.config.*') }}-${{ github.sha }}
    restore-keys: eslint-${{ hashFiles('package-lock.json', 'eslint.config.*') }}-
- run: npx eslint . --cache --cache-strategy content
```

This example saves on every run. If the repository is near its cache limit, save only on the default branch, as in entry 1.

- ESLint: use `--cache-strategy content`. A checkout gives every file a new modification time, so the default strategy never hits.
- RuboCop: set `RUBOCOP_CACHE_ROOT` to a folder in the workspace and cache it. RuboCop checks file content, configuration, Ruby version and its own version.
- TypeScript: turn on `incremental` and cache the `.tsbuildinfo` file. If `tsc` also writes output, cache the output with it.
- TypeScript 7 is a native compiler, and `tsc` itself is much faster. It is a major upgrade, so do not make it in a CI sweep. Name it in the verdict and leave it to the dependency sweep.

**When it does not work.** Do not cache ESLint results when typed rules are on. The cache works per file and can miss errors caused by another file. typescript-eslint [advises against it](https://typescript-eslint.io/troubleshooting/faqs/eslint/). Caching only `.tsbuildinfo` can leave output files missing, as [`backstage #37768`](https://github.com/backstage/backstage/pull/37768) found. A cache saved only by pull requests always misses on a new one; [`studio #785`](https://github.com/dommaker/studio/pull/785) removed its cache for this reason. See entry 1. Tools that call the compiler's API, such as typescript-eslint, must support TypeScript 7 before a project can move to it.

**Evidence.** Measured (CI).

- [`ui-monorepo #2824`](https://github.com/hemilabs/ui-monorepo/pull/2824): `lint` went from 47s to 6s, and `format:check` from 40s to 11s.
- [`pass-culture-app-native #10463`](https://github.com/pass-culture/pass-culture-app-native/pull/10463): the linter job went from 5m 55s to 1m 22s.
- [`maximal #846`](https://github.com/stuffbucket/maximal/pull/846), local: with every file touched, the default strategy took 46.2s and the content strategy 1.1s.
- [`ubicloud #3156`](https://github.com/ubicloud/ubicloud/pull/3156): RuboCop went from over 20 seconds to "a few seconds if nothing has changed".
- [`backstage #37768`](https://github.com/backstage/backstage/pull/37768): `tsc` went from about 50s to about 11s for unchanged trees.
- [Linear](https://linear.app/now/ci-bottleneck-reworked), unproven on hosted runners: the native compiler cut the weekly median of the `tsc` check by 73%. The post gives no times, and Linear runs on third-party runners.
- [RuboCop caching documentation](https://github.com/rubocop/rubocop/blob/master/docs/modules/ROOT/pages/usage/caching.adoc).

**Ecosystems.** JavaScript, TypeScript, Ruby.

## 8. Run Once Per Commit and Cancel Old Runs

**Symptom.** A pull request shows each check twice, once for `push` and once for `pull_request`. Or an old commit's run is still going while the new one waits. Jobs show a long gap between created and started.

**Change.** Limit `push` to the default branch. Cancel old runs for pull requests only.

```yaml
on:
  push:
    branches: [main]
  pull_request:

concurrency:
  group: ${{ github.workflow }}-${{ github.event.pull_request.number || github.run_id }}
  cancel-in-progress: ${{ github.event_name == 'pull_request' }}
```

**When it does not work.** It shortens the wait only when jobs queue. If runners are free, both runs go side by side and the wait stays the same. Branches without a pull request no longer get CI. Do not cancel default branch runs, because they fill the caches. Do not cancel jobs that deploy or publish. Check that required checks come from the `pull_request` run before removing the other one.

**Evidence.** Unproven. No source gives a before and after wait.

- [`Stateful-Packet-Inspection-Firewall #12`](https://github.com/laithfarhat-cell/Stateful-Packet-Inspection-Firewall/pull/12): the second run sometimes arrived 34 minutes late and cancelled a long job.
- [`suzi-http #136`](https://github.com/lapayrus/suzi-http/pull/136): makes this same change, with no times.
- [`weblens #265`](https://github.com/ethanrous/weblens/pull/265): says that on a busy day most of the wait is for a runner. The account runs about 20 jobs at once.
- [Concurrency documentation](https://docs.github.com/en/actions/how-tos/write-workflows/choose-when-workflows-run/control-workflow-concurrency).

**Ecosystems.** All.

## 9. Remove `needs` That Pass Nothing Along

**Symptom.** A job has `needs: lint` or `needs: build`, but it downloads no artifact and reads no output from that job. The run's graph is a chain, not a fan.

**Change.** Delete the `needs` line so that the jobs start together. If a job needs only a small part of the earlier one, move that part into it. Keep `needs` on a final gate job and on deploy jobs.

**When it does not work.** If jobs already queue for runners, starting more at once can delay other pull requests. A job that really uses build output may then build it twice; compare that build with the wait it replaces. Failing pull requests use more runner minutes, because tests start even when lint fails.

**Evidence.** Measured (CI), combined with other changes.

- [`universal-inbox #323`](https://github.com/universal-inbox/universal-inbox/pull/323): removed a base job and a `needs: build` gate, and merged 11 jobs into 7. The run went from about 31 min to 17.9 min. Runner minutes went from about 56 to 35.3. It fixed a cache too.

**Ecosystems.** All.

## 10. Split the Longest Job and Merge the Tiny Ones

**Symptom.** One job runs lint, type checks and tests in sequence, and it finishes long after the others. Or many jobs each spend a minute on setup to run a 10-second command.

**Change.** Move independent steps out of the longest job into a job of their own. Merge tiny jobs that repeat the same setup, as long as the merged job stays shorter than the critical path. If the steps leave CPUs idle, run them at the same time in one job instead.

```yaml
- parallel:
    - run: npm run lint
    - run: npm run typecheck
```

**When it does not work.** A split job repeats checkout, install and cache restore, so it must save more than its setup costs. Two steps that both use every CPU do not get faster side by side. Renaming a job breaks a required check that uses the old name, so keep the name or ask the maintainer. At most 10 background steps can run at once in a job.

**Evidence.** Measured (CI).

- [`desktop-calls #131`](https://github.com/danielbaldwin47/desktop-calls/pull/131), public 4-CPU runners: moving lint to its own job took the run from 461 s to 276 s. With three more changes it reached 160 s.
- [`kybern #189`](https://github.com/Tresnanda/kybern/pull/189): the run went from 10m48s to 5m50s. Clippy and tests were split, and nextest was added.
- [`acebau-aio #422`](https://github.com/alekece/acebau-aio/pull/422): required checks went from 6m39s to 4m54s. It split web checks in two and used 4 browser workers.
- [Workflow syntax](https://docs.github.com/en/actions/reference/workflows-and-actions/workflow-syntax) and the [parallel steps announcement](https://blog.github.com/changelog/2026-06-25-actions-steps-can-now-be-run-in-parallel/). No measured example that uses `parallel` itself was found.

**Our results.** Measured (CI). On [`Azure/double #887`](https://github.com/Azure/double/pull/887), a Rust workspace, the factory tests moved to their own job. The main job went from 585 and 711 s to 279, 287 and 303 s. The split is one package pattern and its exact complement, `--package 'factory-*'` and `--exclude 'factory-*'`, so a new crate always runs in one of the two. With #889 and #890 as well, the longest job went from 585 and 711 s to 445, 448 and 496 s, or 29% in the mean. [`#890`](https://github.com/Azure/double/pull/890) runs a single-threaded test program beside the other tests in the coverage job.

**Ecosystems.** All.

## 11. Skip Work That a Change Cannot Affect

**Symptom.** A change to a README or one package of a monorepo runs every job. Or a pull request is stuck on "Expected — Waiting for status to be reported".

**Change.** Do not put `paths` or `paths-ignore` on a workflow that has required checks. The skipped workflow leaves the check pending and blocks the merge. Use a small job that detects changes, add `if` to the slow jobs, and require one gate job that always runs.

```yaml
ci:
  if: always()
  needs: [changes, test]
  runs-on: ubuntu-latest
  steps:
    - if: contains(needs.*.result, 'failure') || contains(needs.*.result, 'cancelled')
      run: exit 1
```

**When it does not work.** The detection job adds time to every full run. Leave out shared files such as lockfiles or the workflow itself, and CI skips tests that matter. When unsure, run everything, and keep full runs on the default branch. The gate must use `if: always()`. A job skipped by a condition reports success, so a gate without it could pass after a failure. Making the gate the required check changes repository settings, so ask the maintainer.

**Evidence.** Measured (CI).

- [`berang #132`](https://github.com/Mona-kecil/berang/pull/132): a docs-only change went from 10m23s to 14s, with an always-running `CI` job.
- [Required checks documentation](https://docs.github.com/en/pull-requests/collaborating-with-pull-requests/collaborating-on-repositories-with-code-quality-features/troubleshooting-required-status-checks): explains the pending and success cases.
- [`annowltate #7`](https://github.com/Gram21/annowltate/pull/7): avoided a README skip because required checks would stay pending.
- [`codex #16072`](https://github.com/openai/codex/pull/16072) goes further and runs its full Cargo matrix only on pushes to `main`. It gives no times. A failure then shows up after the merge, so this is a **needs you** verdict, not a change for a sweep.

**Ecosystems.** All. Best in monorepos and repositories with many docs changes.

## 12. Run Ruby Tests in Parallel Inside One Job

**Adds a dependency**, unless the project already uses `parallel_tests`. The bar is 40%.

**Symptom.** One `bundle exec rspec` step takes several minutes, and the runner has 2 or 4 CPUs. Boot time is a small part of the step.

**Change.** Use `parallel_tests`. Give each process its own database through `TEST_ENV_NUMBER`. Do the same for Redis databases, Mongoid database names, temporary folders and ports. One MongoDB service can hold a database for each process.

```yaml
- run: bundle exec rake parallel:create parallel:load_schema
- run: bundle exec parallel_rspec spec
```

Try this before sharding. It adds no second checkout or install.

**When it does not work.** Tests that share state start to fail at random. Small suites lose the gain to repeated boot time. A slow database can become the limit, because all processes share it. On a 2-CPU private runner the gain is smaller. Coverage must be merged before a minimum is checked.

**Evidence.** Measured (CI).

- [`glowfic #2794`](https://github.com/glowfic-constellation/glowfic/pull/2794): "~3 min vs ~8.5 min" with 4 workers and a database for each. It exposed leaks through Redis, the job adapter and flags.
- [`yul-dc-blacklight #146`](https://github.com/yalelibrary/yul-dc-blacklight/pull/146), a 2020 project on another CI service: "~2 minutes to ~1 minute".
- [A Rails post](https://dev.to/fragkakis/speeding-up-our-rails-ci-with-github-actions-and-paralleltests-3625): 25 to 10 minutes with GitHub Actions and `parallel_tests`.
- [parallel_tests README](https://github.com/grosser/parallel_tests).

**Ecosystems.** Ruby, Rails, Mongoid.

## 13. Cut Vitest and Jest Startup Cost

**Adds a dependency** only for `happy-dom`. The bar for that step is 40%.

**Symptom.** Vitest's `Duration` line shows that import, setup or environment takes more time than tests. There are many small test files.

**Change.** Try these in order, and run the full suite several times after each.

1. Try `pool: 'threads'`.
2. Turn off isolation for test files that do not change global state.
3. Use the `node` environment where no DOM is needed. Try `happy-dom` in place of `jsdom` where it is.
4. Import the needed module, not an index file that loads everything.

```ts
export default defineConfig({
  test: { isolate: false },
})
```

For Jest, set `cacheDirectory` to a folder in the workspace and cache it. Compare a few `--maxWorkers` values.

**When it does not work.** Without isolation, mocks, globals and module state leak between files. Failures may depend on the order of files. Use a separate Vitest project for files that need isolation. Native modules may not work with threads. `vmThreads` cannot turn isolation off.

**Evidence.** Measured, with a local time for isolation.

- [`Homefarer #38`](https://github.com/RJField/Homefarer/pull/38), local: `isolate: false` went from 28s to 9s, with all 194 tests passing, also in shuffled file order. Files still ran one at a time. A CI time after is not stated.
- [`govuk-frontend #2860`](https://github.com/alphagov/govuk-frontend/pull/2860), CI: keeping the Jest cache cut tests from 1m25s to 1m1s. With lint caches the total went from 3m2s to 2m13s.
- [Vitest performance guide](https://vitest.dev/guide/improving-performance).

**Ecosystems.** JavaScript, TypeScript.

## 14. Shard Only When Tests Outweigh Setup

**Symptom.** Tests already use every CPU in one job, and the test step still takes many times longer than the setup.

**Change.** Split the tests over a small matrix. Start with two to four shards. Require a gate job, not each shard, so that the count can change.

```yaml
strategy:
  fail-fast: false
  matrix:
    shard: [1, 2, 3, 4]
steps:
  - run: npx vitest run --shard=${{ matrix.shard }}/4
```

Nextest uses `--partition slice:1/4`. Jest uses `--shard=1/4`. `parallel_tests` uses `--only-group`. For Rust, consider building once with `cargo nextest archive` and running the shards from it.

**When it does not work.** Every shard pays for setup again, so the gain shrinks with each one. Depot's rule is that "each shard should spend at least four times as long testing as it does setting up". That rule is about cost: the wait can still improve below it, but by less. A merge job for reports adds to the critical path. More shards can also queue for runners. Vitest and Jest split by file, so one slow file sets the lower limit. Coverage minimums must be checked after merging; [Hotjar](https://dev.to/hotjar/monorepos-sharding-jest-in-ci-47bc) found that Jest's global threshold does not work with `--shard`. Check that every test ran in exactly one shard.

**Evidence.** Measured (CI).

- [Contentstack](https://developers.contentstack.com/blog/the-waiting-tax-on-every-pr-how-sharding-vitest-cut-ci-from-15-minutes-to-4-5), `ubuntu-latest`, 432 files: one job took 887 s. Four shards took 271 s plus a 58 s merge. Six took 205 s plus 58 s. Gains flattened after six.
- [Hotjar](https://dev.to/hotjar/monorepos-sharding-jest-in-ci-47bc), GitLab CI: 8 to 6 min, while compute rose from about 23 to about 30 min.
- [Depot](https://depot.dev/blog/accelerating-test-suites), a runner vendor: gives the rule above. It also warns that a merge job sits on the critical path.
- [nextest partitioning](https://nexte.st/docs/ci-features/partitioning/): `slice` needs 0.9.127 or later, and `count` is deprecated.

**Our results.** Four fixed shards took the Backstage unit suite from 29m36s to 12m29s on a fork. It was not proposed, because `backstage-cli` does not allow `--shard` with the `--success-cache` that its pull requests use.

**Ecosystems.** All.

## 15. Balance Test Groups by Recorded Time

**Symptom.** Shards or parallel groups finish minutes apart. The slowest one sets the wait. Files are split by size, count or name.

**Change.** Record how long each file takes, keep the log in a cache, and split by it. For `parallel_tests`:

```yaml
- run: >-
    bundle exec parallel_rspec spec --group-by runtime
    --runtime-log tmp/parallel_runtime_rspec.log --allowed-missing 75
```

Write the log with `ParallelTests::RSpec::RuntimeLogger`. Merge the logs from all groups before saving, and save on the default branch. If one file is longer than the ideal group, split that file first.

**When it does not work.** There is no gain when the groups already finish close together. An old log drifts from reality, and new files have no time recorded. `parallel_tests` stops using the log when more than 50 percent of files are missing, unless `--allowed-missing` is raised. Vitest's `--shard` ignores past times.

**Evidence.** Unproven, because no source gives the time after this change alone.

- [`yeti-web #2060`](https://github.com/yeti-switch/yeti-web/pull/2060): splitting by file size gave a "~4x compute imbalance across groups (worst ~812s vs best ~199s)" and a critical path of "~15m51s". The time after is not stated.
- [`glowfic #2794`](https://github.com/glowfic-constellation/glowfic/pull/2794): uses recorded times as part of its gain in entry 12.
- [parallel_tests README](https://github.com/grosser/parallel_tests).

**Ecosystems.** Ruby. The idea fits any sharded suite.

## 16. Start Service Containers Faster and Keep Their Data in Memory

**Symptom.** "Initialize containers" takes 10 s or more. The service has `--health-interval 10s`, which is the value in GitHub's own example. Or tests spend their time creating, migrating and cleaning databases.

**Change.** Check health every second. Raise the retries to keep the same total startup time. Put the data folder in memory.

```yaml
services:
  postgres:
    image: postgres:18
    env:
      POSTGRES_PASSWORD: postgres
    options: >-
      --health-cmd pg_isready
      --health-interval 1s
      --health-timeout 5s
      --health-retries 50
      --tmpfs /var/lib/postgresql
```

- MongoDB keeps its data in `/data/db`. MySQL uses `/var/lib/mysql`. PostgreSQL 17 and earlier use `/var/lib/postgresql/data`.
- Services accept `command` and `entrypoint`, so server flags can be set too.
- If only one step needs the service, start it in the background and wait for it just before that step.

**When it does not work.** The runner checks health at about 2, 6, 14 and 30 seconds, so an image that needs 10 seconds still waits for 14. Memory storage does not help tests that are limited by the CPU: metabase's enterprise tests stayed flat at 33.8 and 33.9 min. A large database can use up memory. MongoDB can answer a health check during its first setup and then restart, as [`weblens #265`](https://github.com/ethanrous/weblens/pull/265) found. Its fix was a health check that passes only after the last restart. A replica set must also be started before the tests begin.

**Evidence.** Measured (CI) for PostgreSQL and MySQL.

- [`hubbado-upsert_version #20`](https://github.com/hubbado/hubbado-upsert_version/pull/20): the PostgreSQL wait went from about 14s to about 6s per job, measured in a related repository.
- [Island94](https://island94.org/2026/12/one-weird-trick-to-start-services-like-postgres-faster-on-github-actions): explains the runner's check times and estimates about 10 seconds saved.
- [`metabase #90034`](https://github.com/metabase/metabase/pull/90034): migration tests went from 23.1 to 19.6 min with data in memory, on matched CPUs.
- [`laravel-orrery #57`](https://github.com/justrau/laravel-orrery/pull/57): the job went from 40:44 to 32:42. The MySQL suite went from 16:45 to 9:51, and PostgreSQL from 9:41 to 8:14.
- [`weblens #265`](https://github.com/ethanrous/weblens/pull/265), MongoDB: a test job went from 233 s to 150 s, then 109 s with a cache. Several changes were combined, so the MongoDB share is unknown.

**Ecosystems.** All with a database. The MongoDB gain alone is unproven.

## 17. Stop Installing Slow Tools on Every Run

**Symptom.** Steps such as `apt-get install`, `playwright install --with-deps` or `cargo install` take 20 s or more. Their time varies a lot between runs.

**Change.** Work down this list.

1. Check whether the runner image already has the tool. Ubuntu images include Chrome, which Playwright can use with `channel: 'chrome'`.
2. Download a prebuilt binary, for example with `taiki-e/install-action`.
3. Install only what the job uses, such as one browser.
4. Run the install in the background while other setup continues. Wait for it before its first use.

**When it does not work.** The Chrome on the runner changes with the image, so tests no longer use a pinned browser. Do not make this swap if the project tests several browsers or compares screenshots. Playwright does not recommend caching browsers, because restoring takes about as long as downloading. Two `apt-get` calls at once block each other.

**Evidence.** Measured (CI).

- [wagtail guide #577](https://github.com/wagtail/guide/pull/577): browser install took 6s against 50s. The run took 1m44s against a median of 3m07s over five runs. It also used two workers.
- [`confidence #172`](https://github.com/johnbillion/confidence/pull/172): browser install usually took 15–26 s, but 208 s and 959 s on bad days. The time after is not stated.
- [`AdventureMods #163`](https://github.com/astrovm/AdventureMods/pull/163): the longest chain went from 384 s to 176 s in median. It installed tools at the same time and also fixed caches.
- [Playwright CI documentation](https://github.com/microsoft/playwright/blob/main/docs/src/ci.md).

**Our results.** Measured (CI). On [`Azure/double #889`](https://github.com/Azure/double/pull/889), downloading `cargo-llvm-cov` with a pinned checksum, not compiling it, took the step from about 70 s to 13 s.

**Ecosystems.** All. Most common with browser tests and Rust tools.

## 18. Fix the Few Slowest Tests

**Symptom.** A few tests take a large share of the time. Find them with `rspec --profile`, nextest's per-test times or Vitest's verbose report. Look for real password hashing, sleeps, repeated migrations, large factories and a new process started for every case.

**Change.** Keep what the test checks and make its setup cheaper.

- Use the lowest password hashing cost in the test environment. Devise already has a `stretches` setting for this.
- Migrate the database once and copy or roll it back, not once per file.
- Replace sleeps with a wait for the event, or with a clock the test controls.
- Create only the records that the test reads.
- Call the code in the test process when many cases each start a program. Keep a few cases that run the real command.

**When it does not work.** If time is spread evenly over thousands of tests, use entries 12 to 14. If the critical path is another job, the wait does not change. Security settings must be lowered only in tests; add a test that checks the production value. Do not remove assertions to gain time.

**Evidence.** Measured (CI and local).

- [`apassy #75`](https://github.com/apassy-org/apassy/pull/75): a cheaper test key function cut serial test time by 25%. Replacing real waits cut about 250 s.
- [`openai-python #3830`](https://github.com/openai/openai-python/pull/3830): 1,760 cases each started a Python process, at about 180 ms against 0.9 ms in-process. Loading the checker once per worker cut the test job from 7m00s to 2m41s. The cases that test the command line still start it.
- [`cracken #52`](https://github.com/shayodonnell/cracken/pull/52), Python, local: lowering the bcrypt cost from 12 to 4 went from 116s to 11s. The same idea applies to Ruby.
- [`liftlog #24`](https://github.com/Tiilin/liftlog/pull/24), local: migrating once cut each file from 4–5 s to 1–2 s.
- [Evil Martians](https://evilmartians.com/chronicles/test-prof-digest-2026-surprising-finds-from-30k-specs), RSpec: one group of specs went from 2m50s to 40s on the author's machine.

**Ecosystems.** All.

## 19. Make Coverage Cheaper

**Symptom.** The test step is much faster with coverage off. Every matrix job collects coverage, but only one report is used.

**Change.** Collect coverage in one matrix job and keep running all tests in the others. In Ruby, use one-shot line coverage if the project needs only line coverage.

```ruby
SimpleCov.start do
  enable_coverage :oneshot_line
  primary_coverage :oneshot_line
end
```

Remove reports that nobody reads. Keep every coverage check that a pull request must pass.

**When it does not work.** One-shot mode replaces normal line coverage, and records whether a line ran, not how often. The example below also dropped branch coverage, which accounts for some of its gain. Keep branch coverage where it has a minimum. If code for one platform runs only in one matrix job, taking coverage from a single job lowers the total. A job that measures coverage may not be the critical path. Check that the installed SimpleCov version accepts this setting. It is in the [current configuration guide](https://github.com/simplecov-ruby/simplecov/blob/main/docs/Configuration.md).

**Evidence.** Measured. The first source does not say which CI service it used.

- [Evil Martians](https://evilmartians.com/chronicles/test-prof-digest-2026-surprising-finds-from-30k-specs): moving from branch to one-shot line coverage went from 3m30s to 2m30s.
- [Ruby issue 15022](https://bugs.ruby-lang.org/issues/15022), a benchmark by the feature's author: 5.5 sec with no coverage, 5.5 sec with one-shot lines and 22 sec with normal lines.

**Ecosystems.** Ruby for one-shot mode. The rest applies to all.

## 20. Try Arm64 Runners and Check the Checkout Depth

These are two small, independent settings. Test each one alone.

**Symptom.** The critical job runs on `ubuntu-latest` and uses the CPU fully. Or `actions/checkout` takes more than a few seconds with `fetch-depth: 0`.

**Change.**

- Run the slow job on `ubuntu-24.04-arm`. Compare at least three runs of each. Keep x64 coverage if the project supports x64.
- Leave `fetch-depth` at its default of 1. If a job needs full history for versions or changelogs, limit it to that job and try `filter: blob:none`.

**When it does not work.** Arm64 is not always faster, and the examples below disagree. Some tools, containers and native gems have no arm64 build. A new runner label starts with empty caches, and its queue may be longer. Replacing x64 with arm64 drops a tested platform, so ask the maintainer. Changing the runner in a matrix can also rename a required check. With `blob:none`, later commands may fetch files one at a time and get slower.

**Evidence.** Measured (CI), with mixed results for arm64.

- [`fairux-linter #232`](https://github.com/toshtag/fairux-linter/pull/232), TypeScript on a public repository: the full suite took 25s on arm64 and 28–33s on x64.
- [`fotela #14`](https://github.com/fotela-app/fotela/pull/14), Rust: the same test job took 11.3 min on arm64 and 9.8 min on x64.
- [`exam-env #152`](https://github.com/freeCodeCamp/exam-env/pull/152), Rust: 3.2 min on arm64 and 1.8 min on x64, both warm.
- [`checkout #1396`](https://github.com/actions/checkout/pull/1396), comments on the TypeScript repository: 12s by default, 4m6s with full history, and 1m37s with full history and `blob:none`. Another commenter saw pipelines slow down with filters.

**Ecosystems.** All.

## 21. Keep Docker Image Layers Between Runs

**Symptom.** A job runs `docker build` or `docker/build-push-action` without `cache-from`, and takes a minute or more. The log shows the same `apt-get` or package install layers built on every run.

**Change.** Build with Buildx and read the layers from the GitHub Actions cache. Write them only on the default branch, as in entry 1.

```yaml
- uses: docker/setup-buildx-action@v4
- uses: docker/build-push-action@v7
  with:
    context: .
    load: true
    cache-from: type=gha,scope=image
    cache-to: ${{ github.event_name == 'push' && 'type=gha,mode=max,scope=image' || '' }}
```

- Give each image and each platform its own `scope`. Builds that share one overwrite each other.
- In the Dockerfile, copy the lockfile and install dependencies before copying the source. Put `.git` in `.dockerignore`, since it differs in every checkout.
- A `--mount=type=cache` in the Dockerfile is empty on every new runner. This cache keeps layers, not mounts, so dependencies need a layer of their own.

**When it does not work.**

- Writing the cache takes time on every run that does it. [`archivr #94`](https://github.com/thegeneralist01/archivr/pull/94) measured 13–60 s, and [`sharedlists #10`](https://github.com/Sn0wye/sharedlists/pull/10) 50–114 s. This is why only the default branch writes.
- The first run is slower than no cache at all. In [`lado #262`](https://github.com/ladohq/lado/pull/262) a cold run that also wrote the cache took 242 s, against 76 s before.
- A small image can get slower. In [`html-to-pdf #28`](https://github.com/muehlemann-popp/html-to-pdf/pull/28) the build went from 56–61 s to 85 s with the default `docker-container` driver, warm or cold. With `driver: docker` in `setup-buildx-action` it took 46–51 s. `lado #262` also found that loading the image into Docker took most of a warm build.
- A cached `apt-get upgrade` layer keeps old packages until the Dockerfile changes. Do not let a release build read such a layer. `html-to-pdf #28` changes its scope every day for this reason.
- Layers count against the cache limit of the repository.

**Evidence.** Measured (CI).

- [`utena #456`](https://github.com/mole-squad/utena/pull/456): the image job went from 339–443 s to 93 s warm. The first run took 628 s.
- [`atlas #602`](https://github.com/esoteria-hq/atlas/pull/602): the image job went from 4m36s to 2m04s. The default branch fills the cache in a separate job.
- [`lado #262`](https://github.com/ladohq/lado/pull/262): the image step went from a median of 76 s to 44–70 s on x64, and from 66 s to 39–43 s on arm64.
- [`prism-app #2131`](https://github.com/WFP-VAM/prism-app/pull/2131): about 7.5 of 9 minutes went to building images. The job is reported at 3 to 4 minutes with a warm cache.
- [`chek #136`](https://github.com/readchek/chek/pull/136), local: with dependencies in a layer of their own, a build after a code change went from 6m40s to 1m16s.
- [Docker documentation on caching in GitHub Actions](https://docs.docker.com/build/ci/github-actions/cache/).

**Ecosystems.** All that build an image in CI.

## Tools That Need Infrastructure

Test queues, coordinators, remote caches and other services that a project must run or configure have a very high bar. They add a part that can fail, and someone has to maintain it. A sweep never adds one. It may suggest one when all of these are true:

- The simpler entries, including plain sharding in entry 14, were tried or ruled out with measured times.
- The wait is still over 10 minutes.
- The tool should cut the wait at least in half.

**Our results.** `bored-ci` hands out tests to workers from a queue. Neither trial on a fork met this bar.

- Next.js unit tests, 381 files and 3 workers: a median of 4m46s against 5m33s, about 14% faster. Build and install took most of each job.
- Backstage unit tests: 20m53s with 4 workers, against 12m29s with 4 fixed shards. Tests that use fixed ports also failed when they ran together.

## Idea Without an Entry: Likely Failures First

Running likely failures first makes a red result arrive sooner. It does not shorten a green run, so it is not a full entry. It is unproven: two projects do it, and neither gives times.

- Order cheap checks first inside a job. A format check needs no cache or database.
- Jest and Vitest already run files that failed last time first, if their cache is kept between runs. This is in the source of [Jest's sequencer](https://github.com/jestjs/jest/blob/main/packages/jest-test-sequencer/src/index.ts) and [Vitest's sequencer](https://github.com/vitest-dev/vitest/blob/main/packages/vitest/src/node/sequencers/BaseSequencer.ts).
- RSpec has `--only-failures`. It needs [`example_status_persistence_file_path`](https://rspec.info/features/3-13/rspec-core/command-line/only-failures/) and a saved status file.
- Always run the full suite afterwards. A separate job that the suite waits for makes green runs longer. [`jobdeputy #356`](https://github.com/jobdeputy/jobdeputy/pull/356) skips that job's work when the last run passed. [`rikkun-World #450`](https://github.com/YujiTani/rikkun-World/pull/450) is a second example.

## Idea Without an Entry: Job Timeouts

A job that hangs runs for up to 6 hours, and the pull request waits that long for a red result. `timeout-minutes` ends it sooner. It does not shorten a green run, so it is not a full entry, and it does not count towards the bar. Add it only to a job that another change already touches.

- Set the limit from the job's own history, at several times its slowest green run. A cold cache or a slow runner must still fit.
- [`job-iteration #717`](https://github.com/Shopify/job-iteration/pull/717) gave a matrix that runs in under a minute a limit of 5 minutes, after a test looped forever.
- [`confidence-sdk-flutter #72`](https://github.com/spotify/confidence-sdk-flutter/pull/72) set a limit on the job and a shorter one on its test step. A green run took 6m34s.

## Sources Left Out

Sources that were read and left out are in [rejected-sources.md](rejected-sources.md).
