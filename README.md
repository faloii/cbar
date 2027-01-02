# CBar

A lightweight macOS menu-bar app that shows your **Claude (Claude Code) usage** at a
glance — inspired by [CodexBar](https://github.com/steipete/CodexBar), but Claude-only
and intentionally minimal. Philosophy: a quiet coach that helps you use Claude without
getting blocked by limits, without waste, and honestly about what it can and can't see.

By default it reads **local data** (no network) for token/cost stats:

- `~/.claude/projects/**/*.jsonl` — per-request token usage with timestamps; everything
  below is computed from these. Complete days are kept in `~/.claudebar/daily-usage.json`
  (seeded once from every log still on disk), so weekly history survives log cleanup.
- `~/.claude/stats-cache.json` — all-time sessions/messages for the CLI only. Claude Code
  stopped updating this file (its last day is 2026-06-10 here), so the CLI prints its
  as-of date; the per-day history it used to feed now comes from the logs.

Plus an **optional live fetch** of your real plan limits (see
[Live plan limits](#live-plan-limits)). Honors `CLAUDE_CONFIG_DIR`.

> The app UI is in **Korean**; the `--print`/`--json` CLI output stays in English.

## ⚠️ Disclaimer (please read before using)

- **Unofficial.** CBar is a community tool — **not affiliated with, endorsed by, or
  supported by Anthropic**. "Claude" is a trademark of Anthropic, used here only to
  describe what the tool works with.
- **Undocumented endpoint.** Live plan limits come from an **undocumented** Anthropic
  usage endpoint, called with your own OAuth token and a Claude-Code-style `User-Agent`.
  This may be contrary to Anthropic's Terms of Service, may rate-limit you, and **can
  break at any time without notice**. The local-data stats work without it.
- **Optional auto-resume runs a shell command.** The "auto-resume on reset" feature
  (off by default) runs a command you configure when your session limit frees up. Only
  what you configure runs.
- **Use at your own risk.** Cost figures are estimates based on public list prices.

## What it shows

- **Menu-bar label** — a sparkle + one at-a-glance number. Defaults to your **Session
  (5h) limit %**; switchable to weekly %, both (`S 60% · W 88%`), 5h tokens/cost, or
  today's tokens/cost. Turns into an orange ⚠︎ when a limit crosses your warning
  threshold, with an optional macOS notification.
- **Plan limits** (live) — your real **Session (5h)** and **Weekly (7d)** usage as
  percentages with reset countdowns, exactly like Claude Code's `/usage`, plus any
  **per-model weekly cap** the plan reports (Fable on Max/Ultra: up to 50% of the weekly
  limit) as its own ring, with how much of the weekly limit that model has used. When
  that cap will run out before the weekly limit, it gets its own pace line, counts toward
  the status headline, and raises its own tips and notifications (75/90/100% of the cap,
  plus "곧 소진" when the pace will empty it within two days) pointing at the other
  models, which keep working. Falls back to a cached value (flagged) if a refresh fails.
- **Burn-rate projection** — tracks your usage over time and tells you whether you'll
  hit the cap *before* the window resets: `▲ 22%/h · full in 1h32m — 2h22m before reset`
  when you're on track to run dry, or `▲ 8%/h · lasts past reset` when you're fine. Lets
  you slow down or switch to a lighter model before getting blocked.
- **5-hour window** — tokens and estimated cost in the live session window (from the
  plan's reset time when live limits are on, else the trailing 5 hours).
- **Per-model burn** (live 5h session window) — compares each model by share, per-turn
  weight, a burn multiplier vs the lightest model with at least 3 turns in the window, and
  the share of the session limit one turn takes. Switch the basis in Settings between **cost** (default — list-price cost is
  what tracks plan utilization; see [Pricing](#pricing)), **total tokens**, or **fresh
  tokens** (new work, no cache reads). Below the rows: "1% ≈ $X" read off the live window,
  how many turns of each top model the remaining limit covers, the same two figures for the
  weekly limit (read off the live weekly window; a capped model is priced from its own
  reported use and only counts what's left of its cap; % handed back by a mid-week rescale is
  added back first), and a warning when the session ratio
  drifts far from its usual value or a model's exact version isn't in the price table.
- **Today** — tokens, estimated cost, request count, sessions, and tool calls (computed
  live from the session logs; Claude Code's zero-usage `<synthetic>` placeholder turns
  don't count).
- **Menu-bar mini gauge** — when safely under your warning threshold, the idle icon is a
  tiny ring showing the worse of session/weekly utilization instead of a static glyph.
- **Daily allowance / weekly recap** — "how much can I safely use *today*" turns the
  abstract weekly % into a concrete daily budget, and a notification fires right when the
  weekly window actually resets (not an arbitrary timer) summarizing the week that ended.
- **Per-session /compact hints** — flags which conversation is heavy (big context +
  mostly re-reading old turns) and, opt-in, nudges you once when the conversation you're
  *currently* in crosses that line.
- **Model downshift nudge** (opt-in) — when Fable or Opus has done 20+ turns of light work
  in the current 5h window, suggests the next tier down (Fable → Opus 5.6 → Sonnet 5.6). Each step
  roughly halves the price — and the limit drawn per turn, since utilization tracks cost.
- **Quiet coach delivery** — only real limit danger makes a sound; coaching nudges are
  silent banners, and the weekly recap goes straight to Notification Center. Notification
  actions ("2시간 조용히" / "지금 이어가기") let you snooze or resume without opening the
  popover. Quiet hours + an ad-hoc 2h snooze suppress notifications on demand (the
  menu-bar icon and popover still show real state).
- **최근 알림 (Notification history)** — opt-in card listing the last few notifications
  CBar posted, a safety net for passive ones you might not have seen banner for. The
  heads-up before a big conversation's prompt cache expires shows up only here unless you
  turn on its banner in Settings.
- **Burn anomaly nudge** — "burning unusually fast today, for you": compares today's
  pace against *your own* trailing daily-cost median (not a fixed threshold), so a heavy
  user's normal day doesn't trip it and a light user's normal day never does either.
- **Per-project weekly forecast** — extends the per-project weekly-share view with a
  forward-looking read: each project's trailing-7-day pace extrapolated to the reset,
  in points of the weekly limit (derived from cost in the live weekly window ÷ the weekly
  %, not a hardcoded cap).
- **Weekly review + habit goal** — this week vs last week and the 4-week average, plus an
  opt-in goal for the share of cost on the top tiers (Fable·Opus).
- **4-week baseline + plan-fit signal** — "이번 주" is compared against the last 4 weeks'
  average, not just a single (possibly unusual) last week; and when every one of the
  last 3-4 completed weeks peaked consistently ≥90% or ≤30%, a one-line note suggests
  the plan tier might not fit well (never naming a specific plan — no way to know pricing).
  Weeks end on the real weekly reset, and a week the plan rescaled mid-window counts only
  its readings after the rescale.
- **Settings → 진단 (diagnostics)** — last refresh attempt/success, whether a refresh
  timed out (the "a system call is hung" signature vs. an ordinary failure), backoff
  status, the actual last error, and a "clear cached credentials & retry" button — so a
  stuck live-limits fetch is diagnosable and fixable from the UI, not a black box.

> Costs are **estimates** from public list prices. Override per-model rates by creating
> `~/.claudebar/pricing.json` (see [Pricing](#pricing)).

## Requirements

- macOS 14 (Sonoma) or later
- Swift 6 toolchain / Xcode 16+ (only to build — prebuilt DMGs need no toolchain)
- Currently built **Apple Silicon (arm64) only**; ping the maintainer if you need an
  Intel/universal build

## Install a prebuilt DMG

Grab the latest `CBar-<version>.dmg` from whoever shared it with you (or build one
yourself, see below) and:

1. Drag `CBar.app` into `/Applications`.
2. **Right-click → Open** the first time (not a double-click) — macOS Gatekeeper blocks
   an unnotarized app on first launch; this one-time step clears it permanently. If you
   see "damaged, can't be opened" instead, run `xattr -cr /Applications/CBar.app` once.
3. Look for the icon in the menu bar.

CBar only reads **your own** local Claude Code data/credentials — nothing is shared
between machines or users.

## Build & run

```bash
# Quick run during development (debug build, launches the menu-bar app)
./Scripts/run.sh

# Install into /Applications and launch (build + copy + open)
./Scripts/install.sh

# Or just build a distributable CBar.app without installing
./Scripts/package_app.sh
open build/CBar.app          # or: cp -r build/CBar.app /Applications/

# Package a .dmg (build/CBar-<version>.dmg) — version comes from the VERSION file
./Scripts/make_dmg.sh

# Cut a release: bump VERSION, commit, tag, and build the DMG in one step
./Scripts/release.sh 1.2.0
```

### Distribution / notarization

`package_app.sh` signs with a stable identity (Developer ID preferred, else Apple
Development; override via `CLAUDEBAR_SIGN_IDENTITY`). To share the `.dmg` to other Macs
without a Gatekeeper warning it must be **notarized**, which needs a paid Apple Developer
account (a *Developer ID Application* certificate):

```bash
CLAUDEBAR_SIGN_IDENTITY="Developer ID Application: NAME (TEAMID)" ./Scripts/make_dmg.sh
xcrun notarytool store-credentials claudebar-notary --apple-id you@example.com --team-id TEAMID --password <app-specific-password>
./Scripts/notarize.sh
```

For personal use this isn't needed — the stable Apple Development signature is enough to
run locally. If you hand an
**un-notarized** build to someone else, macOS Gatekeeper will block it; they can run it
once via **right-click → Open** (or *System Settings → Privacy & Security → Open Anyway*)
— see [Install a prebuilt DMG](#install-a-prebuilt-dmg).

The packaged app is menu-bar-only (`LSUIElement`) — no Dock icon. Quit it from the
popover's **Quit** button.

Enable **Settings → General → Launch at login** to start it automatically (uses
`SMAppService`; works once the app is packaged, ideally in `/Applications`).

## Tests

```bash
swift test
```

Covers the pure logic: token/cost formatting, model-name display, pricing, and the
`/api/oauth/usage` response parser.

CI (`.github/workflows/ci.yml`) runs `swift build` + `swift test` on macOS on every
push to `main` and on pull requests. Pushing a `v*` tag (e.g. via `Scripts/release.sh`)
additionally builds a DMG and attaches it to a GitHub Release
(`.github/workflows/release.yml`).

## CLI

The same binary doubles as a no-GUI reporter — handy for scripts or a quick check:

```bash
CBar --print          # human-readable snapshot
CBar --print --json   # machine-readable
CBar --help
```

Use `--no-limits` to skip the network call. Example:

```
Plan limits:
  Session 5h       42%  (resets in 4h 21m)
  Weekly 7d        86%  (resets in 106h 11m)

5-hour window:
  Tokens           71.2M  (71,158,491)
  Est. cost        ~$140
  Frees up in      3h 47m

Today:
  Tokens           71.2M
  Requests         423
  Sessions         8
  Tool calls       184
    Fable 5        55.4M  ~$63.82
    Opus 4.8       15.8M  ~$76.41
```

## Live plan limits

The **Plan limits** section shows your real Session (5h) and Weekly (7d) usage — the
same numbers as Claude Code's `/usage`. This is the one feature that uses the network:

- Calls `GET https://api.anthropic.com/api/oauth/usage` with your Claude Code OAuth
  token, `anthropic-beta: oauth-2025-04-20`, and a `claude-code/<version>` User-Agent.
- The token is read from `~/.claude/.credentials.json` if present, otherwise from the
  macOS login Keychain (`Claude Code-credentials`) via `/usr/bin/security` — the same
  tool Claude Code writes it with, so reading it doesn't prompt. CBar never refreshes or
  stores the token itself; Claude Code keeps it fresh.
- Responses are cached to `~/.claudebar/usage-cache.json` for 3 minutes (the endpoint
  is rate-limited / 429-prone). On a failed refresh, the last good value is shown and
  flagged with a ⚠︎.

Turn it off in **Settings → Plan limits** to make CBar fully offline. Note: this
endpoint is **undocumented** and may change without notice.

Session/weekly limit % come from Anthropic's server and reflect your **whole account**
(all machines). Everything else — context size, per-model burn, per-project/per-session
stats — is derived from **this Mac's** Claude Code logs only; if you also work from
another machine, that usage isn't included in those numbers.

## Pricing

Cost figures use built-in public list prices per model version (e.g. Fable 5.2 $8/$40,
Opus 5.6 $4/$20, Sonnet 5.6 $2/$10 per 1M input/output tokens, as of 2026-12). Cache writes
are 1.25× input for the 5-minute TTL and 2× for the 1-hour TTL.

These prices also drive the limit estimates. Fitting four weeks of weekly-utilization
history against the logs, list-price cost explained utilization far better (R² 0.91)
than raw tokens (0.71): models and cache reads draw on the limit at very different rates
per token. That's a measurement on one machine, not a published rule.

To override, create `~/.claudebar/pricing.json` with USD-per-1M-token rates:

```json
{
  "claude-fable-6": { "input": 8, "output": 40, "cacheWrite": 10, "cacheRead": 0.2 },
  "opus":           { "input": 4, "output": 20, "cacheWrite": 5,  "cacheRead": 0.2 },
  "default":        { "input": 5, "output": 20, "cacheWrite": 6.25, "cacheRead": 0.5 }
}
```

Keys are matched as a substring of the model id, longest key first (`opus` matches
`claude-opus-4-8`); an override also works for a model the built-in table doesn't know
yet. `default` is the fallback for unmatched models. Models with no price show a warning
in the per-model card.

## Notes on the "5-hour window"

Anthropic doesn't publish the session limit's size, and it isn't stored locally. With
live limits on, CBar takes the window from the plan's reset time (reset − 5h → now) and
sums this Mac's logged turns inside it; the utilization % comes from the plan. Without
live limits it falls back to the trailing 5 hours. Usage from other devices counts toward
the plan's % but not toward the local sums, so per-model shares and "1% ≈ $X" read high
or low when you also work elsewhere.

## Project layout

```
Package.swift
Sources/ClaudeBar/
  main.swift               # entry: GUI vs --print CLI
  ClaudeBarApp.swift       # MenuBarExtra + accessory app + notification delegate
  CLI.swift                # --print / --json reporter
  Models/                  # pure, unit-tested logic — no I/O
    Usage.swift, Limits.swift, Projection.swift, Pricing.swift
    LimitAlerts.swift, NotificationBundler.swift, QuietHours.swift, UpcomingResets.swift
    DailyAllowance.swift, CacheEfficiency.swift, ModelBurn.swift, ModelRecap.swift
    ModelDownshiftSuggestion.swift, CompactSuggestion.swift, WeeklyResetRecap.swift
    WeeklyReview.swift, NotificationLog.swift, SessionCoach.swift, Advice.swift
    ModelTier.swift, LimitCalibration.swift, DailyUsage.swift
  Services/                # stateful orchestration / I/O
    ClaudeDataReader.swift, OAuthUsageClient.swift, UsageStore.swift
    UsageHistory.swift, WeeklyHistory.swift, Notifier.swift, LoginItem.swift
    CommandRunner.swift, LimitCalibrationHistory.swift, DailyUsageHistory.swift
  Views/    MenuContentView.swift, SettingsView.swift, Components.swift
  Util/     Formatters.swift, SettingsOpener.swift
Tests/ClaudeBarTests/   unit tests (Models/ logic + the /api/oauth/usage parser)
Resources/AppIcon.icns  app icon (regenerate with Scripts/make_icon.swift)
VERSION                 app version (read by the packaging scripts)
Scripts/  run.sh, install.sh, package_app.sh, make_icon.swift, make_dmg.sh,
          notarize.sh, release.sh
```
