# App Dev CLI Pattern

Reusable pattern and scaffolding prompt for a TypeScript monorepo developer CLI: Commander.js + `tsx`, thin command wrappers over shared libs, safe local-vs-production targeting.

---

## Porting prompt

```text
Build a TypeScript monorepo “app” developer CLI like this:

## Goals
A Commander.js + tsx CLI for local backend/dev utilities: Auth users, sign-in/token print, database reads/exports/seeds, storage audits, and domain-specific ops. Default to local emulators (or the local stack); offer a separate production entry that cannot accidentally hit prod via the default script.

## Package layout
packages/scripts/app/
  package.json          # name @org/app-scripts; scripts: cli, cli:local, cli:prod
  tsconfig.json
  cli/
    app.ts              # root: program.name("app"), .description(...), registers each subcommand via .command("name", "help")
    app-<command>.ts    # one file per subcommand (create-user, sign-in, seed, …)
  lib/
    backend.ts          # init admin SDK / clients; local vs production targeting
    cli-env.ts          # optionally load KEY=VALUE from known app .env files if unset
    <domain>.ts         # pure logic used by the CLI (and optionally by tests)

Do NOT put business logic in cli/*.ts — thin Commander wrappers only; call lib/*.

## Subcommand file pattern
Each `cli/app-<command>.ts`:
- Shebang: #!/usr/bin/env tsx
- Header comment with example usages (pnpm app:cli … and prod variant)
- import { program } from "commander"
- .description(...), .option(...), defaults for common flags
- async action: try { … console.log human summary; process.exit(0) } catch { print message/stack; process.exit(1) }
- program.parse() at the end
- Support --json where machine output is useful; exit 1 on audit failures

Root `cli/app.ts` only registers subcommands with short help strings (Commander external/subcommand layout: `cli/app.ts` + `cli/app-<command>.ts`).

## Environment targeting
- Default script (`pnpm app:cli`) ALWAYS targets the local stack via env hosts set in package.json `cli:local` (or equivalent).
- Prod script (`pnpm app:cli:prod`) sets APP_CLI_TARGET=production and clears local/emulator hosts.
- `shouldUseLocal()`: if APP_CLI_TARGET=production → false; else default true.
- Production uses Application Default Credentials (or the project’s standard prod auth). Client/API keys needed for sign-in flows may load from gitignored app env files without overriding existing process.env.
- Document any local create-user → trigger / provisioning dependencies.

## Root wiring
In the monorepo root package.json:
  "app:cli": "… pnpm --filter @org/app-scripts cli:local"
  "app:cli:prod": "… pnpm --filter @org/app-scripts cli:prod"
Use Node version helpers if the project pins a runtime for backend parity.

## UX / docs
- Human-readable success output by default; --json for scripting.
- `-- --` after the subcommand name when forwarding options through pnpm.
- README section: commands, local stack prerequisites, prod credentials notes, examples for create-user / seed / export / audits.
- Seed generators live in lib/seed/ and should be reusable by unit tests (in-memory) when applicable.

## Dependencies
commander, tsx, typescript, the project’s admin/backend SDK (and only other libs the domain commands need). private package, engines node >=20.

## First commands to implement
1. create-user (email/password defaults for local test user)
2. sign-in (print ID token)
3. get-<primary-collection> (list/fetch from the database)
4. seed (--all and per-collection counts)
5. One export-*-collection (JSON + optional CSV)
Then add domain-specific commands the same way.

Match this structure exactly so new commands are always: register in app.ts → add cli/app-foo.ts → implement lib/foo.ts → document in README.
```
