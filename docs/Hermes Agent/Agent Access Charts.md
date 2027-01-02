# Agent Access Charts

How the three agent teams are meant to reach GitHub without holding its credentials. GitHub and Obsidian draw these Mermaid charts when you open the file.

**Status:** this is the target, not what runs today. Nothing here is built yet. Where [Agent Vault](Agent%20Vault.md) or [Git Access](Git%20Access.md) differs, those guides still describe the earlier plan.

- [1. The three teams](#1-the-three-teams)
- [2. One request to GitHub](#2-one-request-to-github)
- [3. A Hermes code change](#3-a-hermes-code-change)
- [4. Inside a modulo or JH Experiment team](#4-inside-a-modulo-or-jh-experiment-team)
- [5. Setup order](#5-setup-order)

## 1. The three teams

Each team has its own sandboxes, Agent Vault project, proxy and GitHub access. All three projects are in one Infisical on the Mac for now.

```mermaid
flowchart LR
  subgraph teams["Agent sandboxes"]
    H["Hermes team"]
    M["Modulo team"]
    J["JH Experiment team<br/>(now tidy-little-nest)"]
  end

  subgraph vault["Agent Vault on the Mac"]
    HP["Hermes proxy"]
    MP["Modulo proxy"]
    JP["JH Experiment proxy"]
    I[("Infisical<br/>3 projects, holds the tokens")]
  end

  subgraph github["GitHub"]
    HG["Your personal account<br/>chosen repos only"]
    MG["modulo organization<br/>(exists)"]
    JG["JH Experiment organization<br/>(new)"]
  end

  H --> HP --> HG
  M --> MP --> MG
  J --> JP --> JG
  I -.->|"token"| HP
  I -.->|"token"| MP
  I -.->|"token"| JP
```

All three teams appear on GitHub as the same machine account, but each uses its own token. Until Hermes may push, it uses a read-only token from your own account instead. See [Start with Hermes](Agent%20Vault.md#start-with-hermes).

| Team | Token | What limits it |
| --- | --- | --- |
| Hermes | Classic | The paths set in Agent Vault, and both organizations blocking classic tokens |
| Modulo | Fine-grained | Modulo repositories only |
| JH Experiment | Fine-grained | JH Experiment repositories only |

## 2. One request to GitHub

The agent never sees the GitHub token. It has only a session token, which works only through its proxy.

```mermaid
flowchart TD
  A["Agent runs git push<br/>in its sandbox"] --> B{"Going through<br/>the proxy?"}
  B -->|"No"| X1["Blocked by the<br/>sandbox firewall"]
  B -->|"Yes, with the session token"| C{"Session valid?"}
  C -->|"No"| X2["Refused by the proxy"]
  C -->|"Yes"| D{"Host and repository<br/>allowed for this team?"}
  D -->|"No"| X2
  D -->|"Yes"| E["Proxy adds the<br/>GitHub token"]
  E --> F{"Allowed by GitHub's<br/>token and branch rules?"}
  F -->|"No"| X3["Refused by GitHub"]
  F -->|"Yes"| G["Done"]
```

## 3. A Hermes code change

Agents can push `hermes/*` branches and open draft pull requests. Only you can change `main`.

```mermaid
flowchart TD
  A["You ask for a change in Slack"] --> B["Engineer works on a<br/>hermes/* branch in its sandbox"]
  B --> C["Engineer pushes the branch<br/>and opens a draft pull request"]
  C --> D["Reviewer checks it"]
  D --> E{"Problems found?"}
  E -->|"Yes"| B
  E -->|"No"| F["You read the diff"]
  F --> G{"Happy with it?"}
  G -->|"No"| B
  G -->|"Yes"| H["You merge into main"]
  H --> I["You pull and run it<br/>on your Mac"]

  B -.->|"push to main"| X["Refused by the GitHub ruleset"]
  C -.->|"merge"| X
```

- **The reviewer can only comment.** It shares the GitHub account that opened the pull request, so GitHub does not count its approval.
- **Read the diff before running a branch.** `jh-ai` controls all the containers.
- **Protect the repository first, then start read-only.** Pushing comes after the proxy works. See [What to do first](Agent%20Vault.md#what-to-do-first).
- **GitHub Actions need extra steps first.** See [Repositories that use GitHub Actions](Agent%20Vault.md#repositories-that-use-github-actions). This applies to all three teams.

## 4. Inside a modulo or JH Experiment team

Both teams have the same shape. Profiles that share a sandbox also share its GitHub access, so the ones that need less get their own.

```mermaid
flowchart LR
  subgraph main["Team container"]
    subgraph shared["Shared sandbox"]
      L["lead"]
      E["engineer"]
      R["reviewer"]
      D["designer"]
    end
    subgraph qabox["QA sandbox"]
      Q["qa"]
    end
  end
  subgraph opsbox["Ops container and sandbox"]
    O["ops"]
  end
  subgraph audbox["Auditor container and sandbox"]
    U["auditor"]
  end

  P["The team's own proxy"]
  W["GitHub: push branches,<br/>open pull requests"]
  RO["GitHub: read-only"]
  S["The team's own servers"]

  shared --> P
  qabox --> P
  opsbox --> P
  audbox --> P
  P -->|"shared sandbox"| W
  P -->|"qa, ops, auditor"| RO
  O -.->|"read-only at first"| S
```

Only you can bypass the protection on `main`. **Still open:** whether modulo's other members may also approve and merge agent pull requests.

## 5. Setup order

```mermaid
flowchart TD
  P["Protect jh-ai: Actions off,<br/>rules for main and hermes/*"] --> A["Start Infisical and<br/>the Hermes proxy"]
  A --> B["Hermes: read-only access"]
  B --> C{"Does the proxy work<br/>from the sandbox?"}
  C -->|"No"| A
  C -->|"Yes"| D["Hermes: add the machine account,<br/>then allow branches and draft PRs"]
  D --> E["Modulo: protect the repos,<br/>start with a scratch repo"]
  E --> F["Modulo: auditor and ops"]
  F --> G["JH Experiment: create the organization,<br/>move the repo, rename the team"]
```

## What was checked

On 2027-01-01, the charts were written from the plan and the guides in this folder. They have not been rendered, and none of the setup has been run.
