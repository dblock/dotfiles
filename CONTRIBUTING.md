# Contributing

## Lint

Markdown is linted with [ESLint](https://eslint.org) and [@eslint/markdown](https://github.com/eslint/markdown), checking style, spelling, broken links and fragments with [eslint-plugin-markdown-links](https://github.com/ota-meshi/eslint-plugin-markdown-links), and pages unreachable from `README.md` with [eslint-plugin-markdown-links-unlinked](https://github.com/dblock/eslint-plugin-markdown-links-unlinked). It needs the Node.js version in `.nvmrc`.

```sh
npm ci
npm run lint
```

A pre-commit hook in `.githooks` runs the lint before every commit that stages Markdown, and `scripts/setup.sh` enables it with `git config core.hooksPath .githooks`. Run `npm run lint:fix` to apply automatic fixes. Add reviewed project vocabulary to `.spellcheck.txt`. The vendored [explain-with-video](agents/skills/explain-with-video/README.md) and [git-twig](agents/skills/git-twig/SKILL.md) skills are kept verbatim, so only their structure and links are checked. Refresh git-twig with `git twig skill > agents/skills/git-twig/SKILL.md` after upgrading Twig.

## Agent Setup

Run the setup tests against a temporary home:

```sh
bash scripts/setup.test.sh
```

Setup must preserve unrelated Copilot settings and remain safe to repeat.
