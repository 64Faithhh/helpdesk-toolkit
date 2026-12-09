# Help Desk Toolkit: Design

Date: 2026-12-08. Owner: Faith (64Faithhh). Portfolio project 2 of the one-per-month roadmap (Feb slot).

## Intent and why

Faith is an Information Systems student applying for IT help desk jobs. This repo should look like real help desk work: account onboarding and offboarding in Active Directory, and ticket triage in ServiceNow. Recruiters and interviewers should see working scripts, tests, CI, and screenshots of real results in a lab. Faith is a beginner who learns by building. Every step gets explained plainly, and Faith must be able to explain all the code in an interview.

Pattern to match: https://github.com/64Faithhh/terraform-aws-lab (modules, mocked tests, lint CI, README with Mermaid diagram and screenshots, `docs/superpowers/` specs and plans).

## Goals

1. **Onboarding:** a CSV of new hires goes in. Each person gets an AD user in their department OU, added to department groups, with a temporary password they must change at first logon. Every run is logged.
2. **Offboarding:** one or more usernames go in. Each account is disabled (not deleted), its groups are removed and recorded, it moves to a Disabled Users OU, and its description gets the date and an optional ticket number. Every run is logged.
3. **Ticket triage:** pull new, unassigned incidents from a ServiceNow Personal Developer Instance (PDI). Score them with rules, then set impact, urgency and assignment group, and add a work note that explains why.
4. **Stretch (last; cut if time runs short):** find "New hire" tickets in ServiceNow, run onboarding for that person, and resolve the ticket with a note.
5. Every script that changes something has a dry run.
6. Tests run in GitHub Actions with no AD and no ServiceNow (mocks and fake data only).
7. The README has a Mermaid diagram, setup steps, screenshots, "what I learned", and 1–2 resume bullets.

## Non-goals

- No GUI or web app.
- No Entra ID, Microsoft 365, email, or Exchange.
- No account deletion. Offboarding only disables.
- No real people or company data. All names and tickets are fake.
- No certifications anywhere in the plan.

## Anti-goals (failure even if it works)

- A password, `.env` file, or ServiceNow login committed to git.
- A script that changes AD or ServiceNow with no dry run.
- Scope that cannot be finished in about a month of spare hours.
- Code Faith cannot explain line by line.
- Any spend above $0.

## Constraints

