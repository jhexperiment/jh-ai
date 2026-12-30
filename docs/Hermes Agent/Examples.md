# Hermes Agent Examples

Ways people on [r/hermesagent](https://www.reddit.com/r/hermesagent/) are using Hermes Agent, collected in December 2026. Each example links to the post or thread it came from. These are self-reported setups. Where the source explains how something was built, a *Technical* line summarizes it.

## Personal assistant

- **Proactive daily assistant.** Sorts email into cards, flags calendar clashes, follows orders and restocks, and messages only when something is worth knowing. Small scripts decide when to wake the model, and code enforces quiet hours and a daily cap. [Source](https://www.reddit.com/r/hermesagent/comments/1ymdsv8/)
  - *Technical:* Runs on an old MacBook with a custom phone app. Scripts poll every few minutes and wake the model on events. Browser work goes to a separate agent with its own macOS user account and password vault.
- **Daily and weekly briefs.** An 8 AM Telegram message lists the day's to-dos and meetings for personal life, a side business, and a day job. An evening check-in records what got done, and a Sunday planning session blocks time on the calendar. [Source](https://www.reddit.com/r/hermesagent/comments/1yu17ut/)
  - *Technical:* Scheduled jobs deliver to Telegram. To-dos and meetings come from a custom dashboard backed by a database and exposed over MCP. The Hermes config is synced daily with a private GitHub repo.
- **Family logistics.** Reads school emails and message boards and sends a reminder when the kids need to bring something. Also alerts when a spouse adds an event to the family calendar. [Source](https://www.reddit.com/r/hermesagent/comments/1yu17ut/)
  - *Technical:* Uses the connected email and calendar integrations from the same setup.
- **Email triage.** Reviews the inbox daily and surfaces only urgent mail. [Source](https://www.reddit.com/r/hermesagent/comments/1yu17ut/) Another setup has a tool-less reader turn email into clean JSON before a second agent triages it. [Source](https://www.reddit.com/r/hermesagent/comments/1yuufif/)
  - *Technical:* In the second setup, a scrubber script produces the JSON, and a separate orchestrator that cannot read email writes the tagging and filing rules.
- **Travel.** Reads a booking email, checks in for the flight when check-in opens, and sends the boarding pass. [Source](https://www.reddit.com/r/hermesagent/comments/1yrt1px/) Others build itinerary PDFs and watch flight prices [Source](https://www.reddit.com/r/hermesagent/comments/1y8wxm4/), or use Hermes as a concierge for last-minute changes while abroad. [Source](https://www.reddit.com/r/hermesagent/comments/1yt8l0j/)
  - *Technical:* The check-in setup runs Hermes in Docker on a Raspberry Pi and uses a browser MCP on the airline site, with credentials from Vaultwarden ([write-up](https://abhisaha.com/blog/self-hosted-personal-assistant-hermes)). The concierge setup uses DeepSeek and Qwen APIs.
- **Commute reports.** A dashboard combines traffic cameras, closures, and nearby ships that could raise a drawbridge. Hermes sends a personalized traffic report every 10 minutes until departure. [Source](https://www.reddit.com/r/hermesagent/comments/1ynsv14/)
  - *Technical:* Hermes reads the dashboard page and screenshots the camera feeds. Routes come from Google Maps. Runs locally on Qwen4-35B-A3B with 120K context on an RTX 3090.
- **Local event alerts.** Searches for large weekend events in selected areas and adds them to a self-hosted calendar so the family can avoid the crowds. [Source](https://www.reddit.com/r/hermesagent/comments/1yoj94b/)
  - *Technical:* Writes to a Radicale calendar and reminders server that syncs to an iPhone. Hermes and Honcho memory run on Proxmox.
- **Appointments and errands.** Books haircuts through a skill that shows the barber's next openings. [Source](https://www.reddit.com/r/hermesagent/comments/1ynsv14/) Also tracks gift deliveries [Source](https://www.reddit.com/r/hermesagent/comments/1yt8l0j/) and files insurance claims for chiropractor visits. [Source](https://www.reddit.com/r/hermesagent/comments/1yv3txc/)
  - *Technical:* The haircut and package-tracking workflows are saved as reusable Hermes skills.
- **Keeping in touch.** Keeps a directory of people, checks when each was last contacted by email, text, or call, and looks weekly for news such as a new job. [Source](https://www.reddit.com/r/hermesagent/comments/1yp205g/)
  - *Technical:* Reads SMS through Beeper and call logs through Termux on Android. News comes from weekly LinkedIn and web searches.
- **Follow-ups on open threads.** The Afterthought plugin reviews a chat after it goes quiet and later checks on anything still open. [Source](https://www.reddit.com/r/hermesagent/comments/1yrw1kf/)
  - *Technical:* Read-only plugin capped at three messages a day. Tested with Hindsight memory, and `/afterthought why` shows dropped ideas. Each run uses about 50K input tokens. [Repo](https://github.com/MrNutellaKeks/hermes-afterthought)
- **Ready-made proactive assistant.** Project Ruby is an open-source Hermes profile that sends morning briefs, plans the day, and prepares meeting briefs. [Source](https://www.reddit.com/r/hermesagent/comments/1ysq0yn/)
  - *Technical:* Supports Todoist, Apple Reminders, TickTick, and Hermes Kanban, and delivers over iMessage, Telegram, Discord, or Matrix. Works with local models through Ollama, LM Studio, or vLLM. Tested on Hermes 1.0.x. [Repo](https://github.com/AtlasOmnia/ruby-for-hermes)

## Money and paperwork

- **Tax preparation.** Collects receipts through the year and helps prepare a tax return for review. [Source](https://www.reddit.com/r/hermesagent/comments/1yrt1px/)
  - *Technical:* Email triage files receipts into a dedicated folder. Hermes then prepares the German return in SteuerGo, which imports much of the data from ELSTER, and waits for Telegram approval before submitting.
- **Document archive.** Organizes bills, invoices, and receipts so they can be queried later, and reviews recurring subscriptions. [Source](https://www.reddit.com/r/hermesagent/comments/1yrt1px/)
  - *Technical:* Keeps a one-line index per document with key facts and its location. Files are renamed with the date first and stored in receipt folders or Nextcloud. Rarely used documents are fetched on demand.
- **Personal finance.** The Hermes Finance plugin parses PDF statements locally and reports spending, cash flow, and forecasts. [Source](https://www.reddit.com/r/hermesagent/comments/1y9g91d/)
  - *Technical:* Connects accounts through SimpleFIN or Plaid and supports custom categories and multiple currencies. [Repo](https://github.com/apelabs-dev/hermes-finance)
- **Selling used items.** Turns a few photos into a marketplace listing and handles the buyer conversations. [Source](https://www.reddit.com/r/hermesagent/comments/1yrt1px/)
  - *Technical:* Photos arrive over Telegram. Hermes looks up the original price, gets OLX credentials from Vaultwarden, creates the ad with a browser MCP, and waits for approval before posting.
- **Energy savings.** Watches for an energy provider's email about peak-usage sessions and signs up automatically. [Source](https://www.reddit.com/r/hermesagent/comments/1ynsv14/)
  - *Technical:* Watches for Octopus Energy emails and hands the sign-up to browser automation.
- **Life admin.** Handles warranty claims, customer service emails, car records, and reminders to cancel subscriptions. [Source](https://www.reddit.com/r/hermesagent/comments/1y8wxm4/)
  - *Technical:* Customer service contact goes through email. Part of the always-on setup described under solo startup operations.

## Business operations

- **Solo startup operations.** Drafts email replies and flags scams, finds leads, reviews contracts, tracks deliverables, and creates invoices. Sending email is blocked. [Source](https://www.reddit.com/r/hermesagent/comments/1y8wxm4/)
  - *Technical:* Runs 24/7 on an old Linux desktop with cloud models, mainly Opus 5.5. Leads come from Hunter and LinkedIn over API or MCP. Hermes drives a real Chrome window and pings the owner to handle logins over VNC.
- **Client management.** Creates a Drive folder and agenda for each new client, keeps the agenda in sync with a to-do dashboard, and briefs the owner before every meeting. [Source](https://www.reddit.com/r/hermesagent/comments/1yu17ut/)
  - *Technical:* The dashboard's database is shared by Hermes and Claude through MCP. Google Drive holds the client folders and agendas.
- **Lead generation.** Sends 10 leads each Friday with a suggested angle. Ratings on each batch update the skill. [Source](https://www.reddit.com/r/hermesagent/comments/1yu17ut/)
  - *Technical:* Leads are based on an ideal customer profile and stored in the dashboard. Apollo is one of the connected tools.
- **Real estate brokerage.** A non-coder runs a team of bots for marketing, transaction coordination, and routine operations through a shared job queue. Bots stop for approval before sending outside messages, spending money, or deleting anything. [Source](https://www.reddit.com/r/hermesagent/comments/1yipw6u/)
  - *Technical:* Each worker is an isolated Hermes profile on one Linux machine. A project manager profile assigns work from a shared SQLite job queue, and profiles share a filesystem for handoffs. Scripts and cheaper models do most of the work.
- **Car wash operations.** A dedicated agent tracks inventory, sales, wash counts, and system health. [Source](https://www.reddit.com/r/hermesagent/comments/1yrcz4x/)
  - *Technical:* One of eight Hermes profiles in the specialist team setup. Each profile can use its own model.
- **Monthly profit and loss.** A scheduled workflow produces the monthly P&L for a small business. [Source](https://www.reddit.com/r/hermesagent/comments/1yp2wr6/)
  - *Technical:* Built from a few scripts, one skill, a schedule, and rules for when the agent must stop and ask.
- **Client hosting.** Maps client deployments, verifies backups, migrates servers, and provisions new clients from an env file. [Source](https://www.reddit.com/r/hermesagent/comments/1ynsv14/)
  - *Technical:* Takes snapshots before changes. Nightly cron jobs check Backblaze B2 backups and report failures on Telegram.
- **Job search.** A weekday email checks the inbox for updates on applications and lists new matching roles with any gaps. [Source](https://www.reddit.com/r/hermesagent/comments/1yug0zj/)
  - *Technical:* Started as a skill that pulled application details from a custom memory system, then was automated into a daily email.

## Content and marketing

- **Social media management.** Edits reels from real footage, writes captions, keeps a content calendar, and schedules approved posts for small businesses. [Source](https://www.reddit.com/r/hermesagent/comments/1yvim2o/)
  - *Technical:* Controlled over WhatsApp. Schedules posts through Meta Business Suite and LinkedIn in a real browser, and checks whether a post exists after a dropped connection.
- **Blog pipeline.** Checks an idea for keywords and overlap with existing pages, drafts in Google Docs, revises from comments, publishes after approval, and schedules promotional posts. [Source](https://www.reddit.com/r/hermesagent/comments/1yu17ut/)
  - *Technical:* Ideas come in over Telegram, drafts live in Google Drive, and Buffer schedules the X and Substack posts.
- **Content production.** Researches topics, fact-checks scripts, and reports on performance. [Source](https://www.reddit.com/r/hermesagent/comments/1y8wxm4/)
  - *Technical:* Reports go to a custom app Hermes built. The same setup also maintains PostHog dashboards and Jira sprints.
- **Community moderation.** r/hermesagent's own moderator bot applies flair, reviews the mod queue, and posts summaries and digests. [Source](https://www.reddit.com/r/hermesagent/comments/1yp2wr6/)
  - *Technical:* An isolated profile with its own credentials runs 21 scheduled jobs. The model writes a proposal file and a script applies it. A second model family checks flair, and each run has action caps and a pause file.
- **LinkedIn group management.** Adds judgment to an existing n8n workflow for running a sales community. [Source](https://www.reddit.com/r/hermesagent/comments/1yt8l0j/)
  - *Technical:* LinkedIn has no API for group management, so Hermes sits inside the existing n8n workflow.

## Software development

- **Feature delivery.** Works through a GitHub epic, opens stacked PRs, has a second model review them, and fixes the feedback before a human merges. [Source](https://www.reddit.com/r/hermesagent/comments/1y8wxm4/)
  - *Technical:* The same setup runs end-to-end tests, load tests, security audits, and SEO scans. It has about 130 skills that are updated after corrections.
- **Maintenance sweeps.** A coordinator found 48 issues across four repositories and split them among nine workstreams that implement, test, and open PRs. [Source](https://www.reddit.com/r/hermesagent/comments/1yph9wn/)
  - *Technical:* Uses Conduit's Bot Mode. A persistent coordinator manages long-running workstreams, each with its own session, context, and subagents.
- **Delegating to coding agents.** Calls Antigravity CLI as a subagent for long coding jobs. [Source](https://www.reddit.com/r/hermesagent/comments/1yr0ilu/) Another setup has a Hermes coder manager launch OpenCode inside a Docker container. [Source](https://www.reddit.com/r/hermesagent/comments/1yotatd/)
  - *Technical:* Antigravity is connected with the official Hermes skill and uses a Google plan's quota. The OpenCode setup mounts repositories into the container and uses a separate Hermes orchestrator for planning and Git.
- **Internal tools.** Builds dashboards and small apps, such as a menu bar tracker for AI spending. [Source](https://www.reddit.com/r/hermesagent/comments/1yoj94b/)
  - *Technical:* Hermes built, tested, and reviewed the menu bar app, which tracks monthly Anthropic and OpenAI spending.
- **Research-driven app building.** Reviewed studies on addiction before starting work on a free iOS app. [Source](https://www.reddit.com/r/hermesagent/comments/1ynsv14/)
- **Always-on engineering team.** About 25 profiles cover development, QA, devops, project management, and admin on one VM, coordinated through Kanban and Discord. [Source](https://www.reddit.com/r/hermesagent/comments/1yupirm/)
  - *Technical:* The hermes-hive-ops kit adds shared profile rules, a job that unsticks Kanban cards, quota-based pausing, and secrets sealed with systemd-creds. [Repo](https://github.com/rohitxsh/hermes-hive-ops)
- **Project status view.** The Pilotage plugin shows what shipped, what is running, and what is waiting on a decision. [Source](https://www.reddit.com/r/hermesagent/comments/1yv72we/)
  - *Technical:* Reads Kanban and native projects live inside the Hermes Webapp. Configured in `pilotage.yaml` and installed with `hermes plugins install Zacaria/hermes-pilotage`. [Repo](https://github.com/Zacaria/hermes-pilotage)

## Homelab and security

- **Homelab inventory.** Documents hypervisors, containers, NAS devices, and smart home gear, reusing and building n8n workflows for access. [Source](https://www.reddit.com/r/hermesagent/comments/1yqmxrf/)
  - *Technical:* SSH and API credentials stay inside n8n, which runs in Docker on a separate host. The model is Inkling 2 Mini on oMLX on a Mac mini.
- **Monitoring and repairs.** Runs a k3s cluster on Proxmox, fixes a camera recorder, and sets up backups. [Source](https://www.reddit.com/r/hermesagent/comments/1y8wxm4/) Others watch backup status and storage and send Telegram alerts. [Source](https://www.reddit.com/r/hermesagent/comments/1yoj94b/)
  - *Technical:* The first setup also keeps a password manager updated and runs Git backups. The second runs on Proxmox and watches secondary and OneDrive offsite storage.
- **Dependency map.** Records traffic, services, and sensor data over time to trace outages and simulate failures. [Source](https://www.reddit.com/r/hermesagent/comments/1yt8l0j/)
  - *Technical:* A custom time-based relational database with a web UI. Steady traffic between pods marks a strong dependency. Hermes runs in a VM with Mnemosyne memory.
- **Daily security audit.** Looks for new devices, pending updates, and unknown SSH connections, then ranks the findings. [Source](https://www.reddit.com/r/hermesagent/comments/1ypgzz5/)
  - *Technical:* Scans the network and checks Proxmox servers and containers for updates. A similar setup in the same thread connects CrowdSec, Wazuh, Grafana, and Scanopy over MCP.
- **Vulnerability triage.** Checks whether each new advisory affects the version and features actually in use, patches critical internet-facing issues, and queues the rest for approval. [Source](https://www.reddit.com/r/hermesagent/comments/1ypgzz5/)
  - *Technical:* OpenCVE, GitHub Security Advisories, and Diun post into Matrix. Automatic patching applies to internet-facing issues rated 9+, on the KEV list, with a public exploit, or with EPSS over 50%.
- **Readable firewall logs.** Summarizes OPNsense logs weekly in plain language with severity ratings. [Source](https://www.reddit.com/r/hermesagent/comments/1ypgzz5/)
  - *Technical:* A custom triage tool reads the logs once a week and classifies findings as high, medium, or low.
- **Single sign-on setup.** Configured Authentik across a stack of self-hosted services. [Source](https://www.reddit.com/r/hermesagent/comments/1ynsv14/)
  - *Technical:* Covers the *arr apps, Immich, and paperless-ngx, with a customized landing page.

## Home and devices

- **Whole-home voice assistant.** Connects smart speakers and vintage phones to one agent, with per-person memory, shared lists, recipes, transit times, and a gym tracker. [Source](https://www.reddit.com/r/hermesagent/comments/1ypxet3/)
  - *Technical:* Phones connect through Asterisk. Parakeet handles speech recognition and Piper handles synthesis, with a local Qwen4 model. A plugin keeps the KV cache warm for voice and text. [Repo](https://github.com/JesseCake/hermes_supernova_intercom)
- **Smart home control.** Runs heating, air conditioning, lights, the TV, and cameras from a PC, phone, or watch. [Source](https://www.reddit.com/r/hermesagent/comments/1yrt1px/)
  - *Technical:* Over 70 tools. Runs on a local Qwen4 9B, with a cloud DeepSeek model for coding during setup.
- **Spare Android phone.** An old phone on USB lets Hermes use mobile apps, receive verification texts, make calls, and buzz in deliveries. [Source](https://www.reddit.com/r/hermesagent/comments/1yop22g/)
  - *Technical:* Uses Android debugging to see and control the screen, now over Wi-Fi. A $30 yearly SIM provides calls and SMS, and a separate agent is dedicated to the phone.
- **Dedicated Windows PC.** An MCP server gives Hermes desktop control of a separate Windows machine. [Source](https://www.reddit.com/r/hermesagent/comments/1yoklbf/)
  - *Technical:* Windows Skydive uses Microsoft's HCU for accessibility controls, screenshots, mouse, and keyboard. Connects over localhost, LAN, or a VPN. [Repo](https://github.com/DollarAkshay/Windows-Skydive)
- **Car assistant.** An agent for an older Tesla handles navigation, media, and service reminders. [Source](https://www.reddit.com/r/hermesagent/comments/1ynsv14/)
  - *Technical:* A custom Android assistant app routes wake words to each agent and runs simple phone commands without calling the model.
- **3D printing.** Finds models, sends them to the printer, and checks on prints. [Source](https://www.reddit.com/r/hermesagent/comments/1y8wxm4/)
- **Device repair.** Revived a 2012 Kindle with KOReader and documented the process. [Source](https://www.reddit.com/r/hermesagent/comments/1yudpgv/)
  - *Technical:* Ran locally on a DGX Spark with the Kindle attached to a Mac. Hermes backed up the device, verified hashes, and installed KOReader alongside the stock firmware.
- **Status display.** Reworked the firmware of a $5 clock to show weather, machine stats, cron progress, and the agent's status. [Source](https://www.reddit.com/r/hermesagent/comments/1yt8l0j/)
  - *Technical:* A 240×240 IoT clock paired with Hermes on a headless Ubuntu laptop, using DeepSeek.
- **Desk robot.** A StackChan robot provides a voice interface to the same agent used in chat. [Source](https://www.reddit.com/r/hermesagent/comments/1yt97pv/)
  - *Technical:* Adapted firmware connects to a voice server on a NAS, which does speech recognition and speaker identification before passing text to Hermes. [Repo](https://github.com/YW-Rainbow/stackchan-hermes-ko)

## Media and creative work

- **Photo and music cleanup.** Inventoried 10,000 photos and videos, moved camera photos into Immich, retagged 4,400 tracks, and set up verified backups. [Source](https://www.reddit.com/r/hermesagent/comments/1ya0aug/)
  - *Technical:* Hermes wrote Python scripts that read EXIF metadata and fingerprint audio. It used shell, Docker, and SSH access, and verified backups with checksums. Ran on DeepSeek V4.1 Flash.
- **File tidying.** A weekly job sorts the downloads folder on a small model. [Source](https://www.reddit.com/r/hermesagent/comments/1yq46vl/)
  - *Technical:* Claude Haiku and Sonnet produced the same result, and Haiku was faster and cheaper.
- **3D animation.** One conversation coordinates animator, modeler, and critic subagents working in Blender, while a Python script manages shot ownership and checks. [Source](https://www.reddit.com/r/hermesagent/comments/1yva32l/)
  - *Technical:* Each animator gets its own `delegate_task` call and writes one Python file per shot for Blender. Shared files are frozen with SHA-1 hashes, and critics return JSON scores. [Skill](https://github.com/remi-kailli/blender-procedural-animation-skill)
- **Image editing.** A skill splits a flat poster into editable layers for recoloring, headline changes, and export. [Source](https://www.reddit.com/r/hermesagent/comments/1yu1tua/)
  - *Technical:* Uses the `sn-image-to-layers` skill with a separate image model set under `image_gen.openai.model`. Exports PNG and SVG. [Repo](https://github.com/OpenSenseNova/SenseNova-Skills)
- **Drum charts.** Turns a song into a DTXMania chart, a drumless backing track, and MIDI, then verifies the exports match. [Source](https://www.reddit.com/r/hermesagent/comments/1ynsv14/)
  - *Technical:* The SongToDTX tool maps tempo bar by bar and uses MVSEP for stem separation. [Repo](https://github.com/Jugulator1138/DTX_Song_Creator)
- **Music server.** Set up a Navidrome server from a Telegram chat on the way home from a concert. [Source](https://www.reddit.com/r/hermesagent/comments/1y9rv84/)
  - *Technical:* Playback is through the Amperfy app.

## Learning, research, and health

- **University admin.** Syncs room changes, Zoom links, and recordings to a calendar, requests library rooms, and downloads course material for offline use. [Source](https://www.reddit.com/r/hermesagent/comments/1ytyn56/)
  - *Technical:* Course material is uploaded to OneDrive and synced for offline access.
- **Study tools.** Creates flashcards for Mochi or Anki and watches journals for new articles. [Source](https://www.reddit.com/r/hermesagent/comments/1ytyn56/)
  - *Technical:* Mochi's API is used for flashcards. A skill scans chosen journals and can save articles to Readwise Reader.
- **Subject tutors.** Separate agents cover different subjects, each with its own material in an Obsidian vault. [Source](https://www.reddit.com/r/hermesagent/comments/1ytyn56/)
  - *Technical:* Each agent's material sits in its own part of the vault, and handwritten Goodnotes notes are exported as PDFs.
- **Genealogy.** Traces family lines through old records, translates handwriting, and cites documents for each claim. [Source](https://www.reddit.com/r/hermesagent/comments/1yt8l0j/)
  - *Technical:* Mostly DeepSeek V4.1 Flash, with MiMo 2.6 Flash for vision. Hard-to-read images were checked manually with Gemini. [Sample report](https://line.2319249.xyz/samples/Vigneault-Research-Findings.pdf)
- **Knowledge base.** An MCP-backed vault serves personal and company documentation to Hermes. [Source](https://www.reddit.com/r/hermesagent/comments/1ynqs2j/)
  - *Technical:* Company Brain supports shared and personal vaults, folder permissions, propose-only writes, versioned documents, and an audit log. [Repo](https://github.com/lucasfth/company-brain)
- **Training analysis.** Uses Apple Health and intervals.icu data to compare workouts, chart routes, and suggest rest days. [Source](https://www.reddit.com/r/hermesagent/comments/1yt8l0j/)
  - *Technical:* Connects to intervals.icu with an API key. Hermes wrote a Python script to generate route maps and elevation graphs from GPS data. Runs on a local Qwen 4.
- **Year in review.** The Hermes Wrapped skill searches past sessions and produces a reflection and an HTML report. [Source](https://www.reddit.com/r/hermesagent/comments/1yu0ptr/)
  - *Technical:* Uses the built-in `session_search` tool. Install with `hermes skills install Neeeophytee/last-1-year/hermes-wrapped`. [Repo](https://github.com/Neeeophytee/last-1-year)

## Ways to reach the agent

- **Topic lanes.** One agent in a Telegram group with about 20 topics, each with its own history and instructions. [Source](https://www.reddit.com/r/hermesagent/comments/1ypxxz7/)
  - *Technical:* All topics share one agent and its memory. The agent can post into the matching topic on its own.
- **Specialist team.** Eight agents cover engineering, operations, editing, research, business, home, and voice. [Source](https://www.reddit.com/r/hermesagent/comments/1yrcz4x/) The configs are shared in a [follow-up post](https://www.reddit.com/r/hermesagent/comments/1ys454r/).
  - *Technical:* A plugin lets profiles delegate work to each other and return results to the original conversation. The engineering agent uses Codex, and the voice agent connects to Echo devices and Home Assistant. [Repo](https://github.com/majorminorlabs/hermes-bot-team)
- **Phone call alerts.** Calls the owner when something urgent needs attention. [Source](https://www.reddit.com/r/hermesagent/comments/1yoclna/)
  - *Technical:* The hermes-call app connects to your own server, and call rules are set in Hermes. The incoming call feature needs an Apple or Android developer account. [Repo](https://github.com/delzacbrown-ship-it/hermes-call)
- **Smartwatch.** Bitty puts voice chat, reminders, and approvals on a Wear OS watch. [Source](https://www.reddit.com/r/hermesagent/comments/1yo0fw5/)
  - *Technical:* Self-hosted with Docker Compose. Messages reach the watch over web push, and fixed commands such as turning off lights skip the model. [Repo](https://github.com/avilabss/bitty.cool)
- **Desktop overlay.** Magic Cursor opens a remote Hermes agent with a mouse shake and shares the current screen context. [Source](https://www.reddit.com/r/hermesagent/comments/1yezbeg/)
  - *Technical:* A 6 MB local client connects to Hermes on a VPS and can read the active window and control the computer.
- **Family access.** Hervi is a simplified iPhone chat app so a family member can use Hermes without managing it. [Source](https://www.reddit.com/r/hermesagent/comments/1ynxh8w/)
  - *Technical:* Each person gets a separate profile and joins by scanning an invite code. An optional plugin gives Hermes access to Reminders, Calendar, and other iPhone features. Requires iOS 26, and the App Store app did not yet support Hermes 1.x when posted. [Plugin](https://github.com/dillonbrowne/hervi-plugin)

## Common practices

- **Start with one recurring chore.** Do it with Hermes in chat, save corrections into a skill, and only then schedule it. [Source](https://www.reddit.com/r/hermesagent/comments/1yp2wr6/)
  - *Technical:* Run new jobs in shadow mode first, logging what they would do to a ledger before letting them act.
- **Use scripts for mechanical steps.** Let scripts handle repeatable work and call the model for judgment or exceptions. [Source](https://www.reddit.com/r/hermesagent/comments/1yph9wn/)
  - *Technical:* Have Hermes write the script and run it on cron or a poller. The script then asks Hermes to review the output.
- **Gate risky actions outside the model.** Require approval for sending messages, spending money, and deleting, enforced by code or a separate service. [Source](https://www.reddit.com/r/hermesagent/comments/1yv3txc/)
  - *Technical:* One setup routes mail through Dakia, which holds outgoing messages until the owner approves them.
- **Treat email as untrusted input.** Use read-only access and keep the step that reads email away from tools that can act. [Source](https://www.reddit.com/r/hermesagent/comments/1ymdsv8/)
  - *Technical:* A classifier scores each email, fixed thresholds decide what passes, and the step that writes summaries has no tools.
- **Expect maintenance.** Several users report that complex multi-agent setups take ongoing troubleshooting. [Source](https://www.reddit.com/r/hermesagent/comments/1yvvl7o/)
  - *Technical:* The example ran several specialist agents in a Proxmox LXC and found that simple handoffs between them needed custom workarounds.

For more examples, see the weekly "What have you done with Hermes Agent this week?" threads on Fridays.
