# Building your own dashboard

Read the numbers behind the dashboard in Swift, for your own pages and reports.

## Overview

``BotKit/queries(on:smallCellThreshold:)`` gives you ``BotKitQueries``: the dashboard's counts as plain values, so an app can put them on a page of its own, mix them with its other data or send them in a report, without writing SQL against the package's tables. The queries only read, add no routes, and need PostgreSQL, like the dashboard.

```swift
import SwiftlyBotKit

let zone = TimeZone(identifier: "Europe/Brussels")!
let yesterday = BotKitDay(Date(), in: zone).adding(days: -1)
let period = try BotKitPeriod.day(yesterday, in: zone)

let queries = try BotKit.queries(on: req.db)
let totals = try await queries.agentTotals(in: period, siteKey: "website")
let pages = try await queries.topPages(in: period, siteKey: "website", limit: 10)
let referrers = try await queries.dimensionCounts(.referrer, in: period, siteKey: "website",
                                                  excluding: ["(internal)"])
```

Pass the database the package's tables are in (``BotKitConfiguration/database``). A `siteKey` of `nil` covers every site.

### Periods

A ``BotKitPeriod`` is whole calendar days in a time zone, both ends included: one day with ``BotKitPeriod/day(_:in:)``, the days up to a date with ``BotKitPeriod/days(_:endingOn:in:)``, or any two dates with ``BotKitPeriod/init(from:through:in:)``. A day runs from its local midnight to the next, so it is 23 or 25 hours long when the clock changes.

Series are cut by ``BotKitPeriod/Granularity``: quarter-hours, hours, days, or the period as one bucket. Every boundary is computed in Swift and sent to PostgreSQL as an instant, exactly like the dashboard's buckets and the export's periods, so your numbers agree with both. A query is cut into at most ``BotKitPeriod/maximumBuckets`` buckets: about 38 days of quarter-hours.

### The queries

| Query | Returns |
|---|---|
| ``BotKitQueries/agentVisits(in:siteKey:by:)`` | AI agent requests per bucket, split by ``AIAgentPurpose`` |
| ``BotKitQueries/agentTotals(in:siteKey:)`` | AI agent requests by purpose and as verified, unverified and spoofed |
| ``BotKitQueries/topAgents(in:siteKey:limit:)`` | Agents with their operator, purpose, and verified and spoofed counts |
| ``BotKitQueries/referrals(in:siteKey:limit:)`` | People who arrived from an AI assistant, per assistant |
| ``BotKitQueries/pageViews(in:siteKey:by:)`` | Page reads per bucket, by people and by AI agents |
| ``BotKitQueries/pageViewCounts(in:siteKey:by:)`` | People's page views per bucket, site and path |
| ``BotKitQueries/topPages(in:siteKey:audience:limit:)`` | The most-read pages for people, AI agents or both |
| ``BotKitQueries/dimensionCounts(_:in:siteKey:perPage:excluding:limit:)`` | The top values of a ``PageViewDimension``: referring hosts, `utm_` values and so on |
| ``BotKitQueries/landingPages(in:siteKey:limit:)`` | The pages people opened first |

The page view queries need ``BotKitConfiguration/PageViews``, and the last two its dimensions; without them their tables do not exist and the query throws. Dimensions are stored per day in the zone of ``BotKitConfiguration/Dashboard/timeZone``, so use that zone for a period you rank dimensions over.

In the page view queries an AI agent's read is a successful `GET` of a page, as on the Page views tab, so it compares like for like with people. The AI agent queries count every request, `robots.txt` included, as on the AI agents tab.

### Privacy

The results follow the dashboard and the CSV export:

- No IP address, IP hash or user agent is returned by any query.
- A dimension value with fewer views than the small cell threshold (5 by default, never under 3) is not listed. Its views are added to ``BotKitQueries/Ranking/folded``, as in the dashboard's lists, so a ranking never points at a handful of readers and still adds up to ``BotKitQueries/Ranking/total``. Asked per page, a value's count on one page is folded the same way.
- Paths and landing pages are listed with their exact counts, as the dashboard lists them.

### JSON

Every result is `Codable`, so a route of your own can answer with it. Put it behind your own authorization: the package does not add one to routes it does not mount.

```swift
admin.get("stats", "ai") { req async throws -> Response in
    let period = try BotKitPeriod.days(7, endingOn: BotKitDay(Date(), in: zone), in: zone)
    let agents = try await BotKit.queries(on: req.db).topAgents(in: period)
    let response = Response()
    try response.content.encode(agents, as: .json)
    return response
}
```

## Topics

### Entry point

- ``BotKit/queries(on:smallCellThreshold:)``
- ``BotKitQueries``

### Periods

- ``BotKitPeriod``
- ``BotKitDay``
- ``BotKitQueryError``
