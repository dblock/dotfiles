---
name: trusted-publishers
description: Configure or list a RubyGems or crates.io trusted publisher (OIDC publishing from the GitHub Actions release workflow) through the registry APIs. Use when authorized to set up trusted publishing for a gem or crate, or to check which publishers one trusts.
---

# Trusted Publishers

Configure registry trusted publishers through their APIs instead of asking the user to fill in web forms. Setup needs explicit authorization, and configuration alone does not prove that OIDC publication works. For npm, use `npr trust` from npm-package-release, as the create-project skill describes.

## RubyGems

Run [publisher.rb](publisher.rb) from this skill's directory, which trusts the gem's `release.yml` workflow and `release` environment, calling the `dblock/ruby-gem-release` reusable workflow:

```bash
ruby ~/.claude/skills/trusted-publishers/publisher.rb create <gem> <otp> [<owner>/<repo>]
ruby ~/.claude/skills/trusted-publishers/publisher.rb list <gem> <otp>
```

The path is `~/.copilot/skills/trusted-publishers/publisher.rb` in Copilot CLI. The repository defaults to `dblock/<gem>`.

- Every call, including `list`, needs the user's current RubyGems MFA code, the only authentication code to ask for in chat. Prepare the command first, then ask for the code and run it immediately, because codes expire in about 30 seconds.
- After `create`, run `list` with a fresh code and report the publisher.
- The script reads a user API key with the `configure_trusted_publishers` scope for all gems from `~/.config/rubygems/trusted_publishers_key` without printing it. Never use the `~/.gem/credentials` keys, which lack this scope.
- If the key is missing or rejected, ask the user to create one with only that scope at <https://rubygems.org/profile/api_keys/new> and save it to that file with `pbpaste`, never pasting it into chat. Remind them that they can revoke it there when no longer needed.

For another workflow shape, send the same request by hand: `POST https://rubygems.org/api/v1/gems/<gem>/trusted_publishers` with the key in `Authorization`, the code in `OTP`, and a JSON body of `trusted_publisher_type: "OIDC::TrustedPublisher::GitHubAction"` and a `trusted_publisher` object with `repository_owner`, `repository_name`, `workflow_filename`, `environment`, and, for a reusable workflow, `workflow_repository_owner` and `workflow_repository_name`.

## Crates.io

Run `crates-trusted-publisher <crate> <owner>/<repo>` (in `bash/bin` in the dotfiles, linked as `~/.bin/crates-trusted-publisher`). It adds the repository's `release.yml` workflow and `release` environment unless they are already trusted, then reads the configuration back; with only `<crate>`, it lists the crate's trusted publishers. Report what it prints.

- A crate must exist before it can have a trusted publisher, so the user publishes the first version manually.
- It reads a crates.io API token with the `publish-new` and `trusted-publishing` scopes from `~/.config/crates-io/token` without printing it; do not copy that token into `~/.cargo/credentials.toml`.
- If the token is missing or rejected, ask the user to create one with only those scopes at <https://crates.io/settings/tokens/new> and save it to that file with `pbpaste` and `chmod 600`, never pasting it into chat.
