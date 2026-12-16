---
name: create-project
description: Create a Ruby gem, JavaScript package, or Rust crate from agreed scope through implementation, validation, and a GitHub PR. Use when asked to create a new gem, crate, library, plugin, package, or command-line tool, or to port one to another ecosystem.
---

# Create Project

Create a small, working first version as a native GitHub stack of focused PRs. Explicit user limits, such as local-only work, override these defaults. The shared development instructions, which are already loaded, define repository layout, Git and stacked-PR workflow, validation, documentation, changelogs, CI, and release safety; this skill adds only the project-creation steps.

This file is the workflow for every ecosystem. Once the ecosystem is agreed, read its guide, which gives the concrete tools for each step, before scaffolding:

- [ruby.md](ruby.md) for Ruby gems.
- [javascript.md](javascript.md) for JavaScript packages.
- [rust.md](rust.md) for Rust crates.

## Checkpoints

- Stop for explicit approval after agreeing scope and design (step 1): present the outcome and wait.
- After opening the scaffold PR, do not wait for review. Continue through the steps below in order, each PR stacked on the previous one and registered in the stack.
- Incorporate review feedback into the PR it concerns: validate, amend, push without asking, and restack the PRs above it.
- Stop for choices only the user can make, such as approving a logo preview, and keep working on other PRs meanwhile.
- Publishing, tags, trusted publishers, and credentials each need separate authorization.

## 1. Define and Agree

1. Ask for the purpose, intended behavior, ecosystem, and project name. Default the GitHub owner to `dblock`.
2. Search GitHub and the package registry for very similar projects. Compare the closest alternatives with links: overlapping functionality, meaningful differences or missing capabilities, maintenance, adoption, license, and runtime/host compatibility. Recommend adopting or extending an existing project or creating a new one, with a concrete reason for a new one. Report search or access limitations instead of claiming that no alternatives exist.
3. Check repository and registry name availability. Distinguish repository, registry package, scope, command, and plugin names, and ask before changing the name or choosing a scope. Authentication and network errors cannot establish availability, and a lookup cannot guarantee that the registry will accept the name. A port may keep the original's crate, command, and formula names in a differently named repository, as [fue-rs](https://github.com/dblock/fue-rs) publishes the `fue` crate, binary, and Homebrew formula.
4. Present the comparison and recommendation, and obtain explicit agreement on whether to proceed, on the small first-version scope and its non-goals, and on a brief design: public API/CLI, dependencies, host integration, and package/workspace layout.

## 2. Scaffold

Create `~/source/<repo>/master` and run `git init -b master` there. For an existing repository, inspect its status and worktrees instead, and do not overwrite work or relocate the checkout.

A new repository needs a base commit for the scaffold PR. Ask for authorization to push a README-only bootstrap commit to `master`, containing only the project title and a brief description, with your tool's co-author trailer. This is the only exception to the PR-only convention; if it is declined, keep work local until the user provides a base. Then switch to `<username>/scaffold` before adding other files; later branches follow the same pattern, such as `<username>/implementation` and `<username>/logo`.

The scaffold contains, using ecosystem tooling where useful and the guide's specifics:

- `.gitignore`, added before installing dependencies or generating artifacts. Ignore generated files and local secrets without hiding tracked sources, fixtures, or logo assets.
- Package metadata, a version, a public entry point, an explicit packaged-file list, and an MIT license. Choose supported runtimes from dependencies and host compatibility, not copied example versions.
- Code and documentation linting in one lint command, enforcing title-case Markdown headings and spelling with reviewed vocabulary. YAML workflow, job, and step display names are title case by documented convention only; do not add a checker for them.
- The documentation in step 5 and the workflows in step 6, to be refined after implementation, with RELEASING explicitly provisional until release behavior exists.
- `.github/FUNDING.yml` with `github: [<username>]`.
- `SECURITY.md` with `## Supported Versions` and `## Reporting a Vulnerability` sections, asking reporters not to open public issues and to use GitHub's private vulnerability reporting at `https://github.com/<owner>/<repo>/security/advisories/new`. Do not name an email address or third-party security contact.
- A root `AGENTS.md`, starting with `# Working on <project>` and a direction to read CONTRIBUTING and DESIGN. Cover the purpose and non-goals, implementation and test locations, supported runtimes and public dependency APIs, concrete invariants, prohibited shortcuts, and actual validation commands.

Make AGENTS and CONTRIBUTING self-contained, since contributors cannot see personal agent instructions. Carry over the applicable shared policies: repository layout and branch/worktree ownership, stacked PRs, coherent commits and rebase-only merging, guarded history updates, post-merge cleanup, validation, dependency compatibility, documentation and artwork maintenance, changelogs and versioning, CI conventions, attribution, and release safety. Record actual project commands and authorized release-automation exceptions, not this skill's one-time creation sequence, and link detailed documents instead of repeating them.

