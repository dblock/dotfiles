# Creating Ruby Gems

Ruby specifics for each step of the [create-project](SKILL.md) workflow. Verify current stable releases of every tool named here before using it.

## 2. Scaffold

- Layout: `lib/`, a version constant, a gemspec, Gemfile, Rakefile, and `spec/`, with RSpec and Bundler gem tasks.
- Put runtime dependencies in the gemspec and development tooling in the Gemfile, without repeating in the Gemfile what `gemspec` already provides. Include source, issues, and changelog metadata and `rubygems_mfa_required`.
- Lint with RuboCop and its RSpec and Rake plugins, plus `rubocop-prose`, `rubocop-md`, and `rubocop-spellcheck` for prose, Ruby code in Markdown, and spelling, all in the lint command from the scaffold. Follow each plugin's documented loading so the prose and embedded-Ruby checks coexist.
- Add `rubocop-github-actions` to lint the workflows in the same command, loading it as a plugin and running RuboCop over `.github/workflows`. Keep its default cops, exclude `ExplicitPermissions` for reusable `workflow_call` workflows that cannot set permissions, and enable `NameCapitalization` and `MatrixEntry` to match the shared CI conventions. Verify the current release and cop names against its README, not this list.
- Enable `Markdown/HeadingCapitalization` from `rubocop-prose` with `Style: title_case`.
- Use narrowly scoped lint exceptions with concrete reasons, not blanket cop disables.
- Ignore `.bundle/`, `Gemfile.lock`, `.rspec_status`, `coverage/`, `pkg/`, `vendor/`, and `.ruby-lsp/`.

## 6. Configure CI

Add Danger with `danger-pr-comment` and `danger-changelog` as development dependencies, verifying that each gem name resolves on RubyGems, with a Dangerfile and a PR workflow that has the permissions needed for PR comments.

- Set `comment-empty: false` on the `danger-pr-comment` comment workflow, so pull requests without findings get no comment; an existing comment is still updated when its findings clear.
- Stacked PRs target another PR's branch, and the comment workflow rejects any base other than the default branch. Pass `base-branch: '*'` to it, with a comment saying why, or every stacked PR fails the Danger Comment check.
- `danger-changelog`'s default Intridea placeholder is `* Your contribution here.`, and a dash placeholder may be normalized into an invalid `* - Your contribution here.` line. With a dash-style changelog, do not call `changelog.check!` with that parser; use a compatible format or run only the update reminder, and state which checks are enabled.
- Danger 9.6.1 fails to load with `git` 6.0.0 (`uninitialized constant Git::Base`). Check whether the upstream fix has shipped, and constrain `git` to `< 6` only while it has not.

## 7. Validate

Build the gem with `bundle exec rake build`.

## 8. Release Automation

Configure releases with [ruby-gem-release](https://github.com/dblock/ruby-gem-release).

- Add it as a development dependency, and install its standard Rake tasks with the project's version and changelog formats.
- Add `release.yml` calling its reusable workflow at the matching release tag, following its current sample for inputs, permissions, and dry runs.
- Its clean-checkout check rejects untracked files, so `.gitignore` must cover `vendor/bundle` (where Bundler installs gems in CI), `.bundle/`, and `Gemfile.lock` unless the lockfile is committed, including when adding release automation to an existing gem. Otherwise the dry run fails before any other check.
- Document the `release` environment and RubyGems Trusted Publishing setup in RELEASING, and verify the setup without publishing.
- Once authorized, configure the trusted publisher with the trusted-publishers skill.

## 10. Logo

Generate or render artwork with a Ruby script.

## 11. Benchmarks

Use [`benchmark-ips`](https://github.com/evanphx/benchmark-ips) or a verified current alternative, run with `rake bench`.
