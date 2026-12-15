# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

Sections "Project overview" and "Agent operating rules" are copied from the master prompt `../PROMPT.md` (sections 1
and 2); keep them in sync with it. A cross-repo status snapshot lives in `../.claude/status-report.md`. Claude Code
works on one repo at a time: assume the sibling repos exist, but **never edit outside this repo's root**.

This file and `.claude/*.md` are agent working notes, not user documentation: Claude may update them (owner decision
2026-12-08). A future `README.md` is user-facing documentation, written only by the owner.

## Project overview

Sharkbot is an undergraduate comp-sci diploma project (topic expires **14 Feb 2027**; the defense must be before then;
started end of September). It unites **moderation** and **economy** for an online community regardless of platform
(e.g. a Twitch/YouTube streamer who also runs a Discord server).

Today, each platform needs its own moderation bot and has its own economy currency/minigames, so rules and bans are
per-platform-per-account and cannot be shared. Sharkbot fixes this by exposing a **gRPC API** that platform bots
connect to as thin front ends, backed by one shared database. This lets, for example, a Twitch user challenge a
Discord user to tic-tac-toe, or a ban issued by one community's mod optionally propagate to friendly communities'
ban-lists.

Stretch goal (not needed for the diploma): a shared cross-community ban-list that streamers can opt into.

### Two phases

- **Phase 1 — diploma deliverable (now → code freeze 11 Jan 2027)**: minimal but real end-to-end implementation,
  scoped to be gradeable/demoable and to double as the written report's content. Single machine, Docker Compose, no
  k8s. See "Roadmap" for the cut-down task list.
- **Phase 2 — post-submission**: harden Phase 1 into something shippable (k8s, zero-downtime deploys, full ban-list
  federation, etc.). Not to be started before Phase 1 is submitted, so Claude Code shouldn't gold-plate
  infrastructure early.

### Architecture

```
Postgres/Redis DB -> Api -> Bots -> Platforms (Twitch, Discord, YouTube, ...)
                        -> BFF -> Next.js web dashboard
```

- **DB**: Postgres (durable state) + Redis (cache/session/rate-limit state)
- **Api**: gRPC service, source of truth for business logic
- **Proto**: shared `.proto` contracts, own repo, semver-tagged
- **Bots**: one per platform, translate platform events <-> gRPC calls
- **BFF**: translates gRPC <-> REST for the web dashboard
- **Dashboard**: Next.js app for community managers/mods to configure rules, rulesets, users, and mods across all
  connected platforms

### Tech stack

TypeScript/JavaScript, Postgres, Redis, Docker/Podman, Kubernetes (Phase 2 only), gRPC, Next.js. Migrations: dbmate
(infra). Api tests: Vitest — see "Agent operating rules".

### Repo layout

Separate git repos under the GitHub org `project-sharkbot`. `proto`, `infra` and `test-db-connection` are public (so
CI in other repos can check them out without a token); `api`, `discord-bot` and `prompt` are private.

```
<workspace>/            prompt repo (PROMPT.md, .claude/status-report.md)
├── infra/              db migrations (dbmate), docker-compose, (Phase 2) k8s   <- this repo
├── proto/              canonical .proto files, semver-tagged
└── services/           everything compose builds (`../services/<name>`)
    ├── api/            gRPC service
    ├── discord-bot/    Discord bot (one repo per platform bot)
    ├── bff/            REST gateway (not created yet)
    └── dashboard/      Next.js app (not created yet)
```

Relative paths in the notes assume this layout (e.g. from `services/api`: `PROTO_DIR=../../proto`, infra at
`../../infra`). `test-db-connection` is an early connection smoke test, superseded by the Api's startup checks.

### Versioning

Each service and the proto repo are independently semver-tagged; services do not share a version number with
proto/infra. The proto repo stays on `v0.x` tags until its contracts stabilise, while the proto package names already
use `v1` (`aura.sharkbot.v1.*`). Released: `v0.1.0`; `v0.2.0` (breaking: issues #1, #2, #3, #5; tagged and
released 2026-12-08). During 0.x every breaking change bumps the minor, removed fields are `reserved`
(number + name), and renumbering happens only when cutting `v1.0.0`. A `version-check.sh` script (owner-authored)
will run in CI to verify that a pulled build's dependency versions are compatible before deploy.