Write concrete invariants, not generic advice: a spelling plugin might require offline dictionaries, original Unicode source offsets, and no global dependency mutation; a filesystem plugin might require read-only discovery, deterministic diagnostics, and real installed-CLI fixtures.

The latest scaffold example is [ruby-gem-release PR #1](https://github.com/dblock/ruby-gem-release/pull/1). Use it as a reference, not a version-pinned template.

## 3. Create the Repository and Scaffold PR

Validate the scaffold's setup, lint and test commands, and package construction, and commit it as one commit without claiming that functionality is implemented. Then, with `gh`:

1. Create the GitHub repository, push the authorized bootstrap commit, and set `master` as the default branch.
2. Create an active branch ruleset with `gh api`, not a classic branch protection rule. Target `~DEFAULT_BRANCH` with no bypass actors, including administrators, and add `non_fast_forward` and `deletion` rules only. Do not add a `pull_request` rule, since the release workflow pushes straight to the default branch and the rule would have to be removed for it; ordinary development still goes through PRs by convention. Do not require approving reviews unless requested, and do not restrict branch updates in ways that block authorized PR merges or the release workflow. Read back its enforcement, conditions, bypass list, and rules; do not test it by pushing to `master`. If the repository's plan or permissions prevent enforcement, report that instead of claiming the ruleset is configured.
3. Set `allow_squash_merge=false`, `allow_rebase_merge=true`, `allow_merge_commit=false`, and `delete_branch_on_merge=true`, and read them back.
4. Enable private vulnerability reporting with `gh api -X PUT repos/<owner>/<repo>/private-vulnerability-reporting`, and check that `gh api repos/<owner>/<repo>/private-vulnerability-reporting --jq .enabled` is `true`.
5. Watch the repository for the owner with `gh api -X PUT repos/<owner>/<repo>/subscription -F subscribed=true -F ignored=false`, and check that `gh repo view <owner>/<repo> --json viewerSubscription --jq .viewerSubscription` is `SUBSCRIBED`. GitHub does not auto-watch repositories created through the API or CLI, so without this the user gets no notifications for contributor PRs and issues.
6. Push the scaffold branch and open the scaffold PR.

Once `FUNDING.yml` is on the default branch, confirm that the repository page shows the Sponsor button; if it does not, ask the user to enable Sponsorships under the repository's Settings, General, Features.

## 4. Implement With Tests

Write the agreed functionality, not placeholders.

- For host plugins, establish the real AST, source coordinates, and callback lifecycle before designing configuration.
- Before writing generic functionality such as test sharding, parsing, retries, or file matching, search for a library and prefer it when it is actively maintained, widely used, compatibly licensed, and supports the project's runtimes. Keep custom code for project-specific behavior, and note the choice in DESIGN. For example, [posebook replaced a custom RSpec shard script with `parallel_tests`](https://github.com/dblock/posebook/pull/181).
- Aim for coverage close to 100% of project-owned runtime code, including CLI subprocess coverage. Inspect line and branch coverage, add behavior tests for uncovered paths, especially errors and edge cases, and report remaining gaps with reasons instead of imposing a blanket threshold. Record this expectation and the coverage command in AGENTS and CONTRIBUTING.
- Use `example.com` addresses in fixtures, never real people's.

## 5. Document

Create README, CHANGELOG, CONTRIBUTING, RELEASING, SECURITY, and DESIGN following the shared documentation and changelog conventions.

- README has `## Installation`, `## Usage`, `## Contributing`, and `## License` sections, plus `## Configuration` after Usage when needed, and individual test, lint, and package badges. In the scaffold, say that usage is not implemented yet instead of inventing an example.
- CONTRIBUTING starts with `# Contributing` and has `## Setup and Validation` (requirements and actual install, test, lint, package, and coverage commands), `## Tests` (test layout and real integration fixtures), and `## Pull Requests` (the applicable branch, stacked-PR, commit, and rebase-only merge policy, affected documentation, changelog rules, and a RELEASING link).
- RELEASING describes version synchronization, validation, authentication, exact-artifact publication, and registry and tag verification. It does not authorize publishing.
- For CLIs, include a tiny representative output example, and define ordering, deduplication, location units, output channels, and incompatible flags. Keep machine-consumable output separate from human review reports, and exercise source and installed executables with shared fixtures. Example: [reviewed CLI context output](https://github.com/dblock/eslint-plugin-prose-spellcheck/pull/10).

## 6. Configure CI

Create the shared separate Test, Lint, and Package workflows, with coverage reported to Coveralls.

Give each workflow a `concurrency` group of `${{ github.workflow }}-${{ github.ref }}` with `cancel-in-progress: ${{ github.event_name == 'pull_request' }}`, so superseded PR runs are canceled and default-branch runs never are. It saves runner time when a stack is rebased, not job time.

Add Danger for Ruby projects as the guide describes, and for other ecosystems only when requested. Record the CI conventions, and the distinction between local validation and PR-only Danger checks, in AGENTS and CONTRIBUTING.

## 7. Validate and Open the Implementation PR

Build the package as the guide describes and run the shared real-artifact consumer validation against it. Examples: [exact-archive validation and release procedure](https://github.com/dblock/eslint-plugin-portable-paths/pull/9) and [empty-archive override regression and recovery](https://github.com/dblock/eslint-plugin-markdown-preferences-paragraph/pull/18).

Commit the validated implementation and open its PR stacked on the scaffold PR.

## 8. Add Release Automation in a Follow-up PR

Use the release tool the guide names at its current stable release, following its README, not remembered steps, and do not reimplement what it already does. Document the flow in RELEASING and AGENTS. Add a changelog entry, and do not merge, dispatch, publish, or tag without authorization.

Trusted-publishing flows share this setup:

- A manually dispatched `release.yml` on the default branch calls the tool's reusable workflow at the tag matching the installed version.
- The `release` environment is limited to the default branch, with no required reviewers or deployment approval gates unless requested.
- The workflow pushes release metadata and the next development version directly to `master`, not through PRs. The ruleset from step 3 has no `pull_request` rule, so setting up the flow needs no protection change: verify that the force-push and deletion rules remain with no bypass actors, and read back the effective rules.
- AGENTS, CONTRIBUTING, and RELEASING say that the ruleset has no PR requirement, so all writers can push directly, not only the workflow, and that ordinary development still goes through PRs.

Authorization to set up the flow covers the environment and trusted-publisher setup only, not dispatch, publication, or tags, and never carries over from another repository.

When implementing release tooling itself, test in isolation, covering hook ordering, failed remote pushes, delayed registry visibility and timeouts, and verification after the manifest advances.

## 9. Refine Documentation Linting in a Follow-up PR

Refine the scaffold's documentation linting as implementation adds documentation, including checks of embedded code examples, when the changes do not fit the PRs above.

## 10. Create a Logo in a Follow-up PR

1. Propose 3–5 distinct, creative concepts that reflect the project's purpose, and show quick, clearly labeled previews, preferably one comparison sheet at a consistent scale. Do not ask for a choice from text descriptions alone. Obtain any required image-generation authorization before rendering, and keep drafts in session artifacts, not in commits.
2. Iterate with the user. When refining a chosen preview, use it as the reference and preserve its composition except for the requested changes. Obtain explicit approval of the selected preview before finalizing artwork or opening the PR.
3. Save approved assets under `assets/` with editable sources. Write any script that generates or renders the logo in the project's own language and run it with the project's tooling, so contributors can regenerate artwork without other runtimes.
4. Put the logo first in README, followed by the title, badges, and description, with blank lines between blocks. Use an `<img>` with descriptive alt text and an explicit width, 107 pixels by default. See [rubocop-prose's README](https://github.com/dblock/rubocop-prose/blob/main/README.md) for the layout.
5. Preserve upstream artwork and license notices when adapting existing assets, and document provenance and regeneration in DESIGN. Inspect the full-size asset and the README rendering for legibility and clipping.

Examples: [RuboCop-inspired scroll](https://github.com/dblock/rubocop-prose/pull/60) and [portable-paths folder logo](https://github.com/dblock/eslint-plugin-portable-paths/pull/8).

## 11. Add Benchmarks in a Follow-up PR

Add benchmarks so later performance work has a baseline.

- Use the maintained benchmark library the guide names, not hand-rolled timers, and record the choice in DESIGN.
- Generate realistic, deterministic inputs with a seeded generator at several sizes and shapes, such as 100, 1,000, and 5,000 items, in owned temporary directories instead of committing large fixtures.
- Before timing, check that each run still produces the expected results, so a benchmark cannot measure broken behavior.
- Measure each expensive phase separately, and the end-to-end path through the public entry point or host, such as a full ESLint run with and without the rule.
- Provide a full command and a quick profile. Put the quick profile in its own `benchmarks.yml` workflow with a `workflow_dispatch` trigger only, so it runs on demand and never on pull requests or pushes: it asserts nothing, so it checks no change, and it needs a full build whose downloads can fail a pull request. It posts its table to the job summary, without asserting thresholds, because runners vary.
- Document how to run and compare benchmarks in CONTRIBUTING, and in AGENTS require keeping them working and reporting measured before-and-after numbers for performance changes.
- Include a baseline results table, with the runtime version and CPU, in the PR.

## 12. Improve Performance in a Follow-up PR

Stack performance work on the benchmark PR.

- Profile at realistic sizes before changing code, for example with `node --cpu-prof`, `cargo flamegraph`, or `stackprof`, and optimize only measured hot spots.
- Keep behavior identical: existing tests pass unchanged, new code paths get tests, and coverage stays where it was.
- Prefer simple changes: avoiding repeated work, caching with explicit invalidation, and better data structures.
- Reject shortcuts that are not equivalent. When a faster parser or algorithm is tempting, test parity against the full implementation across fixtures and generated inputs.
- Compare the same command on the base and the change on the same idle machine over several alternating runs, and report medians and each optimization's individual impact in the PR.
- Keep DESIGN to the resulting design, its rationale, and rejected options with reasons, not a profiling diary.

## 13. Optimize CI in a Follow-up PR

Make CI simpler first, then faster. Measure before changing anything: read per-job and per-step durations with `gh run list` and `gh api repos/<owner>/<repo>/actions/runs/<id>/jobs` across several recent runs, and find the slowest steps.

Simplify:

- Keep one workflow per concern, each setting up only the runtime and tools it needs. Fold near-duplicate workflows and jobs into one.
- Keep the choice of suites and commands in the project's scripts, such as npm scripts or Rake tasks, so a workflow step is one command that also runs locally.
- Remove steps, tools, and matrix entries that check nothing another one does not already check.
- Prefer a maintained tool to hand-written YAML. Hand-split shards, a custom cache, and a cache-warming schedule were rejected in [npm-package-release#57](https://github.com/dblock/npm-package-release/pull/57) for automatic sharding in [#59](https://github.com/dblock/npm-package-release/pull/59), which also cut the workflow from 173 lines to 60.

Speed up, in this order, and stop when CI is fast enough:

1. Remove repeated work: suites that run twice, subprocess launches that a test could avoid, and an expensive step that runs on every matrix entry when one entry covers it. Examples: [ruby-gem-release#38](https://github.com/dblock/ruby-gem-release/pull/38) and [rubocop-prose#124](https://github.com/dblock/rubocop-prose/pull/124).
2. Use the dependency caching built into the setup actions. Stacked PRs cannot read their base branch's caches, so do not judge a change by a first run that missed the cache.
3. Run tests in parallel within a job with the ecosystem's tool and a bounded number of workers. Check the slowest platform, because more workers can make Windows slower.
4. Shard only a suite that is still slow. Balance shards by recorded runtime, split test files that dominate a shard, and avoid a setup job in front of the shards.

Do not trade checks for speed:

- Keep runtime floors, operating systems, and real-artifact validation.
- Keep every scenario and assertion, including cheap regression guards. Coverage stays the same; compare covered lines before and after.
- Never cancel default-branch or release runs.

Measure and report:

- Compare the PR's own runs against its base, as medians of three to five runs or re-run attempts, with links to the runs. Single runs vary by several seconds, so compare steps, not only totals.
- Leave out queue time, and report waiting time and runner time separately. A step removed from one of two parallel jobs saves runner time but not waiting time.
- Drop changes with no measurable improvement, and say what was tried. Run risky experiments in a throwaway PR, record the result in a comment, and close it.
- Document retained CI conventions in AGENTS and CONTRIBUTING.

## 14. Review Documentation for End Users in a Follow-up PR

Review all Markdown once behavior has settled, reading README as someone installing the package for the first time.

- Lead with what the project does and why to use it. Leave raw machine output, such as a JSON result, out of the introduction.
- Keep README to what a first use needs: Installation, the smallest working setup in Usage, and the exact numbered steps from an empty project to a first result, ending with what the user should see. Say only what the reader must do, so drop remarks about what needs no action.
- Show the smallest real file instead of describing its rules, for example a five-line version file instead of a sentence listing where a version may live, and leave optional files out of it.
- Move configuration, extension points such as hooks, command and workflow reference, testing helpers, and limitations into one page per topic in `docs/`, and link each page from a `## Documentation` section in README with one line on what it covers. Point DESIGN and other documents at those pages, and record the split in AGENTS.
- Explain only the behavior users need to predict results, and clarify options users are likely to confuse with a one-line distinction and an example each.
- State requirements as exact version ranges.
- Verify every documented behavior, default, and message against the code.
- Write as if `0.1.0` were already published, so the documentation is ready on release day: drop "not published yet" caveats and use the real registry install command, while keeping the version, the CHANGELOG `(Next)` heading, and RELEASING unchanged until the release happens.
- Simplify contributor documents without losing invariants: DESIGN links to README and `docs/` for user-facing options and limitations and keeps only current design and rationale, and long paragraphs that enumerate files, invariants, or steps in CONTRIBUTING and AGENTS become lists.

Run the documentation lint, and add a changelog entry for meaningful documentation improvements.
