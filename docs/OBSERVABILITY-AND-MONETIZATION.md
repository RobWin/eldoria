# Observability, resilience and monetization concept

Status: research draft, 2026-12-21; gameplay hooks added 2026-12-22 (see section 5a). Most of the rest is not implemented. Purchases stay disabled (ADR-0018) and save writes stay OFF until #12 and the recovery/authority tests pass. Figures come from create.roblox.com docs fetched through a summarizing tool; re-check numbers marked **(verify)** before they go into code or a business plan.

## 1. Current state in the repo

- `AnalyticsService` is wrapped by `TelemetryAdapter` and wired by `EldoriaTelemetry.server.luau` (see section 5a). `ConfigService` is wrapped by `LiveConfig` (five tuned keys, ADR 0023 amendment 4; fake port in Lune only, nothing published). No `MarketplaceService`, `ProcessReceipt` or error-reporting code exists in `src/`. Otherwise only ad hoc `warn`/`print`.
- Pure, unwired modules: `PolicyGate`, `ProductCatalog`, `ReceiptLedger`.
- The expedition/extraction loop (run ID, Preparing/Deployed/Extracting/Dead) does not exist in `src/` yet (docs/EXPEDITION-DESIGN.md, A1). A server-side death hook exists and emits `PlayerDeath` (section 5a); run-level metrics (Run funnel, `RunEnded`) still need the expedition state transitions.
- Docs already ask for it: ARCHITECTURE.md:41 (post-commit analytics, telemetry failure must not invalidate gameplay), SOLUTION-STRATEGY.md:27, FR-119 (economy instrumentation), FR-120 (ConfigService), FR-054, GAME-ARCHITECTURE-PATTERNS.md:25 (`src/server/infrastructure/telemetry/`, target only).
- Gap: no ADR, FR or QR covers crash reporting, alerting or operational runbooks. Proposal: one ADR "Observability and live-ops" plus FR/QR entries (IDs assigned via sys42, not here).

## 2. What Roblox gives for free

| Need | Feature | Notes |
| --- | --- | --- |
| Script errors | Creator Hub > Monitoring > Error Report | Server and client, stack traces, filter by version ("new since version"). 100 ignore/group rules, 500 unique errors + 500 warnings, counts reset every 6 h. Strip IDs/coordinates from messages or grouping breaks. |
| Server crashes | Monitoring > Crashes | Server only. Splits out-of-memory (ours) from platform crashes (Roblox). OOM comes with memory snapshots (treemap, CSV export). |
| Client crash rate, FPS, memory, server CPU/memory, CCU, session time, DataStore usage | Performance dashboards + **Alerts** | Alerts: static threshold or % change vs. previous hour/day/week; severity critical/medium/low; breakdown and filters (version, OS, platform). Max 20 alerts, needs 100+ DAU, duration 1-10 consecutive evaluations. |
| Alert delivery | Webhook (Configurations > Webhooks) | HTTP POST JSON, optional secret. Slack, Discord, PagerDuty named as targets. No e-mail documented. Payload schema and signature are undocumented **(verify with a test alert)**. |
| Player behaviour | Analytics Dashboard | Retention (with percentile benchmarks vs. similar games), engagement, acquisition, demographics, feedback, monetization (revenue, ARPPU, ARPDAU, conversion, payer segments, downloadable sales data). Eligibility: more than 10 DAU and 10 play hours for 7 days. |
| Custom analysis | Explore | Charts from standard metrics and custom events; calculated metrics, period comparison, CSV export. |
| Automatic findings | Insights | Overview insights from 100 DAU; weekly/monthly AI reports from 1,000 DAU. Can be wrong. |

Hard limits that shape the design:

- Alerts cannot fire on custom events or revenue. Business-metric alerts need our own path (section 4).
- Custom-event charts take up to 24 h; the "View Events" stream is near real time (~1 min).
- Analytics only record from the **server** in **published** experiences. Studio playtests record nothing.
- Rate limit across all event types: `120 + 20 * CCU` requests per minute; excess is dropped silently. Batch high-frequency counters.
- Caps: 100 custom event names, 10 funnels (100 steps each), economy currencies 5 in the dashboard per one page and 10 per another **(plan for 5)**, 3 custom fields (`CustomField01-03`, string values only), 8,000 distinct field-value combinations, 20 visible transactionTypes, 100 visible itemSkus.

## 3. Resilience checklist

Native Roblox features first (REUSE-STRATEGY.md); no new framework.

