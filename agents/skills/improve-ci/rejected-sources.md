# Rejected Sources

These sources were read for the [playbook](playbook.md) and left out. The monthly refresh reads this list so that it does not review them again. A sweep does not need it.

- [`mastodon #27663`](https://github.com/mastodon/mastodon/pull/27663): not merged.
- [`lspctl #98`](https://github.com/spiritledsoftware/lspctl/pull/98): dropped platforms and used paid runners.
- [Composio](https://composio.dev/blog/cpumaxxing-our-ci-runners): good numbers, but on a paid 16-CPU runner.
- [CompanyCam](https://dev.to/companycam/how-we-sped-up-our-ci-pipeline-by-over-4x-4dnp): the numbers come from other CI services and mix several changes.
- [GitLab's fsync change](https://gitlab.com/gitlab-org/gitlab-foss/-/merge_requests/27295): 16% faster specs, but from 2019 and on GitLab's own CI. The newer GitHub Actions results in entry 16 replace it.
- [matklad's Rust post](https://matklad.github.io/2021/09/04/fast-rust-builds.html): sound advice, but with no before and after times.
- [ESLint cache post](https://website-26w.pages.dev/blog/2022/eslint-cache-ci): about 2 min to 6 s, but its fixed key is never refreshed.
- [`omniplay #6`](https://github.com/abulhasanatabdullah/omniplay/pull/6), [`overtree #25`](https://github.com/EdemBey/overtree/pull/25), [`OSRS-MCP #152`](https://github.com/whcas/OSRS-MCP/pull/152), [`Roamigo #30`](https://github.com/MishaOnosov/Roamigo/pull/30), [`food-for-thought #35`](https://github.com/buntec/food-for-thought/pull/35), [`astro-radar #157`](https://github.com/SergiusCommodus/astro-radar/pull/157) and [`radarvan #244`](https://github.com/f4hy/radarvan/pull/244): no CI time after the change.
- [`portareos #155`](https://github.com/portare-ch/portareos/pull/155): adds an arm64 benchmark but gives no result.
- [`DataJunction #2806`](https://github.com/DataJunction/dj/pull/2806): the description is empty.
- [`Rovara-Code #1329`](https://github.com/PrepLabsAI/Rovara-Code/pull/1329) and [`Jovie #22713`](https://github.com/JovieInc/Jovie/pull/22713): type checking caches with no like-for-like CI time.
