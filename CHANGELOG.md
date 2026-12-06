# Changelog

All notable changes to this package are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added

- A public, read-only query API for dashboards and reports of your own:
  `BotKit.queries(on:smallCellThreshold:)` returns `BotKitQueries`, with
  `agentVisits`, `agentTotals`, `topAgents`, `referrals`, `pageViews`,
  `pageViewCounts`, `topPages`, `dimensionCounts` and `landingPages`, each for
  a site key (or every site) over a `BotKitPeriod` of whole local days
  (`BotKitDay`) in a time zone, cut per quarter-hour, hour, day or as one
  total. Results are `Sendable` and `Codable`. No IP address, IP hash or user
  agent is returned, and dimension values under the small cell threshold are
  folded into one count, as on the dashboard. It runs the dashboard's and the
  export's own queries, and adds no routes. See the new article *Building
  your own dashboard*.

### Fixed

- Reverting `CreateAIBotVisit` no longer fails when its table or enum types
  are already gone, as they are when `prepare` found an existing table and
  recorded the migration without creating anything. The revert now drops with
  `IF EXISTS` and removes the two enums' rows from `_fluent_enums`.
- AI bot visits are written to the database registered under the configured
  ID at the time of the write, not the one registered when
  `configureRoutes(for:config:)` ran. An app, or a test harness, that points
  that ID at another database after installing lost every row ("Could not
  record AI bot visit: shutdown"). Page view counts already worked this way.

## [0.11.0] - 2026-09-27

### Changed

- The dashboard's default title is now **Analytics**, not "AI bot traffic",
  since it shows people's page views and time on page as well as AI agents.
  It is the heading, the browser tab title and the sign-in logo's fallback
  alt text. To keep the old title, set `dashboard.title = "AI bot traffic"`.

## [0.10.0] - 2026-09-27

### Added

- Time on page: `pageViews.timeOnPage` serves a script at `/_botkit/time.js`
  that posts, once per page, the whole seconds it stayed visible to
  `/_botkit/time`. Kept only from a browser, same-site, and for a page counted
  in the last two days, capped at 30 minutes, and stored as counts and summed
  seconds per site, day, page and duration band in a new table,
  `page_view_durations`, registered with the page view tables. The Page views
  tab shows the average, the median band, the share under ten seconds, the
  spread over the bands and each most-read page's average.
- The Page views tab has two rows of tiles, people and AI agents, whichever
  audience is chosen: page views, per hour or day, unique pages, time on page
  and arrivals from AI assistants; AI agent reads, unique IP addresses,
  distinct agents, reads per hour or day and unique pages. Each count shows
  its change against the previous period of the same length, or nothing when
  counting began inside it.
- With dimensions on, the Page views tab lists the top referrers, countries
  and landing pages. Values under `smallCellThreshold` are folded together.
- `BotKitConfigurationError.invalidTimeOnPagePath` for a beacon path that
  cannot be mounted.

### Fixed

- A bar row whose value is zero no longer draws a sliver of bar.

## [0.9.2] - 2026-09-27

### Fixed

- Builds on Linux against swift-crypto 3.x. `BotSigner` stored a
  `SymmetricKey`, which is `Sendable` in CryptoKit and swift-crypto 4 but not
  in swift-crypto 3, so an app whose other dependencies hold swift-crypto
  below 4 failed to compile with "stored property 'key' of
  'Sendable'-conforming struct 'BotSigner' has non-Sendable type
  'SymmetricKey'". It now stores the secret's bytes.

## [0.9.1] - 2026-09-26

### Fixed

- **Section** in the Color by menu counts a section's own index page in its
  section: `/insights` and `/insights/` both belong to `/insights/`, where
  `/insights` used to be a section of its own.

## [0.9.0] - 2026-09-26

### Added

- Page view dimensions: `pageViews.dimensions` breaks each counted view down
  by 13 coarse values (country, referring host, previous page, four `utm_`
  tags, device type, browser and version, OS and version, language), derived
  in memory and stored only as per-day counts in two new tables,
  `page_view_dimension_counts` and `page_view_pair_counts`. The country comes
  from a local table built by `Scripts/update-country-database.py`
  (`CountryLookup`, `countryDatabasePath`); the IP never leaves the process.
  Apps that register migrations themselves pass `pageViewDimensions: true` to
  `BotKit.configure(for:database:pageViews:pageViewDimensions:)`.
- A "Color by" menu on the Page views chart (`?color=`): stacks every bar by
  page, section or any dimension in a 24-colour palette, lists each value's
  total for the period in its colour, and splits each most-read page the
  same way. Values under `dimensions.smallCellThreshold` (default 5), and
  views without a value, are counted in Other.

## [0.8.0] - 2026-09-26

### Added

- A sign-in logo per site: `dashboard.signInPage.siteLogos`, keyed by what
  `siteKey` returns, replaces `logo` on the site the sign-in page is opened
  on. The alt text defaults to that site's name. With `sites` configured, a
  key that is not one of them throws `unknownSignInLogoSite` at install.
- A dark-mode logo: `SignInLogo.image(url:altText:darkURL:)` shows `darkURL`
  when the visitor's system is dark. Every absolute logo URL, per site and
  dark, has its origin added to `img-src`.

### Changed

- **Breaking:** `SignInLogo.image` has a third associated value, `darkURL`.
  Building one is unchanged; a `switch` that binds `.image(let url, let alt)`
  needs a third binding, such as `.image(let url, let alt, _)`.

## [0.7.0] - 2026-09-26

### Changed

- The dashboard, page views and export are drawn in the time zone of the
  browser viewing them, not the configured one: charts, buckets, the
  "generated" time and custom export dates. A few lines of inline script
  store the browser's IANA zone in a `<sessionCookieName>_tz` cookie scoped
  to the dashboard path. Without script, or for a zone the host does not
  know, `dashboard.timeZone` is used as before, and the caption names the
  zone actually used.
- **The `Content-Security-Policy` now has a `script-src`** allowing that one
  script by its SHA-256 hash, and nothing else.

## [0.6.0] - 2026-09-26

### Added

- An "Export" tab at `<path>/export/` that downloads the recorded data as
  CSV. Choose the period (24 hours, 7, 30 or 90 days, or custom dates as
  whole local days), the level of detail (raw rows, per day, per ISO week,
  per month, or totals), what to include (AI agents, AI referrals, people)
  and the breakdown (site, page, agent and operator, purpose, verification,
  referring assistant). Every line carries an `audience` column. IP hashes
  and user agents are never exported, values a spreadsheet would run as a
  formula are escaped, and raw exports are streamed. No configuration: it is
  there whenever the dashboard is.

### Changed

- The dashboard's tabs are always shown, since Export exists even with page
  views off.

## [0.5.0] - 2026-09-26

### Added

- Hover (or tap) popovers on the dashboard's charts. Over-time columns show
  the bucket's day or hour, each segment with its count and share, and a
  total; bar rows show the details behind the bar (people and AI agents per
  page, user-triggered against crawled, verified and spoofed per agent).
  CSS only, since the dashboard's content security policy allows no script.

## [0.4.0] - 2026-09-26

### Added

- An audience filter on the "Page views" tab: People, AI agents (successful
  page requests only) or Combined, which stacks both in the chart and in each
  page's bar. When counting began inside the window, the chart says so and
  the people average covers only the time since.

## [0.3.0] - 2026-09-26

### Added

- A logo above the dashboard's sign-in form, the SwiftlyBotKit logo by
  default (embedded, nothing to host), and configurable sign-in colours:
  `dashboard.signInPage` (`SignInPage`, `SignInLogo`, `SignInColors`), with
  optional separate dark-mode colours. Unsafe colours or logo URLs throw
  `invalidSignInColor` / `invalidSignInLogo` at install.

## [0.2.1] - 2026-09-26

### Fixed

- Signing in to the dashboard from a browser failed with 403 ("Cross-site
  requests to the dashboard are refused"). The dashboard sent
  `Referrer-Policy: no-referrer`, under which browsers send `Origin: null` on
  the sign-in form, and the cross-site check refused that. `Sec-Fetch-Site`,
  when present, now decides on its own (only `same-origin` and `none` pass,
  so `same-site` is now refused too), and the policy is `same-origin`, which
  still sends no referrer to other sites.

## [0.2.0] - 2026-09-26

### Added

- Optional anonymous page views (`BotKitConfiguration.pageViews`, off by
  default). Each successful HTML page served to a browser adds one to a
  counter for its site, path and quarter-hour in a new `page_view_counts`
  table; no cookie, IP address, IP hash, user agent or referrer is stored.
  Counts are summed in memory and written every ten seconds and at shutdown.
  The dashboard gains a "Page views" tab at `<path>/pages/`, with the AI
  agent requests for each page beside its views.
- `BotKit.configure(for:database:pageViews:)` registers the page view table
  when `pageViews` is `true`; `install(on:config:)` does so from the
  configuration.
- `BotKitConfigurationError.pageViewsNotMigrated`, thrown when page views are
  enabled but their table was not registered.

## [0.1.2] - 2026-09-25

### Fixed

- The tutorials page is now published at `tutorials/meetswiftlybotkit`, the
  address the README links to. DocC names the page after its file, which was
  `TableOfContents.tutorial`.

## [0.1.1] - 2026-09-24

### Fixed

- The migration's name is now pinned to `SwiftlyBotKit.CreateAIBotVisit`
  instead of Fluent's module-derived default, and it skips an existing
  `ai_bot_visits` table. An app that migrated under the package's earlier
  module name (`BotKit.CreateAIBotVisit`) would otherwise try to create the
  table again after upgrading and fail to boot.

## [0.1.0] - 2026-09-24

Initial public release.

### Added

- `BotKit.install(on:config:)`, plus `BotKit.configure(for:database:)` and
  `BotKit.configureRoutes(for:config:)` for apps that register migrations and
  routes separately.
- Tracking middleware that classifies every request without delaying the
  response and records AI agent visits and AI assistant referrals to
  PostgreSQL through Fluent.
- `BotKitTimeZone`, one case per canonical IANA time zone (`.americaNewYork`,
  `.europeBrussels`, ...), for `dashboard.timeZone`, generated from
  `zone.tab`. Legacy names (`.asiaCalcutta`, `.europeKiev`, ...) are
  deprecated aliases of the canonical case, `init(identifier:)` maps legacy
  names to it, and `isAvailable` tells whether the host's tz database has the
  zone (if not, it is drawn in UTC).
- `BotKitConfiguration.database`: the table lives in the app's own
  PostgreSQL database by default; another registered database can be chosen.
- Built-in catalog of 167 AI agents (`AIAgentCatalog`), generated from
  ai-robots-txt/ai.robots.txt. Tokens match as whole words, longest first,
  then custom before built-in, then earliest in the header, in one linear
  pass over the header (about 2 µs for an ordinary browser user agent).
- Purpose classification (`AIAgentPurpose`): `training`, `aiSearch`,
  `userTriggered`, `agent` and `scraper`.
- IP range verification (`BotVerification`) against the feeds published by
  OpenAI, Anthropic and Perplexity (`CrawlerRangeFeed.defaults`), with
  `verified`, `unverified` and `spoofed` stored separately and ranges
  refreshed in the background.
- AI assistant referral detection for 13 assistant hosts and 6 Android
  apps (`android-app://` referrers) in `LLMReferrer.builtInPlatforms`.
- `ClientIPStrategy` with `.lastForwardedFor` (default),
  `.forwardedFor(trustedProxies:)`, `.remoteAddress` and `.custom`.
- Keyed hashing of client IP addresses; raw addresses are never stored.
- Password-protected, server-rendered dashboard at `/admin/ai-bots` with
  summary tiles, a stacked time series, top agents, top pages, AI referrals,
  24h/7d/30d/90d filters and a multi-site switcher (`BotDashboardSite`).
- Signed, stateless session cookies and in-memory failed sign-in throttling.
- `BotKitConfigurationError`, thrown by `configureRoutes` and `install` for
  a configuration that cannot work: an invalid dashboard path, a session
  cookie name that is not an RFC 6265 token, a site keyed `all`, or a second
  installation on the same application.
- `recording.maximumPendingWrites` (default 256) caps recording writes in
  flight; beyond it, visits are dropped with a sampled warning.
- `LoginLimit.globalMaximumFailures` (default 50) makes the process-wide
  sign-in ceiling configurable.
- `BotKitConfiguration.reservedAllSitesKey`.

### Fixed

- Requests that end in a thrown error (an unrouted 404, an `Abort`) are
  recorded with the status the error becomes, instead of not at all.
- Agent matching no longer scans every token against the whole header: an
  80 KB user agent cost about a quarter of a second on the event loop.
- Ties between equally long tokens no longer depend on list order, so the
  real GPTBot header is `GPTBot` (not `OpenAI`), also when `GPTBot` is
  reclassified with a custom agent.
- Short tokens no longer match inside other words or ordinary software:
  `Baiduspider`, Sogou and Screaming Frog are not the `Spider` agent, and VS
  Code is not the `Code` agent.
- The catalog generator strips version suffixes (`MistralAI-User/1.0`),
  merges case-insensitive duplicates (`meta-externalagent`) and drops
  user-agent-generic tokens (`Spider`, `Code`); `--from-existing` re-applies
  this without fetching. `MistralAI-User` is now `userTriggered`.
- Stored strings are cut at 512 Unicode scalars on a character boundary
  (combining marks could make them unbounded) and have NUL removed, which
  PostgreSQL rejects.
- Referrers: a scheme-less `Referer` is read only up to its host, a trailing
  dot on the host is ignored, a leading dot on a custom suffix is ignored and
  an empty custom suffix matches nothing.
- The dashboard path is excluded on a segment boundary (`/admin/ai-botsnet/`
  is recorded) and after collapsing repeated slashes (`//admin/ai-bots/` is
  not). A percent-encoded asset extension (`/logo%2Epng`) counts as an asset.

- Dashboard buckets are local wall-clock hours and days computed entirely in
  Swift; PostgreSQL only sorts rows between the boundaries (`width_bucket`)
  and is never sent the zone name. Before, the two sides could disagree at
  DST changes: in zones that change at midnight (Cairo, Santiago) the last
  bucket went missing and rows were dropped from the chart, and Lord Howe's
  30-minute change emptied the 24h view. A repeated hour when clocks go back
  is now one bucket.
- Legacy zone names that Debian-based PostgreSQL images reject
  (`Asia/Calcutta`, `Europe/Kiev` and ten more) made the dashboard answer 500.
- A fixed-offset `.custom(TimeZone(secondsFromGMT:))` zone emptied the chart:
  PostgreSQL read `GMT+0100` as 100 hours west of UTC. It now works.
- The migration runs in a transaction, so one that fails halfway can be
  retried instead of tripping over the enum type it had already created.
- IP verification: a feed that fails is retried with exponential back-off
  (1 minute doubling to 15), including one that failed at boot, instead of
  being refetched on every hit or waiting the full refresh interval. Feed
  fetches have a ten-second deadline and a 2 MiB size limit.
- Two feeds naming the same agent are combined instead of the second
  replacing the first.
- Feed entries decode one by one: a mistyped entry no longer discards the
  whole feed, and an entry with both `ipv4Prefix` and `ipv6Prefix` keeps
  both.
- `X-Forwarded-For` entries with a port or brackets (`1.2.3.4:5678`,
  `[2600::5]:443`, `[2600::5]`) are read as the bare address, so a genuine
  crawler behind such a proxy is no longer filed as spoofed.
- Address parsing is identical on Darwin and Linux: IPv4 octets with leading
  zeros, zone ids, NUL and other stray characters are rejected before
  `inet_pton`.
- `BotKitConfigValue.resolve()` trims surrounding whitespace and newlines;
  a whitespace-only value counts as unset.
- Duplicate `dateRanges` render one pill each; duplicate site keys are
  logged and offered once.
- `configureRoutes` no longer reads `app.client`, which froze the app's
  HTTP client configuration at install time; the client is resolved at the
  first feed fetch, and never with verification off.
- A bot row with a NULL purpose, written by something other than this
  package, was counted in the tiles but missing from the chart. It is now
  charted as `scraper`, the catalog's fallback.

### Changed

- The dashboard path is validated: the root `/`, route syntax (`:x`, `*`,
  `**`), `.` and `..` segments and anything but letters, digits, `-`, `.`,
  `_` and `~` throw. Segments are registered as literal route constants.
- Installing twice (`install` twice, `configureRoutes` twice, or `configure`
  followed by `install`) throws instead of registering the migration or the
  middleware a second time. A second `configure` logs an error and does
  nothing.
- `openai.com`, `claude.com` and `x.ai` are no longer built-in referrer
  hosts: they are company and developer-documentation sites, not assistants.

### Security

- Dashboard sessions are bound to a fingerprint of the dashboard username and
  password, so changing the password signs every session out. This changes the
  token format: sessions issued by pre-release builds are invalidated once and
  their owners must sign in again.
- Session tokens are accepted only in their canonical encoding (digits only,
  no sign or leading zeros).
- Sign-in throttling reserves the attempt before the password is checked, in
  one step with the limit check, so concurrent guesses cannot exceed the
  limit; groups IPv6 clients by /64; falls back to the socket peer address
  when the client IP strategy yields none; sweeps expired entries and caps
  the number of tracked clients.
- A process-wide ceiling of 50 failed sign-ins per window, on top of the
  per-client limit. When it trips, every sign-in is refused until the window
  passes, and a `critical` line is logged.
- Sign-in and sign-out refuse cross-site requests (`Sec-Fetch-Site:
  cross-site`, or an `Origin` that does not match `Host`) with 403.
- Every dashboard response, including the sign-in and sign-out redirects,
  sends `Cache-Control: no-store`, `X-Frame-Options: DENY`,
  `X-Content-Type-Options: nosniff`, `Referrer-Policy: no-referrer` and a
  script-free `Content-Security-Policy`.
- The session cookie's `Path` is the dashboard path instead of `/`. Sign-in
  and sign-out also expire a same-named `Path=/` cookie left by earlier
  builds, and a valid token is accepted whichever same-named cookie carries
  it.
- Range feed prefixes broader than an IPv4 `/8` or an IPv6 `/16` are
  ignored and logged once per feed.
- The docs now state plainly that an app exposed directly must use
  `ClientIPStrategy.remoteAddress`; the default `.lastForwardedFor` assumes
  one appending proxy.
- A signing secret shorter than 32 bytes is logged as a warning.
- A username or password that is only whitespace no longer mounts the
  dashboard.
- Successful sign-ins are logged at `info`, with the keyed hash of the client
  address.
- A signed-in dashboard request with no database registered answers 503
  instead of crashing.
- `BotKitConfiguration` with `recording`, `detection`, `verification` and
  `dashboard` groups, and `BotKitConfigValue` for values read from the
  environment or set in code.
- Custom agents and referrer hosts, including reclassification of built-in
  agents.
- `Scripts/generate-ai-agent-catalog.py` to regenerate the catalog.

[Unreleased]: https://github.com/Swiftly-Developed/SwiftlyBotKit/compare/0.11.0...HEAD
[0.11.0]: https://github.com/Swiftly-Developed/SwiftlyBotKit/compare/0.10.0...0.11.0
[0.10.0]: https://github.com/Swiftly-Developed/SwiftlyBotKit/compare/0.9.2...0.10.0
[0.9.2]: https://github.com/Swiftly-Developed/SwiftlyBotKit/compare/0.9.1...0.9.2
[0.9.1]: https://github.com/Swiftly-Developed/SwiftlyBotKit/compare/0.9.0...0.9.1
[0.9.0]: https://github.com/Swiftly-Developed/SwiftlyBotKit/compare/0.8.0...0.9.0
[0.8.0]: https://github.com/Swiftly-Developed/SwiftlyBotKit/compare/0.7.0...0.8.0
[0.7.0]: https://github.com/Swiftly-Developed/SwiftlyBotKit/compare/0.6.0...0.7.0
[0.6.0]: https://github.com/Swiftly-Developed/SwiftlyBotKit/compare/0.5.0...0.6.0
[0.5.0]: https://github.com/Swiftly-Developed/SwiftlyBotKit/compare/0.4.0...0.5.0
[0.4.0]: https://github.com/Swiftly-Developed/SwiftlyBotKit/compare/0.3.0...0.4.0
[0.3.0]: https://github.com/Swiftly-Developed/SwiftlyBotKit/compare/0.2.1...0.3.0
[0.2.1]: https://github.com/Swiftly-Developed/SwiftlyBotKit/compare/0.2.0...0.2.1
[0.2.0]: https://github.com/Swiftly-Developed/SwiftlyBotKit/compare/0.1.2...0.2.0
[0.1.2]: https://github.com/Swiftly-Developed/SwiftlyBotKit/compare/0.1.1...0.1.2
[0.1.1]: https://github.com/Swiftly-Developed/SwiftlyBotKit/compare/0.1.0...0.1.1
[0.1.0]: https://github.com/Swiftly-Developed/SwiftlyBotKit/releases/tag/0.1.0