1. **Persistence** (blocked on #12): `UpdateAsync` only, `pcall` + exponential backoff for transient codes (404, 501, 503-505), verify after a failed write (it may have landed), session lock via JobId in the record, check `GetRequestBudgetForRequestType` before bursts, queue of at most 30 requests per key. Budgets: reads `300+40*users`/min, writes `300+20*users`/min.
2. **Shutdown:** one `BindToClose` that flushes pending saves and receipts, bounded in time (about 30 s per DevForum **(verify)**). "Restart servers for updates" under Server Management controls whether old servers keep running after a publish.
3. **Telemetry never gates gameplay:** log after the commit, in `pcall`, never in frame callbacks, never with player-identifying payloads in custom fields.
4. **Kill switches and tunables via ConfigService** (FR-120): feature flags for extraction entry, trading, shop, loot tables; economy prices and drop rates. Server only, `pcall` on first load with safe defaults, `Refresh()` between runs rather than mid-run. Publish takes up to 5 min, or use the 15-min gradual rollout. 100 keys max.
5. **Teleports:** handle `TeleportInitFailed` (player, result, message); keep the player in a safe state and offer retry. Reserved-server APIs are marked deprecated; check the current replacement before building run instances **(verify)**.
6. **External HTTP** (only if we add a business-alert webhook): `pcall`, check `Success`/`StatusCode`, tolerate failure, stay far below the rate limit **(limit unverified)**.
7. **Rollout discipline:** publish to a staging place first, watch Error Report "new since version" and the alerts for one soak period, then promote. Never publish production automatically (AGENTS.md).
8. **Receipts:** `ProcessReceipt` must be idempotent and return `PurchaseGranted` only after the durable grant (existing `ReceiptLedger` design).

## 4. Alerting plan

Roblox alerts (webhook to Discord/Slack, start with Discord):

| Alert | Metric | Condition | Severity |
| --- | --- | --- | --- |
| Client crash spike | client crash rate | above 7-day baseline + margin, or +50 % vs. previous day | critical |
| Server OOM | unexpected out-of-memory exits | above 0 sustained | critical |
| Server memory | server memory | above 80 % of limit for several evaluations | medium |
| Server frame rate / CPU | server FPS / CPU time | below / above baseline for 5+ min | medium |
| DataStore pressure | data store usage | near budget | critical once saves are enabled |
| CCU drop | concurrent users | -40 % vs. same hour last week | medium |
| Session time drop | session time | -25 % vs. previous week | low |

Set thresholds only after 7-14 days of history (Roblox recommendation). Alerts need 100+ DAU, so before launch there is nothing to alert on: use the Error Report manually.

Business and gameplay alerts (not available natively): emit a small server-side health counter as a custom event, and optionally run a scheduled job that exports Explore/Open Cloud data and posts to the same Discord webhook. Candidates: run-start failures, extraction-commit failures, receipt grant failures, rejected-action spikes (exploit signal). Treat this as a later slice with its own reuse decision.

## 5. Event taxonomy for an extraction game

Rule from the skill: one trigger, one primary event; priority Economy > Funnel > Custom. Do not duplicate built-in metrics (DAU, retention, revenue, ARPPU). All calls server-side, after the committed outcome, behind one telemetry module with explicit `init` (no `require` side effects; the skill's scaffold starts loops on require, which our rules forbid).

**Onboarding funnel** (`LogOnboardingFunnelStepEvent`, one per player): Player Joined, Tutorial Started, first loot picked up, first enemy defeated, first run completed, first extraction success. Avoid engine lifecycle steps (CharacterAdded, Streaming Ready).

**Run funnel** (`LogFunnelStepEvent`, funnelName `Run`, sessionId = `userId:runId`): Run Prepared (loadout chosen), Deployed, First Loot, First Combat, Extraction Started, Run Ended. Final outcome goes into a custom field on the last step (`Extracted` / `Died` / `Disconnected` / `Timeout`).

**Shop funnel** (`ShopCheckout`, GUID per open): Opened, Viewed Item, Confirm Prompt, Purchase Complete.

**Economy events** (`LogEconomyEvent`, amount always positive, `endingBalance` after the write, itemSku set):
- Currencies (max 5): `Gold` (soft; log bought gold as its own currency, separate from earned gold, ADR 0018 amendment 2026-12-25), `Robux` bundle grants as Source/IAP with the product ID as sku, optionally `Materials`, `Tokens`.
- Sources: Gameplay (loot sold, quest, extraction reward), TimedReward, Onboarding, IAP.
- Sinks: Shop (vendor), Gameplay (repair, craft, enchant, stash slot), ContextualPurchase (insurance, re-deploy).

**Custom events** (names kept few, detail in fields; at most 100 names):

| Event | Value | CustomField01 | CustomField02 | CustomField03 |
| --- | --- | --- | --- | --- |
| `RunEnded` | duration (s) | outcome | map/zone | loadout tier |
| `PlayerDeath` | 1 | cause (PvE enemy, PvP, environment, hunger) | zone | gear value bucket |
| `LootBanked` | item value | rarity | source (chest, enemy, player) | zone |
| `GearLost` | item value | rarity | cause | zone |
| `FeatureOpened` | 1 | feature (stash, craft, repair, shop, map) | | |
| `ActionRejected` | 1 | action | reason | |
| `SessionIssue` | 1 | type (reconnect, idle timeout, teleport failed, save retry) | | |

Value-bucket fields instead of raw numbers keep the 8,000-combination cap safe.

## 5a. What is actually emitted (2026-12-22)

Hooks sit in `src/server/EldoriaServer.server.luau`, after the authoritative commit, behind `TelemetryHub` (BB-070, ADR 0023 amendment 3):

| Fact | Call | Value | CustomField01 | CustomField02 |
| --- | --- | --- | --- | --- |
| Player joined | onboarding funnel step 1 "Player Joined", once per player | | | |
| Player died | custom `PlayerDeath` | 1 | | |
| Enemy killed by a player | counter `EnemyKilled` | 1 | enemy template | |
| Harvest hit with yield | counter `ItemHarvested` | granted | item id | |
| Craft success | counter `ItemCrafted` | 1 | recipe id | |
| Item consumed | counter `ItemConsumed` | 1 | item id | |
| Loot placed | counter `LootGranted` | amount really placed | item id | `Enemy`, `Grant` (world grant bridge) or `StarterChest` |

Counters are summed per (player, event, fields) and sent on flush (every 30 s, on leave, on shutdown). They share the 60 events per minute budget with every other call; a flush over the budget drops batches and counts them.

Open items: `GearLost`, economy events and the Run funnel are not emitted. The death cause is not tracked (no cause field). Ground bag pickups are not counted as loot.

End-to-end test steps:

0. Get this branch's code into Studio with Rojo in a TEST COPY of the place (never overwrite the published original, never the live game): save a copy of the place, run `rojo serve default.project.json` from this branch and connect the Rojo plugin in the copy.
1. Studio playtest (F5): the server output prints one line per event that reached the adapter, for example `[Telemetry] (Studio, not recorded in dashboard) custom EnemyKilled value=1 CustomField01=Goblin`. Studio does not record events in the dashboard. A printed line proves the event passed validation, budget and flush and reached the adapter; it does not prove that Roblox accepted it. Counters are sums and only appear on flush (up to 30 s, on leave, on shutdown). Rejected or dropped events print nothing.
2. For the real dashboard, publish that test copy as a NEW private experience (never the live game or the published original), join it with the Roblox client, play (join, harvest, craft, fight, die), and wait. Open Creator Hub > Analytics > View Events. Charts can lag by up to 24 hours.
3. Automatic coverage: `lune run tests/run.luau` runs the pipeline against a fake service; it cannot prove that Roblox accepts the calls.

## 6. Metrics that drive decisions

**Core loop health** (Explore + run funnel):
- Run starts per DAU per day; share of sessions with at least one run; time from join to first run.
- Extraction rate (extracted / started), overall and per zone, loadout tier and new vs. veteran.
- Death causes and "gear value lost per death"; time-to-death; where in the run players quit (funnel drop-off).
- Median run length and loot banked per run (economy inflation check: net flow of `Gold`).

**Retention and engagement** (built-in): D1/D7/D30 against benchmarks, session length, sessions per DAU, play-through rate.

**Onboarding:** FTUE funnel drop-off per step; first-run extraction rate (a very low rate means the first run is too punishing).

**Economy balance:** source vs. sink per currency, average wallet balance, top sources and sinks, repair/craft usage, items piling in stashes (sink too small).

**Quality:** crash rate, OOM exits, server FPS, error counts per version, rejected-action rate, receipt grant failures.

**Monetization** (built-in plus our events): revenue, payer conversion, ARPPU, ARPDAU, payer segments, time from join to first purchase, shop funnel conversion, revenue per product, repeat purchase rate, share of revenue from top 15 % payers (whale dependence), refund/chargeback signals in sales data.

Decision examples:
- Extraction rate under about 30 % in the first zone and D1 falling: lower early-run lethality or add a safer tier.
- Gold sinks far below sources: inflation; add repair costs, stash expansion, vendor taxes.
- Shop funnel drops at "Confirm Prompt": price or clarity problem; test via ConfigService experiment.

## 7. Ways to earn Robux (and keep players)

Facts first: creators earn about 70 % of Robux spent in-experience **(verify; sources conflict)**. DevEx pays about $0.0038 per Robux since September 2025, minimum 30,000 earned Robux and age 13+. A higher rate (reported $0.0054) may apply to qualifying 18+ experiences with verified adults **(verify on the DevEx page)**. ADR-0018 records that Engagement-Based Payouts are discontinued and that Creator Rewards revenue must not be assumed; do not plan around Premium payouts. Related decision: [ADR 0023](adr/0023-observability-and-live-ops.md).

Tools: game passes, developer products, subscriptions, paid access, private servers, immersive ads, regional pricing, price optimization (or managed pricing).

Fit for extraction/combat (the pattern list is **our proposal, not sourced from Roblox**; no source on top extraction games' monetization was found):

1. **Cosmetics** (weapon skins, armor looks, emotes, stash/hideout themes): highest fit, no balance risk. Needs a visual-vs-gameplay split in item definitions.
2. **Convenience:** extra stash slots, extra loadout presets, faster crafting/repair queues, run-insurance for one item. Keep the free path complete.
3. **Subscription** ("Founder"/"Season pass"): stash slots, cosmetic track, small soft-currency stipend. Predictable revenue; needs retention to pay off.
4. **Private servers / co-op squads:** low effort, attractive to friend groups.
5. **Developer products:** bought-gold bundles (Source/IAP; one-way, see ADR 0018 amendment 2026-12-25), revive or re-deploy tokens (ContextualPurchase). Watch pay-to-win perception: sources cite roughly 30 % drop-off from perceived pay-to-win (unreliable claim).
6. **Immersive ads:** consider later, never as the way to reward random items (prohibited).

Rules and guardrails:
- Paid random items (loot boxes, keys, re-rolls, luck boosts, pity): show every outcome and its odds, summing to 100 %, before purchase; check `PolicyService` per player (`ArePaidRandomItemsRestricted`, `IsPaidItemTradingAllowed`); offer an alternative to restricted users. `PolicyGate` already models this. Prefer direct purchase of cosmetics over random drops.
- Do not sell direct power in a competitive extraction setting. Gear tied to run risk should be earned; sell time and appearance.
- Server-authoritative grants and idempotent receipts; never enable durable trading or purchases before #12 and recovery tests.
- Use experiments (ConfigService, 14-60 days, max 2 variants + control, goal metrics: D1/D7 retention, payer conversion, ARPU, ARPPU) to test prices, bundle sizes and shop layout instead of guessing. Needs enough DAU for the minimum detectable effect.
- Regional pricing / price optimization: enable once there is payer volume.

## 8. Rollout order

1. ADR + FR/QR for observability (docs only).
2. Telemetry module skeleton behind explicit init, with fake-clock/fake-service tests in `tests/shared` (Lune). Pure event builders (validate names, enums, string fields, caps) separate from the thin `AnalyticsService` adapter.
   Status: pure core in `src/server/TelemetryEvents.luau` and `src/server/Telemetry.luau` (BB-060); adapter `src/server/TelemetryAdapter.luau`, lifecycle `src/server/TelemetryRoot.luau` and composition-root script `src/server/EldoriaTelemetry.server.luau` (BB-065, ADR 0023 amendment 2). Adapter and root are tested with fakes in Lune only; the root script was not executed in Lune or Studio, no real `AnalyticsService` call was verified. Gameplay hooks were added later (section 5a, ADR 0023 amendment 3).
3. Run lifecycle (expedition loop) emits Run funnel and `RunEnded`/`PlayerDeath`. `PlayerDeath` is emitted (section 5a); the Run funnel and `RunEnded` are blocked until the expedition loop is wired.
4. Economy events at the single inventory/currency authority, after commit.
5. ConfigService kill switches for risky features; document the incident runbook (who flips what, how to roll back a config).
6. Webhook + alerts in Creator Hub once the experience is published and has 100+ DAU; verify the payload with a test alert.
7. Monetization events and shop funnel when purchases are approved (ADR-0018 change).
8. First Explore dashboards and a weekly metric review.

## 9. Open questions (verify before relying)

- Currency cap in dashboard (5 vs. 10); name and value length limits for events and fields.
- Webhook payload schema and secret signing.
- Whether `LogService` output can feed the Error Report; current official `BindToClose` time limit; HttpService and MessagingService limits.
- TeleportService retry guidance and replacement for deprecated reserved-server APIs.
- Exact creator revenue share and eligibility for the higher DevEx rate.
- Premium engagement payout formula.
- Contents of branch `feat/issue-1-expedition-loop` (not inspected) and `src/shared/SurvivorCore` for existing telemetry hooks.

## Sources

Roblox Creator Hub: production/analytics (insights, error-report, alerts, crashes, analytics-dashboard, custom-events, economy-events, funnel-events, custom-fields, event-types), cloud-services/data-stores/error-codes-and-limits, production/configs, production/monetization (economics, paid-random-items, developer-exchange), projects/update-experiences, and the AnalyticsService/TeleportService/HttpService engine references. DevForum threads on session locking and `BindToClose` are community sources.