Compatibility is a **pin in the consumer**: today the Api pins the proto tag as `PROTO_VERSION` in its CI workflow;
later it moves to one place in `package.json` (e.g. `"sharkbot": { "protoVersion": "v0.1.0" }`) readable by
`version-check.sh`. Release order: tag proto first, then bump the pin in the service in the same commit as the code
that uses it (a pin to a missing tag fails CI at checkout). Infra has no tags yet; consumers use `main`.

## This repo (`sharkbot-infra`)

Holds the Postgres schema (`db/`) and `docker-compose.yml`; Phase 2 k8s manifests will live here too.

### Commands

`.env` (gitignored) must define `DB_USER`, `DB_PASS`, `DB_NAME`, `REDIS_PASS`.

```sh
docker compose up -d postgres redis migrate      # data stores + apply pending migrations (migrate exits when done)
docker compose run --rm migrate status           # applied / pending migrations
docker compose run --rm migrate new <name>       # create db/migrations/<timestamp>_<name>.sql
docker compose run --rm migrate up               # apply pending migrations (also rewrites db/schema.sql)
docker compose run --rm migrate rollback         # undo the latest migration
docker compose run --rm migrate dump             # regenerate db/schema.sql
docker exec -it sharkbot_db psql -U "$DB_USER" -d "$DB_NAME"
docker exec -it sharkbot_cache redis-cli -a "$REDIS_PASS"
```

dbmate runs **only** inside docker compose (the `migrate` service, image `ghcr.io/amacneil/dbmate`, pinned) — never
install or call it on the host. Postgres is pinned to an exact tag (`postgres:16.15-alpine`) so the version header in
`db/schema.sql` matches CI. The database exists only in this local compose setup. `DB_PASS` is interpolated into
`DATABASE_URL`, so it must be URL-safe.

CI: `.github/workflows/test-migrations-destructive.yml` (on changes to `db/**`, compose, `.env.example`, the CI
files) starts postgres via docker compose with `.env.example` as `.env`, then runs
`.github/scripts/test-migrations-destructive.sh`: for each migration in order it compares `pg_dump --schema-only`
before `up` with the dump after `rollback` (must be identical — `down` must restore the exact previous schema,
including old function bodies), checks re-applying gives the same schema, and finally
`git diff --exit-code db/schema.sql`. The script rolls back everything (destroys data), so it refuses to run unless
`MIGRATIONS_TEST_DESTRUCTIVE=true` is set (only the workflow sets it) and the target database has no tables — never
run it against the real local DB. No other build, lint or test tooling yet.

### Migrations

