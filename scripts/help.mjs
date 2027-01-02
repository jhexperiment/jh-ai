#!/usr/bin/env node
// Print every pnpm script in package.json, grouped, with a short description.
// Run with: pnpm run help

import { readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const root = join(dirname(fileURLToPath(import.meta.url)), "..");
const pkg = JSON.parse(readFileSync(join(root, "package.json"), "utf8"));
const scripts = Object.entries(pkg.scripts ?? {}).filter(([name]) => name !== "help");

// Top-level group for the first segment of a script name.
const GROUPS = {
  claude: "Claude Code (Docker)",
  openclaw: "OpenClaw",
  hermes: "Hermes (Docker service)",
  infisical: "Infisical and Agent Vault",
  vm: "OrbStack VMs",
};

// Sub-groups, matched by the longest prefix of the script name.
const SUBGROUPS = {
  "hermes:agent": "Hermes agents (one per profile)",
  "hermes:agent:fallback": "Hermes agents: model fallbacks",
  "hermes:agent:docs": "Hermes agents: docs",
  "hermes:sandbox": "Hermes sandbox (OrbStack VM per agent)",
  "hermes:sandbox:git": "Hermes sandbox: git access",
  "hermes:sandbox:vault": "Hermes sandbox: Agent Vault",
  "hermes:profile": "Hermes profiles",
  "hermes:github": "Hermes GitHub App access",
  "hermes:slack": "Hermes Slack",
  "hermes:webapp": "Hermes web app",
  "hermes:compose": "Hermes Docker Compose",
  "hermes:volume": "Hermes named volume",
  "hermes:mcp": "Hermes MCP servers",
  "hermes:web": "Hermes web tools",
  "hermes:cursor": "Hermes Cursor",
  "hermes:db": "Hermes database",
  "hermes:api": "Hermes API",
  "hermes:usage": "Hermes usage reports",
  "hermes:image": "Hermes image",
  "hermes:data": "Hermes data",
  "infisical:proxy": "Infisical proxy (Agent Vault)",
  "infisical:key": "Infisical keys",
  "infisical:setup-token": "Infisical keys",
};

// Full script name -> description. Checked first, for names that are ambiguous on their own.
const FULL = {
  test: "Placeholder; no tests are set up yet",
  "vm:create": "Create an ordinary OrbStack VM from vms/<name>.yml",
  "hermes:agent:list": "List every agent defined in Compose",
  "hermes:agent:create": "Create a new agent",
  "hermes:agent:move": "Move an agent to another location",
  "hermes:agent:webapp": "Open the web app for an agent",
  "hermes:agent:api": "Open the API for an agent",
  "hermes:agent:start": "Start an agent",
  "hermes:agent:stop": "Stop an agent",
  "hermes:agent:rm": "Remove an agent's container",
  "hermes:agent:ps": "List running agent containers",
  "hermes:agent:status": "Show an agent's status",
  "hermes:agent:doctor": "Diagnose an agent's problems",
  "hermes:agent:logs": "Show an agent's logs",
  "hermes:agent:model": "Choose or show an agent's model",
  "hermes:agent:upgrade": "Upgrade an agent to the newest version",
  "hermes:agent:restart": "Restart an agent",
  "hermes:agent:setup": "Interactive setup for an agent",
  "hermes:agent:cli": "Open the command line for an agent",
  "hermes:agent:skills": "List or manage an agent's skills",
  "hermes:sandbox:create": "Create a sandbox VM for an agent",
  "hermes:sandbox:delete": "Delete an agent's sandbox VM (destructive)",
  "hermes:sandbox:restart": "Restart an agent's sandbox VM",
  "hermes:sandbox:key": "Set up SSH keys for the sandbox",
  "hermes:sandbox:user": "Set up the sandbox user",
  "hermes:sandbox:test": "Run the sandbox connection test",
  "hermes:sandbox:switch": "Switch the sandbox to another agent",
  "hermes:sandbox:verify": "Verify the sandbox setup",
  "hermes:sandbox:undo": "Undo the last sandbox change (destructive)",
  "hermes:sandbox:firewall": "Apply the sandbox firewall",
  "hermes:sandbox:mount": "Mount a Mac folder into the sandbox",
  "hermes:sandbox:clone": "Clone the repo into the sandbox",
  "hermes:sandbox:git:check": "Check whether git access is blocked or allowed",
  "hermes:profile:create": "Create a profile in the sandbox",
  "hermes:profile:export": "Export a profile's config to a Git repo",
  "hermes:github:key": "Create or show the GitHub App key",
  "hermes:github:connect": "Connect a Hermes service to GitHub",
  "hermes:github:check": "Check GitHub App access",
  "hermes:github:disconnect": "Remove GitHub access",
  "hermes:slack:dedupe": "Install the Slack stream dedupe plugin",
  "hermes:usage:report": "Collect a usage and model-routing report (read-only)",
  "hermes:audit": "Audit what a profile did (read-only)",
  "hermes:backup": "Back up a Hermes agent",
  "hermes:data:wipe": "Delete all Hermes data (destructive)",
  "hermes:rm": "Remove the Hermes container",
  "hermes:rmi": "Remove the Hermes image",
  "hermes:stats": "Show Hermes resource usage",
  "hermes:start": "Start Hermes",
  "hermes:stop": "Stop Hermes",
  "hermes:restart": "Restart Hermes",
  "hermes:cli": "Open the Hermes command line",
  "hermes:chat": "Open a Hermes chat session",
  "hermes:setup": "Interactive first-time Hermes setup",
  "hermes:init": "First-time setup: create folders and config",
};

// Last segments of a script name -> description. Used when FULL has no entry.
// Hyphenated keys match a multi-segment suffix, e.g. "vault-test" for hermes:sandbox:vault:test.
const VERBS = {
  check: "Check that the tool is installed and working",
  "docker-check": "Check that Docker is installed and working",
  pull: "Pull the latest image",
  "gateway-setup": "Set up the messaging gateway (e.g. Slack)",
  "setup-portal": "Set up using the Nous Portal account",
  setup: "Interactive first-time setup",
  "logs-follow": "Follow logs live (Ctrl+C to stop)",
  "logs-file": "Open the log file",
  logs: "Show recent logs",
  ps: "List running containers",
  version: "Show the installed version",
  doctor: "Diagnose common problems",
  status: "Show current status",
  chat: "Open a chat session",
  cli: "Open the command-line interface",
  "cursor-plugin": "Install the Cursor plugin",
  "cursor-auth": "Authenticate Cursor",
  model: "Choose or show the model",
  "mcp-add": "Add an MCP server",
  "mcp-list": "List MCP servers",
  "mcp-test": "Test MCP servers",
  "web-extract-firecrawl": "Set up Firecrawl web extraction",
  "slack-manifest": "Print the Slack app manifest",
  "compose-up": "Start services with Docker Compose",
  "compose-logs": "Show Docker Compose logs",
  "compose-pull": "Pull images with Docker Compose",
  "compose-upgrade": "Pull and restart with Docker Compose",
  "webapp-enable": "Turn on the web app",
  "webapp-start": "Start the web app",
  "webapp-password": "Set the web app password",
  "webapp-auth": "Set up web app authentication",
  "webapp-register": "Register a web app user",
  webapp: "Open the web app",
  "api-start": "Start the API server",
  api: "Open the API",
  "db-delete-journal": "Delete the database journal (fixes locks)",
  "volume-create": "Create the named data volume",
  "start-volume": "Start using the named volume",
  "setup-volume": "Set up using the named volume",
  "usage-report": "Collect a usage report (read-only)",
  "image-version": "Show the image version",
  upgrade: "Upgrade to the newest version",
  stop: "Stop the service",
  restart: "Restart the service",
  start: "Start the service",
  rm: "Remove the container",
  rmi: "Remove the image",
  "data-wipe": "Delete all data (destructive)",
  stats: "Show resource usage",
  "fallback-add": "Add a fallback model",
  "fallback-list": "List fallback models",
  "fallback-check": "Check fallback models",
  "fallback-remove": "Remove a fallback model",
  "fallback-clear": "Remove all fallback models",
  skills: "List or manage skills",
  "docs-copy": "Copy docs into the agent",
  "docs-remove": "Remove docs from the agent",
  "delete-profile": "Delete a profile (destructive)",
  "git-block": "Block git access",
  "git-unblock": "Allow git access",
  "git-check": "Check git access",
  "vault-ip": "Show the Agent Vault IP",
  "vault-packages": "Show the Agent Vault packages",
  "vault-cert": "Show the Agent Vault certificate",
  "vault-token": "Show the Agent Vault token",
  "vault-lock": "Lock the Agent Vault",
  "vault-test": "Test the Agent Vault",
  "vault-test-push": "Test pushing through Agent Vault",
  "key-copy": "Copy the Infisical key to the clipboard",
  "setup-token-copy": "Copy the setup token to the clipboard",
  "proxy-connect": "Connect to the Agent Vault proxy",
  "proxy-logs": "Show Agent Vault proxy logs",
  "proxy-logs-follow": "Follow Agent Vault proxy logs live",
  backup: "Back up",
  export: "Export a profile's config to a Git repo",
  run: "Run in a container",
  shell: "Open a shell in the container",
  build: "Build the image",
  login: "Log in",
  update: "Update the tool",
  paths: "Show the config paths",
  compose: "Run Docker Compose",
  open: "Open in the browser",
  key: "Create or show the key",
  connect: "Connect",
  disconnect: "Disconnect",
  firewall: "Apply the sandbox firewall",
  verify: "Verify the setup",
  switch: "Switch to another target",
  mount: "Mount a folder",
  clone: "Clone the repo",
  user: "Set up the user",
  test: "Run the test",
  undo: "Undo the last change (destructive)",
  delete: "Delete (destructive)",
  list: "List all",
  create: "Create new",
  move: "Move to another location",
  fallback: "Manage fallback models",
  dedupe: "Remove duplicate messages",
  manifest: "Print the manifest",
  init: "First-time setup: create folders and config",
};

// Parameters for commands that take them, shown under the description.
const PARAMS = {
  "hermes:github:key": "<service> <path/to/key.pem>",
  "hermes:github:connect": "<service> <app-id> <installation-id>",
  "hermes:github:check": "<service>",
  "hermes:github:disconnect": "<service>",
  "hermes:slack:dedupe": "[service...]",
  "hermes:webapp:password": "env: HERMES_WEBAPP_USER (default admin)",
  "hermes:webapp:register": "env: HERMES_WEBAPP_URL (default http://localhost:9120)",
  "hermes:api:start": "env: API_SERVER_KEY (optional, at least 8 characters)",
  "hermes:audit": "<agent> [-p profile] [--since 'YYYY-MM-DD HH:MM'] [--until 'YYYY-MM-DD HH:MM'] [--out folder]",
  "hermes:usage:report": "[agent] [--days N] [--out folder]",
  "hermes:backup": "<agent> [output-dir] [--routines-paused]",
  "hermes:profile:create": "<agent> -p <profile>",
  "hermes:profile:export": "<agent> <repo-path> [-p profile]",
  "hermes:agent:create": "<name> [extra args for hermes profile create]",
  "hermes:agent:fallback:add": "<name> [-p <profile>]",
  "hermes:agent:fallback:list": "<name> [-p <profile>]",
  "hermes:agent:fallback:check": "<name> [-p <profile>] [--live]",
  "hermes:agent:fallback:remove": "<name> [-p <profile>]",
  "hermes:agent:fallback:clear": "<name> [-p <profile>]",
  "hermes:agent:skills": "<name> [-p <profile>]",
  "hermes:sandbox:create": "<agent> [-p <profile>] [--no-mount]",
  "hermes:sandbox:delete": "<agent> [-p <profile>] [--shared] [--force]",
  "hermes:sandbox:vault:cert": "<agent> [-p <profile>] [--shared] [--ca <file>]",
  "hermes:sandbox:vault:test": "<agent> [-p <profile>] [--shared] <owner/repo>",
  "hermes:sandbox:vault:test:push": "<agent> [-p <profile>] [--shared] <owner/repo>",
  "infisical:proxy:connect": "[https://app.infisical.com]",
  "openclaw:setup": "[args passed to setup]",
  "openclaw:compose": "[args passed to compose]",
  "vm:create": "<name>",
};

function paramsOf(name) {
  if (name in PARAMS) return PARAMS[name];
  if (name === "hermes:agent:list") return null;
  if (name.startsWith("hermes:agent:")) return "<name>";
  // Every sandbox command takes the agent and the global -p/--shared options.
  if (name.startsWith("hermes:sandbox:")) return "<agent> [-p <profile>] [--shared]";
  return null;
}

function describe(name) {
  if (FULL[name]) return FULL[name];
  const parts = name.split(":");
  // Try the longest suffix first, e.g. "vault-test-push" before "test-push" before "push".
  for (let i = 1; i < parts.length; i++) {
    const key = parts.slice(i).join("-");
    if (VERBS[key]) return VERBS[key];
  }
  return `Runs ${name}`;
}

function groupOf(name) {
  const parts = name.split(":");
  for (let i = parts.length - 1; i >= 1; i--) {
    const prefix = parts.slice(0, i).join(":");
    if (SUBGROUPS[prefix]) return SUBGROUPS[prefix];
  }
  return GROUPS[parts[0]] ?? "Other";
}

const byGroup = new Map();
for (const [name] of scripts) {
  const g = groupOf(name);
  if (!byGroup.has(g)) byGroup.set(g, []);
  byGroup.get(g).push({ name, desc: describe(name) });
}

// Longest command text on one line before its args wrap onto more lines.
const WRAP_AT = 70;

// Split args on spaces, keeping [bracketed] and 'quoted' groups together.
function splitArgs(params) {
  const tokens = [];
  let cur = "";
  let depth = 0;
  let quote = null;
  for (const ch of params) {
    if (quote) {
      cur += ch;
      if (ch === quote) quote = null;
      continue;
    }
    if (ch === "'" || ch === '"') quote = ch;
    else if (ch === "[") depth++;
    else if (ch === "]") depth--;
    else if (ch === " " && depth === 0) {
      if (cur) tokens.push(cur);
      cur = "";
      continue;
    }
    cur += ch;
  }
  if (cur) tokens.push(cur);
  return tokens;
}

// Lines for one command: the name and args, wrapped. Continuation lines sit under the args.
function wrap(name, params) {
  if (!params) return [name];
  const indent = " ".repeat(name.length + 1);
  const lines = [];
  let cur = name;
  let hasArgs = false;
  for (const tok of splitArgs(params)) {
    if (hasArgs && cur.length + 1 + tok.length > WRAP_AT) {
      lines.push(cur);
      cur = indent + tok;
    } else {
      cur += " " + tok;
    }
    hasArgs = true;
  }
  lines.push(cur);
  return lines;
}

const firstLines = new Map(scripts.map(([n]) => [n, wrap(n, paramsOf(n))]));
const width = Math.max(...[...firstLines.values()].map((l) => l[0].length));
const out = [
  "Commands: run with `pnpm run <name>`",
  "(`pnpm help` is pnpm's own help, so use `pnpm run help` for this list.)",
];
for (const [group, items] of byGroup) {
  out.push("", group);
  for (const { name, desc } of items) {
    const [head, ...rest] = firstLines.get(name);
    out.push(`  ${head.padEnd(width)}  ${desc}`);
    for (const line of rest) out.push(`  ${line}`);
  }
}
console.log(out.join("\n"));