- **Cost: $0.** VirtualBox (free). Windows Server 2025 Evaluation (free for 180 days; rebuild or rearm after). ServiceNow PDI (free). GitHub Actions free minutes on a public repo.
- **Host PC:** Windows 11 Home, i7-13700F, 32 GB RAM, 372 GB free disk. VirtualBox is not installed yet. Python 3.14, PowerShell 5.1, uv and git are installed. The gh CLI is not installed.
- **Windows 11 Home cannot run Hyper-V and does not officially support RSAT** (the AD admin tools). So the **AD scripts run inside the domain controller VM**, where the ActiveDirectory module exists. The Python triage runs on the host.
- **The ServiceNow PDI sleeps when idle** and is reclaimed after a stretch of no use (about 10 days; check the current rule at signup). Nothing important may live only in the PDI: the seed script rebuilds the demo tickets.
- **Scripts must work on Windows PowerShell 5.1** (the version on Windows Server and Faith's PC). They should also pass on PowerShell 7 in CI.
- **Repo:** `C:\Users\tebif\OneDrive\Documents\GitHub\helpdesk-toolkit`. Faith creates the empty public repo at github.com/new; Claude pushes. Commit or push only when Faith asks.

## Approaches considered

| Approach | Trade-off | Decision |
|---|---|---|
| **A. PowerShell for AD, Python for triage** | Each language fits its job and job ads ask for both. Costs 2 languages and 2 test tools. | **Picked by Faith.** |
| B. All PowerShell (triage via `Invoke-RestMethod`) | 1 language, simpler. No Python on show; data work is clunkier. | Not picked. |
| C. All Python (AD via LDAP) | Rare at help desks and awkward. Works against "looks like real work". | Dropped. |

Target choices, also decided by Faith: a **real AD lab VM** (not a fake CSV directory) and a **ServiceNow PDI** (not a local ticket file).

## Design

### Repo layout

```
helpdesk-toolkit/
  ad/                              PowerShell module HelpdeskAD
    HelpdeskAD.psd1 / .psm1
    Public/New-HelpdeskUser.ps1    onboarding
    Public/Disable-HelpdeskUser.ps1  offboarding
    Private/...                    username, password, logging helpers
    config/departments.psd1        department -> OU path + groups
    tests/*.Tests.ps1              Pester 5, AD cmdlets mocked
  triage/                          Python package (uv project)
    src/helpdesk_triage/           rules, ServiceNow client, CLI
    rules.toml                     scoring rules (keywords, VIPs, group routing)
    tests/                         pytest, fake tickets, no network
  lab/
    Build-LabDomain.ps1            OUs, groups, sample users inside the DC
    seed/tickets.json              ~30 fake incidents
    seed_tickets.py                loads them into the PDI (and can clean them up)
  samples/new-hires.csv            fake new hires
  .github/workflows/ci.yml
  docs/screenshots/, docs/superpowers/
  .env.example                     ServiceNow URL/user placeholders; .env is gitignored
  README.md
```

### Lab (inside VirtualBox)

- One VM: Windows Server 2025 Evaluation promoted to a domain controller. Rough size: 2 vCPU, 4 GB RAM, 60 GB disk.
- `Build-LabDomain.ps1` creates:
  - the OU tree: `Corp` > `Users` > one OU per department (Sales, IT, HR, Finance), plus `Corp` > `Disabled Users`
  - department groups (e.g. `GG-Sales`, `GG-IT`)
  - a few existing users, so offboarding has someone to work on

  It is safe to run twice.
- The repo gets into the VM by `git clone` or a VirtualBox shared folder (builder's call).

### Onboarding: `New-HelpdeskUser`

- Input: a CSV with `FirstName, LastName, Department, Title, Manager (optional)`.
- Username: first initial + last name, lowercase, letters only. If that name is taken, add a number (`jdoe`, `jdoe2`).
- Department maps through `config/departments.psd1` to its OU and groups. An unknown department is an error for that row; other rows go on.
- Temporary password: random, meets the domain policy, "must change at next logon". It is **shown once on screen and never written to the log**. (Claude's call: a help desk would hand it over in person.)
- Dry run: `-WhatIf` (`SupportsShouldProcess`), so nothing changes.
- Log: one line per action to `logs/` as CSV. Fields: time, who ran it, action, user, result, error. `logs/` is gitignored.

### Offboarding: `Disable-HelpdeskUser`

- Input: one or more usernames (pipeline OK), optional `-Ticket INC0010001`.
- Steps:
  1. disable the account
  2. record the current groups in the log, then remove them (except Domain Users)
  3. reset the password to a random value
  4. set the description to `Disabled YYYY-MM-DD by helpdesk-toolkit [ticket]`
  5. move the account to `Disabled Users`
- An account that is already disabled is skipped with a note, not an error.
- `-WhatIf` and logging are the same as onboarding.

### Triage (Python)

- Talks to the ServiceNow Table API (`/api/now/table/incident`) with basic auth. Login comes from `.env` (URL, user, password).
- Picks only incidents in state New with no assignment group, so re-runs don't touch tickets already triaged.
- Scoring rules live in `rules.toml` (read with the built-in `tomllib`):
  - **Impact:** keywords meaning many people ("whole floor", "everyone", "all users") make it High. Default is Low.
  - **Urgency:** keywords like "down", "can't work", "outage" make it High. Caller on the VIP list bumps it one level.
  - **Routing:** keywords pick the group (e.g. VPN/wifi → Network, printer/laptop → Hardware, password/locked/access → Service Desk). Fallback is Service Desk.
- Sets `impact` and `urgency` (ServiceNow works out Priority from them) and `assignment_group`. It adds a work note listing the rules that matched.
- CLI: `helpdesk-triage --dry-run` prints a table of what it would change; without the flag it writes. The run summary prints counts.
- The scoring logic is a pure function (ticket in, decision out), so tests need no network.

### Stretch: new-hire tickets

- A PowerShell script in the DC VM asks ServiceNow (with `Invoke-RestMethod`) for incidents whose short description starts with `New hire:` and carries name/department in a fixed format. It calls `New-HelpdeskUser` for each, then resolves the ticket with a work note (username created; password handed over separately). Dry run supported.

### Tests and CI

- **PowerShell:** Pester 5. The ActiveDirectory cmdlets are not on the CI runner, so tests define stub functions and mock them. Tests cover:
  - username clashes
  - unknown department
  - `-WhatIf` makes no changes
  - offboarding removes groups and moves the user
  - already-disabled users are skipped

  PSScriptAnalyzer lint runs too.
- **Python:** pytest on the rules (sample tickets → expected impact/urgency/group), the dry-run path, and the client with HTTP faked. Lint and format check with ruff.
- **`ci.yml`:** two jobs on push and pull request.
  - `windows-latest`: Pester and PSScriptAnalyzer.
  - `ubuntu-latest`: uv, ruff, pytest.

  No secrets in CI, and nothing touches AD or ServiceNow.

### README

- Mermaid diagram: CSV → onboarding → AD; ServiceNow → triage → ServiceNow; new-hire ticket → onboarding (stretch).
- Setup steps: VirtualBox, Server eval, promote the DC, run `Build-LabDomain.ps1`, sign up for the PDI, fill in `.env`, seed tickets.
- Screenshots:
  - AD Users and Computers showing new users
  - a dry-run output
  - a triaged ticket with its work note
  - green CI
- Sections for "What I learned" and resume bullets.

### Rough schedule (about 4 weeks of spare hours)

1. Week 1: VirtualBox + DC + `Build-LabDomain.ps1` + onboarding with tests.
2. Week 2: offboarding + CI.
3. Week 3: PDI + seed + triage with tests.
4. Week 4: stretch (or cut), screenshots, README, resume bullets, push.

## Calls made after the builder check (Claude's calls; Faith can change them)

1. **Password policy:** the lab keeps the Server 2025 default domain policy; `Build-LabDomain.ps1` does not change it. The generator makes 16-character passwords with upper, lower, digit and symbol, which pass any normal policy. Tests check length and character classes.
2. **ServiceNow login:** triage runs as a dedicated integration user (e.g. `svc_helpdesk_triage`) with the `itil` role, not `admin`. Faith creates it by hand in the PDI as a README setup step. This shows least privilege (give a tool only the access it needs).
3. **Assignment groups:** `rules.toml` stores group *names*. Once per run, the client looks up each name's sys_id in `sys_user_group` and fails clearly if a name is missing. Use groups a fresh PDI already has (check at signup; expected: Network, Service Desk, Hardware, Software).
4. **VIP:** use ServiceNow's own `caller_id.vip` flag (query with `sysparm_fields` including `caller_id.vip`), not a static list. The seed script marks 1–2 demo callers as VIP and uses them on some tickets.
5. **Stretch ticket format:** short description `New hire: First Last | Department | Title`. Manager is left blank. A ticket that doesn't parse gets a work note and is skipped.
6. **Errors and "who ran it":** a bad row (unknown department, user not found) is logged as an error and the run continues. The exit code is non-zero if any row failed. "Who ran it" = `$env:USERDOMAIN\$env:USERNAME`.

## Left to the builder

- Domain name (e.g. `corp.lab`), VM sizing details, and how the repo gets into the VM.
- Exact keywords, VIP list, and group names in `rules.toml` and `departments.psd1`, matched to the groups a fresh PDI has.
- Python package/CLI structure, HTTP library choice (`requests` or stdlib), pinned versions.
- Log file naming.