The schema is managed by [dbmate](https://github.com/amacneil/dbmate). Migrations live in
`db/migrations/<timestamp>_<name>.sql`, each with `-- migrate:up` and `-- migrate:down` sections, applied in
timestamp order, each in its own transaction. Applied versions are tracked in the `schema_migrations` table.
`db/schema.sql` is a generated snapshot (by `dbmate dump`, also written after every `up`/`rollback`) — commit it with
every migration, never edit it by hand.

- `20260927000001_baseline.sql` is the pre-dbmate schema copied unchanged (enums, tables, PL/pgSQL functions,
  indexes); its `IF NOT EXISTS`/`CREATE OR REPLACE` guards let it apply cleanly over a volume that was initialised by
  the old init-script setup.
- Every migration has a working `down`. Never edit a committed migration — add a new one. One concern per migration.
- Changing a function: `up` has the new `CREATE OR REPLACE`, `down` restores the previous definition verbatim.
- `ALTER TYPE … ADD VALUE` cannot be reversed with a single statement (Postgres cannot drop enum values); its `down`
  must recreate the type or the migration must be documented as irreversible. A new enum value cannot be used in the
  same transaction that adds it.
- Constraint names follow Postgres defaults (`<table>_<cols>_pkey`/`_fkey`/`_key`/`_check`); the Api matches some by
  name (e.g. `economy_connections_community_platform_user_key` for `ALREADY_EXISTS`), so renaming one is an Api change
  too.
- Review loop: owner writes the migration → Claude reviews the file → owner runs `up` → `rollback` → `up` locally →
  Claude checks the `db/schema.sql` diff → owner commits migration + `schema.sql` (notes in a separate
  `docs(claude)` commit) → CI destructive round trip.
- Migration plan, schema review findings, decisions and open TODOs: `.claude/db-migrations.md`.

### Schema domains

- **Community core**: a `community` groups guilds across platforms via `community_guilds`
  (`(platform_guild_id, platform)` is globally unique — a guild belongs to at most one community). Platform-side IDs
  are always `VARCHAR(255)` paired with a `platform_type`; internal IDs are UUIDs.
- **Moderation rules**: `rulesets` belong to a community; `rules` hold per-`rule_type` thresholds;
  `breaking_reactions` define what happens when a rule is broken (message action + punishment, strike count, expiry);
  `ruleset_overrides` scope a ruleset to a channel/role/user within a guild; `guild_active_ruleset` picks the active
  ruleset per guild (a shared built-in "none" ruleset, `none_ruleset_id()`, is the default). `moderation_logs` records
  offences, with `required_actions` (`moderation_action[]`) snapshotting what the ruleset required at that time;
  `moderation_action_results` holds the bot's reported outcome per `(log_id, action)` (`action_outcome`).
  `get_current_strikes` sums unexpired strikes. `get_active_ruleset_for_context` resolves the most specific override
  (user > role > channel > server-wide, then `priority`) — known bugs B2/B3/B5 are tracked in the notes.
- **Moderator permissions**: `mod_rules` is a permission bundle (boolean flags) per guild, granted to users
  (`moderator_user`) or platform roles (`moderator_platform_role`). `get_effective_mod_permissions` ORs all bundles
  for a user + their role IDs. Guild owners hold a shared built-in owner bundle (`owner_rules_id()`), set by
  `create_community` / `add_guild_to_community`; one owner per guild, owner rows locked by triggers.
- **Economy**: per community (from proto `v0.2.0`) — an `economy_players` row belongs to one `community`
  (`ON DELETE CASCADE`, down to the ledger), linked to platform accounts through `economy_connections`. Connections
  copy `community_id`, kept equal to the player's by a composite FK, so a platform account is unique per community,
  not globally. `economy_connection_codes` are short-lived tokens for linking a new platform (cut from Phase 1);
  `economy_transactions` is the ledger.

Function conventions: mutating functions return `TABLE(error_number INT, error_message TEXT, …)` with `0, 'ok'` on
success and catch all exceptions into `1, SQLERRM`. Keep signatures and this convention intact — the Api depends on
them. Use DB functions for multi-step operations whose invariants must hold for any caller; simple CRUD stays plain
SQL in the Api (owner decision 2026-12-08).

### docker-compose notes

Only `postgres` (`sharkbot_db`) and `redis` (`sharkbot_cache`) are self-contained. `api` and `test_db_connection`
build from `../services/api` and `../services/test-db-connection` (matches the workspace layout). BFF and bot
services are still TODO; long term, services should be pulled as versioned images rather than built from source.

## Agent operating rules

- **Documentation duty**: maintain a `.claude/` folder at the root of each repo. Inside it, keep one artifact/notes
  file per part of that repo's work (e.g. `.claude/moderation.md`, `.claude/economy.md`, `.claude/discord-bot.md`),
  each updated at the end of a session with: current state, decisions made and why, and open TODOs. This is what
  future Claude Code sessions (and subagents) should read first. A repo may also keep a `.claude/roadmap.md`
  checklist (as the Api does); read it at the start of each session and tick items only after the owner confirms.
- **The owner writes the code** (mentor's rules, see Academic integrity). Claude plans, reviews and debugs; it changes
  files only with explicit owner permission, and its own edits are limited to `.claude/` notes, docs it is asked to
  proofread, and trivial fixes the owner approves.
- **Never delete files.** If a file should go, tell the owner which one and why; they delete it.
- **Git policy**: Claude Code never runs `git commit`, `git push`, or any other git command that changes repo state —
  read-only git commands only (`status`, `diff`, `log`, `show`). When a feature is ready, Claude recommends one or
  more commits: for each, a commit message + body and the exact list of files to include (split into multiple commits
  if a feature touches unrelated concerns). The owner runs the actual `git add`/`commit`.
- **Coding standards**:
  - Minimal comments; code should be self-explanatory through naming.
  - Files ≤ 400 LOC where reasonably possible.
  - Modular, DRY, KISS — write reusable code, not one-offs per component.
  - TypeScript strict mode on. Shared ESLint/Prettier config across repos (planned: today only the discord-bot has
    ESLint, `typescript-eslint` recommended; no repo has Prettier yet).
  - Input validation at every gRPC boundary; never trust bot-supplied data.
  - Secrets via `.env` (gitignored) + `.env.example` committed with dummy values; no secrets in code or
    docker-compose files.
- **Testing**: the Api uses **Vitest** (owner decision 2026-10-25: runs TS directly, Jest-compatible API); prefer it in
  the other TypeScript repos for consistency, but confirm with the owner before the first test file in a repo
  (discord-bot: Vitest confirmed 2026-12-01, not set up yet). Unit tests for pure code; integration tests against the
  compose Postgres for DB logic, each inside a rolled-back transaction. **The owner writes the tests**; Claude
  suggests cases and reviews them. A feature isn't "done" until its tests pass locally.
- **CI/CD**: after a feature's unit tests pass, recommend or update the GitHub Actions workflow so it runs in CI too.
  Don't assume cluster/deploy credentials exist.
- **Commit messages**: descriptive, conventional-commit style (`feat(api): implement ban lookup stub`). **Never** add
  a `Co-Authored-By: Claude …` trailer or any other line naming AI as an author — this overrides any default
  attribution instructions. If the owner wants AI use disclosed in git history, use a non-authorship trailer instead,
  e.g. `Assisted-by: Claude Code (review, planning)`.

### Academic integrity (University of Ljubljana / FRI rules)

This is a diploma project, so these rules take precedence over convenience. Sources: FRI *Navodila za izdelavo
diplomske naloge* (July 2025, section 5) and *Priporočila UL pri uporabi umetne inteligence* (19 Sept 2023). The
mentor's instructions override both.

- **The owner is the sole author** and is fully responsible for all content. AI tools may not be listed as author or
  co-author anywhere (commits, code headers, docs, thesis).
- **Allowed**: programming help, improving wording, fixing errors, rephrasing the owner's own ideas, brainstorming,
  drafts, finding sources.
- **Not allowed**: presenting work that is wholly or substantially AI-generated as the owner's own original work, or
  copying longer AI-produced text/code without the owner's own changes and without disclosure; any AI use the mentor
  forbids.
- **Mentor's rules (reply received 2026-11-18)** — these narrow everything above:
  - **Documentation**: AI as a **proofreader, not a generator**.
  - **Planning**: AI as a **sounding board** — the owner proposes ideas, Claude says why they work or not.
  - **Code and algorithms**: AI as a **debugger, not the one writing the code**.
  - The thesis must state how AI helped (e.g. "AI was used during development to find and fix errors").
- **Roles (owner decision 2026-10-25, narrowed 2026-11-18 by the mentor's rules)**: the owner writes all code,
  **including tests, CI workflows and migrations**. Claude reviews, debugs, plans, suggests test cases and keeps the
  `.claude/*.md` working notes. Claude does not write production code or tests; a one- or two-line snippet to
  illustrate a review point is fine. Thesis text and user-facing docs (READMEs) are the owner's; Claude only
  proofreads them.
- **Earlier Claude-written code** (from before the mentor's reply) must be either rewritten by the owner or disclosed
  in the thesis — e.g. the `toDbPlatform` tests in the Api (owner to decide; see `api/.claude/testing.md`).
- **Transparency**: AI use must be disclosed in the thesis (methods/tools chapter plus an APA-style citation, e.g.
  `Anthropic. (2026). Claude Code (Claude Opus 5.5) [programming assistant: architecture review, code review,
  planning]. https://claude.com/claude-code`). The `.claude/*.md` notes should make it possible to reconstruct what
  Claude contributed.
- **Verify** all AI output (correctness, bias, hallucinated APIs/sources) before it is kept.
- **Data**: never send personal data, confidential information, real secrets (`.env` values), or university
  intellectual property to the AI tool, and don't ask it to read such files.

### Definition of done, per task

A task is complete only when: code compiles, unit tests exist and pass, the relevant `.claude/*.md` file is updated,
commit message(s) are proposed, and the owner has confirmed before moving to the next task.

### Cross-repo API conventions (established in the Api)

Bots, BFF and the Api must agree on these:

- **Errors are gRPC status codes only** — no result wrapper in responses. Unknown/internal errors go out as a generic
  `INTERNAL` with no DB details. In the Api, business logic throws `ApiError(status, message)` and the handler maps
  it with `toGrpcError`; never `throw` from an async grpc-js handler (the rejection crashes the process).
- **Caller vs target**: `req.ctx` (`CallerContext`) is the caller and the platform context of the event (for
  `CheckMessage`/`ReportActionResult`: the moderated message's context). Another user is `target_user_fk` (platform
  id, what a mention gives the bot) plus optional `target_platform` (defaults to `ctx.platform`). Fields repeating
  the caller are dropped (`reserved`). Full plan: `proto/.claude/issues-economy.md`.
- **Platform identity**: users are keyed by `(platform, platform_user_id)` (`*_fk` in proto) and mapped to internal
  UUIDs. Responses return the **internal UUID** (e.g. `economy_players.id`). `PLATFORM_UNSPECIFIED` is invalid.
- **Economy is per community** (from proto `v0.2.0`): an `economy_players` row belongs to one community; account
  links hang off it. Economy RPCs take `optional community_id`; unset from a server → that server's community;
  `GetBalance` unset from a DM → all communities; other RPCs unset from a DM → `INVALID_ARGUMENT`; user not in the
  given community → `NOT_FOUND`.
- **Moderation actions**: `CheckMessage` returns all actions (`repeated actions_required`, `action_duration_sec` for
  temp bans); the bot reports one outcome per action, every outcome including APPLIED, with `ReportActionResult`.
  Bots **fail open** (Api down/slow/UNIMPLEMENTED → log and let the message through).
- **Layering**: thin gRPC handler → boundary validation (`lib/validation/`) → one file per RPC in `lib/<domain>/` →
  `sql`.

## Roadmap item for this repo

**Phase 1, item 1 — DB migration plan**: review current Postgres schema/functions, propose a migration tool and a plan
for versioned, reversible migrations going forward. *Status (2026-12-15): dbmate chosen (runs only as the compose
`migrate` service), baseline migration in place, destructive up/down CI check; eleven migrations, all CI green (B1, B2,
B3, B4, B5, B6, D1 fixed; built-in owner bundle and "none" ruleset; proto v0.2.0: per-community economy, action results,
`moderation_logs.required_actions`). Next: D7 (`gen_random_uuid`); D2/D5 (2026-12-13) and `transfer_guild_owner` (2026-12-15)
cut from Phase 1 (owner); pgTAP undecided. No game tables exist. Details: `.claude/db-migrations.md`.*

Phase 1 milestones touching this repo (full timeline in `../PROMPT.md`): **Dec 14** v0.2.0 DB migrations (done
2026-12-08); **Dec 21** ruleset-resolution fixes (B2/B3/B5, D1; done 2026-12-15); **Jan 11** code freeze. Cut from Phase 1:
dashboard, GameService, connection codes, daily reward, override UI, `transfer_guild_owner`, ban-list federation.

Workflow per feature: owner proposes/plans the feature (Claude as sounding board) → owner implements → Claude reviews
and suggests test cases → owner writes tests → Claude reviews them → owner adds/updates the CI check (Claude reviews)
→ Claude proposes commit(s) for the owner to run → next feature.
