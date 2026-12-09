# Help Desk Toolkit Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build a public portfolio repo with AD onboarding/offboarding scripts (PowerShell), ServiceNow ticket triage (Python), mocked tests, CI, and a README with a diagram and screenshots.

**Architecture:**
- `ad/` holds a PowerShell module, `HelpdeskAD`, that runs inside a VirtualBox domain controller VM. In CI it is tested against stub AD commands.
- `triage/` holds a uv Python package, `helpdesk_triage`, that runs on the host PC and talks to a ServiceNow Personal Developer Instance (PDI) through the Table API. Its scoring is a pure function, tested offline.
- One GitHub Actions workflow runs both test suites.

**Tech Stack:**
- PowerShell 5.1 + 7, Pester 5, PSScriptAnalyzer, ActiveDirectory module (VM only)
- Python 3.12+ via uv, `requests`, `python-dotenv`, pytest, ruff
- GitHub Actions, VirtualBox, Windows Server 2025 Evaluation, ServiceNow PDI

**Spec:** `docs/superpowers/specs/2026-12-08-helpdesk-toolkit-design.md`

## Global Constraints

- Cost $0. Never commit `.env`, passwords, or logs. `.gitignore` has `.env`, `logs/`, `*.log`, `.venv/`, `__pycache__/`.
- Every script that changes AD or ServiceNow supports a dry run: `-WhatIf` for PowerShell, `--dry-run` for Python.
- PowerShell must run on Windows PowerShell 5.1 and on PowerShell 7. That rules out `??`, ternaries, and `-Parallel`. Use `Import-PowerShellDataFile` for config.
- The module must import on a machine without the ActiveDirectory module. That rules out `#Requires -Modules ActiveDirectory`.
- No `Write-Host` (PSScriptAnalyzer). Use `Write-Verbose`, `Write-Warning`, or output objects.
- Temporary passwords are output once and **never** written to a log.
- AD layout: department OUs `OU=<Dept>,OU=Users,OU=Corp,<domainDN>`; disabled OU `OU=Disabled Users,OU=Corp,<domainDN>`; departments Sales, IT, HR, Finance; groups `GG-<Dept>`.
- Offboarding description: `Disabled YYYY-MM-DD by helpdesk-toolkit` with ` <Ticket>` appended when given.
- Log CSV columns, in order: `Time,RunBy,Action,User,Result,Message`. RunBy = `$env:USERDOMAIN\$env:USERNAME`.
- ServiceNow values:
  - impact and urgency: 1 = High, 2 = Medium, 3 = Low
  - untriaged query: `state=1^assignment_groupISEMPTY`
  - VIP field: `caller_id.vip`
  - triage login is the `svc_helpdesk_triage` user with the `itil` role
- Stretch ticket format: `New hire: First Last | Department | Title`.
- Beginner-first: before each task, explain to Faith in plain words what it builds and why. Faith does every click-through step (VM, PDI) with guidance.
- Commit only when Faith says so. The commit steps below are proposed points to ask.

## Review Focus

1. **A CSV saved by Excel** (UTF-8 BOM, trailing spaces, blank last row) must import cleanly. Owner: Task 3.
2. **Names with apostrophes, hyphens or accents** (`O'Brien`, `Mary-Jane`, `José`) must give a letters-only ASCII username (`obrien`, `jose`). They must not break the AD `-Filter` string. Owner: Task 2.
3. **Running the same new-hire CSV twice** must not create `jdoe2` for the same person. A user with the same first and last name already in that department OU is skipped with result `Skipped`. (Claude's call, extending the spec.) Owner: Task 3.
4. **Offboarding a username that doesn't exist** logs an error, goes on with the rest, and gives a non-zero exit. Owner: Task 4.
5. **ServiceNow asleep, wrong password, or timeout** (HTTP 401/5xx/timeout) must print one clear message, exit 1, and change nothing. A ticket with an empty description must still score. Owner: Tasks 7–8.

---

### Task 1: Repo skeleton, module, department config

**Files:**
- Create: `.gitignore`, `.editorconfig`, `README.md` (title + one line), `PSScriptAnalyzerSettings.psd1`
- Create: `ad/HelpdeskAD.psd1`, `ad/HelpdeskAD.psm1` (dot-sources `Private/*.ps1` and `Public/*.ps1`, exports Public)
- Create: `ad/config/departments.psd1`, `ad/Private/Get-HelpdeskDepartment.ps1`
- Test: `ad/tests/ADStubs.ps1`, `ad/tests/Get-HelpdeskDepartment.Tests.ps1`

**Interfaces:**
- Produces: `Get-HelpdeskDepartment -Name <string>`, which returns `[pscustomobject]@{ Name; OUPath; Groups }`. `OUPath` is the full DN (relative path + `(Get-ADDomain).DistinguishedName`). An unknown name throws `Unknown department '<name>'`.
- Produces: `ad/tests/ADStubs.ps1`, which defines empty global stub functions for `Get-ADUser, New-ADUser, Set-ADUser, Get-ADDomain, Get-ADGroup, Add-ADGroupMember, Remove-ADGroupMember, Get-ADPrincipalGroupMembership, Disable-ADAccount, Set-ADAccountPassword, Move-ADObject`, but only when `Get-Module -ListAvailable ActiveDirectory` is empty. Every test file dot-sources it in `BeforeAll`, then imports the module with `-Force`.
- `departments.psd1` shape: `@{ Sales = @{ OU = 'OU=Sales,OU=Users,OU=Corp'; Groups = @('GG-Sales') }; ... }`, with IT, HR and Finance in the same shape. Also a top-level `DisabledOU = 'OU=Disabled Users,OU=Corp'`.

- [ ] **Step 1:** `git init` in `C:\Users\tebif\OneDrive\Documents\GitHub\helpdesk-toolkit`, then install Pester 5 and PSScriptAnalyzer for the current user: `Install-Module Pester -MinimumVersion 5.5 -Scope CurrentUser -Force -SkipPublisherCheck; Install-Module PSScriptAnalyzer -Scope CurrentUser -Force`.
- [ ] **Step 2: Write failing tests**, with `Mock -ModuleName HelpdeskAD Get-ADDomain { @{ DistinguishedName = 'DC=corp,DC=lab' } }`:
  - `It 'returns OU path and groups for Sales'`: `OUPath` is `'OU=Sales,OU=Users,OU=Corp,DC=corp,DC=lab'`, and `Groups` is `@('GG-Sales')`.
  - `It 'is case-insensitive'`: `-Name 'sales'` works.
  - `It 'throws on unknown department'`: `{ Get-HelpdeskDepartment -Name 'Marketing' } | Should -Throw "*Unknown department 'Marketing'*"`
- [ ] **Step 3:** Run `Invoke-Pester ad/tests -Output Detailed`. Expected: FAIL (command not found).
- [ ] **Step 4:** Implement the manifest, the psm1 loader, the config, and `Get-HelpdeskDepartment`. The config is read with `Import-PowerShellDataFile` and the path is relative to `$PSScriptRoot`.
- [ ] **Step 5:** Run Pester again. Expected: 3 passed. Then run `Invoke-ScriptAnalyzer -Path ad -Recurse -Settings ./PSScriptAnalyzerSettings.psd1`. Expected: no output.
- [ ] **Step 6:** Ask Faith whether to commit: `chore: repo skeleton and HelpdeskAD department config`.

### Task 2: Username, password and log helpers

**Files:**
- Create: `ad/Private/Get-HelpdeskUsername.ps1`, `ad/Private/New-HelpdeskPassword.ps1`, `ad/Private/Write-HelpdeskLog.ps1`
- Test: `ad/tests/Helpers.Tests.ps1`

**Interfaces:**
- Produces: `ConvertTo-HelpdeskUsernameBase -FirstName <string> -LastName <string> -> string`. It returns the first initial + last name, lowercased, with accents removed (normalize to FormD, drop non-spacing marks), keeping only `[a-z]`.
- Produces: `Get-HelpdeskUsername -FirstName <string> -LastName <string> -> string`. It checks `Get-ADUser -Filter "SamAccountName -eq '<candidate>'"` and tries base, base2, base3… until one is free. Candidates contain only `[a-z0-9]`, so the filter is safe.
- Produces: `New-HelpdeskPassword [-Length 16] -> string`. It uses `System.Security.Cryptography.RandomNumberGenerator`, includes at least one each of upper, lower, digit and symbol from `!@#$%*-_+=?`, and leaves out the look-alikes `0 O l 1 I`.
- Produces: `Write-HelpdeskLog -Action <string> -User <string> -Result <Success|Skipped|Error|WhatIf> [-Message <string>] [-LogPath <string>]`. It appends one CSV row (columns per Global Constraints) to `-LogPath`. The default is `<repo>/logs/helpdesk-<yyyy-MM-dd>.csv`, and the folder is created if missing.

- [ ] **Step 1: Write failing tests**
  - `'Jane','Doe'` gives `jdoe`; `"Sean","O'Brien"` gives `sobrien`; `'José','Núñez'` gives `jnunez`; `'Mary-Jane','Smith-Jones'` gives `msmithjones`.
  - `Get-HelpdeskUsername` with `Get-ADUser` mocked to return an object only for `jdoe` gives `jdoe2`. With nothing taken, it gives `jdoe`.
  - Password: 20 generated passwords are each 16 long, match `[A-Z]`, `[a-z]`, `[0-9]` and `[!@#$%*\-_+=?]`, never match `[0OlI1]`, and are all distinct.
  - Log: writing two rows to `TestDrive:\log.csv` gives `Import-Csv` 2 rows with headers exactly `Time,RunBy,Action,User,Result,Message`. No password text is ever passed in.
- [ ] **Step 2:** Run Pester. Expected: FAIL.
- [ ] **Step 3:** Implement the four functions to the signatures above.
- [ ] **Step 4:** Run Pester and ScriptAnalyzer. Expected: all pass, no findings.
- [ ] **Step 5:** Ask to commit: `feat: username, password and log helpers`.

### Task 3: Onboarding — `New-HelpdeskUser`

**Files:**
- Create: `ad/Public/New-HelpdeskUser.ps1`, `samples/new-hires.csv` (5 fake rows, including one unknown department `Marketing` and one `O'Brien`)
- Test: `ad/tests/New-HelpdeskUser.Tests.ps1`, `ad/tests/fixtures/excel-bom.csv` (UTF-8 BOM, a trailing space in a value, a blank last line)

**Interfaces:**
- Consumes: Task 1 `Get-HelpdeskDepartment`; Task 2 helpers.
- Produces: `New-HelpdeskUser -Path <csv> [-LogPath <string>] [-WhatIf]`, with `[CmdletBinding(SupportsShouldProcess)]`. CSV columns: `FirstName,LastName,Department,Title,Manager`.
  - It emits one `[pscustomobject]` per row: `Username, Name, Department, Result, TempPassword`. `TempPassword` is `$null` unless `Result` is `Success`.
  - It sets `$global:LASTEXITCODE = 1`, and writes a final `Write-Warning`, if any row errored.
  - AD calls:
    - `New-ADUser -Name "<First> <Last>" -GivenName -Surname -SamAccountName -UserPrincipalName <user>@<domain DNSRoot> -Title -Department -Path <OUPath> -AccountPassword (ConvertTo-SecureString -AsPlainText -Force) -ChangePasswordAtLogon $true -Enabled $true`
    - `Add-ADGroupMember` for each group

- [ ] **Step 1: Write failing tests**, mocking all AD stubs with `-ModuleName HelpdeskAD`:
  - `'creates a user in the department OU with change-at-logon'`: `Should -Invoke New-ADUser -Times 1 -ParameterFilter { $Path -like 'OU=Sales,*' -and $ChangePasswordAtLogon }`
  - `'adds department groups'`: `Should -Invoke Add-ADGroupMember -ParameterFilter { $Identity -eq 'GG-Sales' }`
  - `'-WhatIf changes nothing'`: `Should -Invoke New-ADUser -Times 0`. Result is `WhatIf`.
  - `'unknown department errors that row and continues'`: 2-row CSV (Marketing, Sales) gives `New-ADUser` once, results `Error` and `Success`, and `$LASTEXITCODE` 1.
  - `'skips a person already in that OU'`: `Get-ADUser` mocked to return a match for GivenName/Surname in the OU gives `New-ADUser -Times 0`, Result `Skipped`.
  - `'reads an Excel CSV with BOM and spaces'`: `fixtures/excel-bom.csv` gives values trimmed, blank row ignored, and the correct count.
  - `'never logs the password'`: after a run, the log file text does not contain the emitted `TempPassword`.
- [ ] **Step 2:** Run Pester. Expected: FAIL.
- [ ] **Step 3:** Implement `New-HelpdeskUser`:
  - `Import-Csv` (BOM is handled), trim every value, skip rows where FirstName and LastName are both empty
  - per-row `try/catch`
  - the same-person check uses `Get-ADUser -Filter` on GivenName + Surname with `-SearchBase <OUPath>`. Escape single quotes by doubling them.
  - `ShouldProcess` wraps the create
- [ ] **Step 4:** Run Pester and ScriptAnalyzer. Expected: pass, clean.
- [ ] **Step 5:** Ask to commit: `feat: onboarding with dry run and logging`.

### Task 4: Offboarding — `Disable-HelpdeskUser`

**Files:**
- Create: `ad/Public/Disable-HelpdeskUser.ps1`
- Test: `ad/tests/Disable-HelpdeskUser.Tests.ps1`

**Interfaces:**
- Consumes: Task 1 config (`DisabledOU`), Task 2 helpers.
- Produces: `Disable-HelpdeskUser -Identity <string[]> [-Ticket <string>] [-LogPath <string>] [-WhatIf]`. `-Identity` takes pipeline input.
  - It emits `[pscustomobject]@{ Username; Result; RemovedGroups }`.
  - It does the steps in the spec's order:
    1. disable
    2. log the groups, then remove them (skip `Domain Users`)
    3. reset the password with `New-HelpdeskPassword` (not output)
    4. set the description
    5. move to the Disabled OU
  - An already-disabled account (`Enabled -eq $false`) gives `Skipped`. A missing user gives `Error`, and the run continues with `$LASTEXITCODE = 1`.

- [ ] **Step 1: Write failing tests:**
  - `'disables, strips groups except Domain Users, moves to Disabled Users'`: `Get-ADPrincipalGroupMembership` returns `Domain Users, GG-Sales, VPN-Users`. Expect `Remove-ADGroupMember` twice, never for `Domain Users`, and `Move-ADObject -TargetPath 'OU=Disabled Users,OU=Corp,DC=corp,DC=lab'`.
  - `'sets description with date and ticket'`: `Set-ADUser -Description "Disabled $(Get-Date -f yyyy-MM-dd) by helpdesk-toolkit INC0010001"`
  - `'description without ticket has no trailing space'`
  - `'already disabled is Skipped'`, `'missing user is Error and others still run'` (2 identities, first missing), and `'-WhatIf changes nothing'` (`Disable-ADAccount -Times 0`).
  - `'log records removed groups'`: the log Message contains `GG-Sales;VPN-Users`.
- [ ] **Step 2:** Run Pester. Expected: FAIL.
- [ ] **Step 3:** Implement to the interface. `Get-ADUser` with `-ErrorAction Stop` inside `try` catches the missing user.
- [ ] **Step 4:** Run Pester and ScriptAnalyzer. Expected: pass, clean.
- [ ] **Step 5:** Ask to commit: `feat: offboarding (disable, strip groups, move) with dry run`.

### Task 5: CI for PowerShell

**Files:**
- Create: `.github/workflows/ci.yml`

**Interfaces:**
- Produces: workflow `ci`, on `push` and `pull_request`, `permissions: contents: read`. Job `powershell` on `windows-latest` with `strategy.matrix.shell: [powershell, pwsh]` (5.1 and 7). Steps:
  1. `actions/checkout` (same major as terraform-aws-lab, check current)
  2. install Pester ≥5.5 (`-SkipPublisherCheck`) and PSScriptAnalyzer
  3. `Invoke-ScriptAnalyzer -Path ad -Recurse -Settings ./PSScriptAnalyzerSettings.psd1 -EnableExit`
  4. `Invoke-Pester ad/tests -CI`
  - Task 7 adds the `python` job.

- [ ] **Step 1:** Write the workflow, with a top comment: "Runs tests on every push. Never touches AD or ServiceNow."
- [ ] **Step 2:** Run the same commands locally in `powershell` and `pwsh` (if pwsh is installed). Expected: pass.
- [ ] **Step 3:** Faith creates an empty public repo `helpdesk-toolkit` at github.com/new (no README). Ask before adding the remote and pushing. After the push, check the Actions tab. Expected: both matrix legs are green.

### Task 6: Lab — VirtualBox domain controller (Faith does the clicks; Claude guides)

**Files:**
- Create: `lab/Build-LabDomain.ps1`, `lab/existing-users.csv` (4 fake staff across departments), `docs/lab-setup.md`
- Screenshots: `docs/screenshots/aduc-new-users.png`, `docs/screenshots/onboard-whatif.png`, `docs/screenshots/offboard.png`

**Interfaces:**
- Consumes: the `HelpdeskAD` module (Tasks 1–4).
- Produces: `Build-LabDomain.ps1 [-WhatIf]`. It is idempotent: it creates the `Corp` OU tree from `departments.psd1`, the `GG-*` global security groups, and `Disabled Users`, then onboards `existing-users.csv` with `New-HelpdeskUser`. A second run creates nothing new (OUs, groups and users are all checked first).

- [ ] **Step 1:** Guide Faith: install VirtualBox (`winget install Oracle.VirtualBox`), then download the Windows Server 2025 Evaluation ISO from Microsoft's Evaluation Center. Create the VM (2 vCPU, 4 GB, 60 GB) and install Desktop Experience.
- [ ] **Step 2:** Guide Faith to rename the server to `DC01`, set a static IP on the VirtualBox NAT network, then run `Install-WindowsFeature AD-Domain-Services -IncludeManagementTools` and `Install-ADDSForest -DomainName corp.lab`. Faith types the DSRM password (a recovery password Claude never sees).
- [ ] **Step 3:** Get the repo into the VM: install git in the VM and `git clone` from GitHub (Claude's call; a shared folder is the fallback). Write `Build-LabDomain.ps1`.
- [ ] **Step 4:** In the VM, run `Build-LabDomain.ps1 -WhatIf`, then for real, then a second time. Expected: the second run creates nothing.
- [ ] **Step 5:** In the VM, onboard `samples/new-hires.csv` with `-WhatIf`, then for real, then offboard one user with `-Ticket INC0010001`. Check in AD Users and Computers. Faith takes the 3 screenshots.
- [ ] **Step 6:** Write `docs/lab-setup.md`: the steps above, short and plain. Ask to commit: `feat: lab domain builder and setup guide`.

### Task 7: Python project + triage rules

**Files:**
- Create: `triage/pyproject.toml` (uv, `requires-python >=3.12`, deps `requests`, `python-dotenv`; dev deps `pytest`, `ruff`; scripts `helpdesk-triage = helpdesk_triage.cli:main`, `helpdesk-seed = helpdesk_triage.seed:main`)
- Create: `triage/rules.toml`, `triage/src/helpdesk_triage/__init__.py`, `triage/src/helpdesk_triage/rules.py`
- Test: `triage/tests/test_rules.py`
- Modify: `.github/workflows/ci.yml` (add the `python` job)

**Interfaces:**
- Produces in `rules.py`:
  - `@dataclass(frozen=True) class Ticket: sys_id: str; number: str; short_description: str; description: str; caller_vip: bool`
  - `@dataclass(frozen=True) class Decision: impact: int; urgency: int; group: str; reasons: list[str]`
  - `@dataclass(frozen=True) class Rules: impact_high: list[str]; impact_medium: list[str]; urgency_high: list[str]; urgency_medium: list[str]; routes: dict[str, list[str]]; default_group: str`
  - `load_rules(path: Path) -> Rules`, reading via `tomllib`
  - `score(ticket: Ticket, rules: Rules) -> Decision`
- Scoring:
  - Text is `short_description + " " + description`, lowercased; `None` becomes `""`.
  - Impact is 1 if any `impact_high` keyword matches, else 2 if any `impact_medium`, else 3. Urgency works the same way.
  - A VIP caller gets `urgency = max(1, urgency - 1)`.
  - Group is the first route (in file order) with a keyword hit, else `default_group`.
  - Each hit adds a reason, e.g. `"impact High: matched 'whole floor'"` or `"urgency raised: VIP caller"`.
- `rules.toml` starting values:
  - impact: high = whole floor, everyone, all users, entire office, outage; medium = team, department, several
  - urgency: high = down, can't work, cannot work, outage, urgent; medium = slow, intermittent
  - routes, in this order: Network = vpn, wifi, wi-fi, internet, network; Hardware = printer, laptop, monitor, keyboard, dock; Service Desk = password, locked, access, login, log in
  - default = Service Desk

- [ ] **Step 1:** In `triage/`, run `uv init --package` (or write `pyproject.toml` by hand), then `uv add requests python-dotenv` and `uv add --dev pytest ruff`.
- [ ] **Step 2: Write failing tests**, using `load_rules` on the real `rules.toml`:
  - `test_vpn_down_whole_floor`: "VPN down for whole floor" gives `(1, 1, "Network")`.
  - `test_printer_single_user`: "Printer jammed" gives `(3, 3, "Hardware")`.
  - `test_vip_bumps_urgency`: a "Laptop slow" VIP ticket gives urgency 1 (2 → 1), with a reason containing "VIP".
  - `test_unknown_goes_to_default`: "Question about expense form" gives `"Service Desk"`.
  - `test_empty_description`: `description=""` and `short_description` only, no error.
  - `test_reasons_list_matches`: every decision with impact < 3 has an impact reason.
- [ ] **Step 3:** Run `uv run pytest -q`. Expected: FAIL (import error).
- [ ] **Step 4:** Implement `rules.py` and `rules.toml`.
- [ ] **Step 5:** Run `uv run pytest -q`, `uv run ruff check .` and `uv run ruff format --check .`. Expected: all pass.
- [ ] **Step 6:** Add CI job `python` on `ubuntu-latest`, `working-directory: triage`: checkout, `astral-sh/setup-uv` (current major), then `uv sync`, `uv run ruff check .`, `uv run ruff format --check .`, `uv run pytest -q`. Ask to commit and push: `feat: triage scoring rules + python CI`.

### Task 8: ServiceNow client + triage CLI

**Files:**
- Create: `triage/src/helpdesk_triage/servicenow.py`, `triage/src/helpdesk_triage/cli.py`, `.env.example`
- Test: `triage/tests/test_servicenow.py`, `triage/tests/test_cli.py`

**Interfaces:**
- Consumes: Task 7 `Ticket`, `Decision`, `load_rules`, `score`.
- Produces in `servicenow.py`:
  - `class ServiceNowError(Exception)`
  - `class ServiceNowClient(base_url: str, user: str, password: str, session: requests.Session | None = None, timeout: float = 15)`
  - `get_untriaged() -> list[Ticket]`: GET `/api/now/table/incident` with `sysparm_query=state=1^assignment_groupISEMPTY`, `sysparm_fields=sys_id,number,short_description,description,caller_id.vip`, `sysparm_limit=100`. VIP is `"true"`.
  - `group_sys_id(name: str) -> str`: GET `/api/now/table/sys_user_group?sysparm_query=name=<name>`, cached. Raises `ServiceNowError("Assignment group '<name>' not found")`.
  - `update(ticket: Ticket, decision: Decision, group_id: str) -> None`: PATCH `/api/now/table/incident/<sys_id>` with `impact`, `urgency`, `assignment_group`, and `work_notes` = `"Triaged by helpdesk-toolkit:\n- " + "\n- ".join(reasons)`.
  - Any HTTP ≥400, `requests.Timeout` or `ConnectionError` raises `ServiceNowError` with a plain message. A 401 says "check SN_USER/SN_PASSWORD". Any other failure says "instance may be asleep — wake it at developer.servicenow.com".
- Produces in `cli.py`: `main(argv: list[str] | None = None, client: ServiceNowClient | None = None) -> int`. (The seed command lives in the package as `helpdesk-seed` instead of the spec's `lab/seed_tickets.py`, so it reuses the client.)
  - Flags: `--dry-run`, `--rules PATH` (default `rules.toml` next to the package root).
  - Reads `SN_INSTANCE` (e.g. `https://dev12345.service-now.com`), `SN_USER` and `SN_PASSWORD` from the environment after `load_dotenv()`.
  - Prints one line per ticket (`INC0010001  impact=1 urgency=1  -> Network`), then the summary `Triaged N, would triage N (dry run)` or `Triaged N`.
  - Resolves all group sys_ids **before** any update, so a missing group changes nothing.
  - Returns 0 on success. On `ServiceNowError` or missing env vars it returns 1 with a one-line message on stderr.

- [ ] **Step 1: Write failing tests** with a fake `requests.Session` (a small class recording calls and returning canned responses; no network):
  - `test_get_untriaged_parses_vip`
  - `test_query_params_exact` (asserts the exact `sysparm_query` and `sysparm_fields` above)
  - `test_401_message`
  - `test_timeout_message`
  - `test_group_not_found`
  - `test_update_payload` (impact/urgency/assignment_group/work_notes)
  - `test_cli_dry_run_makes_no_patch`
  - `test_cli_missing_group_changes_nothing`
  - `test_cli_missing_env_returns_1`
  - `test_cli_servicenow_down_returns_1`
- [ ] **Step 2:** Run `uv run pytest -q`. Expected: FAIL.
- [ ] **Step 3:** Implement `servicenow.py`, `cli.py` and `.env.example` (`SN_INSTANCE=`, `SN_USER=svc_helpdesk_triage`, `SN_PASSWORD=`). The CLI accepts an injected client for tests: `main(argv, client=None)`.
- [ ] **Step 4:** Run pytest and ruff. Expected: pass.
- [ ] **Step 5:** Ask to commit: `feat: ServiceNow client and triage CLI with dry run`.

### Task 9: PDI setup, seed tickets, live run (Faith does the clicks)

**Files:**
- Create: `lab/seed/tickets.json` (30 fake incidents: `short_description`, `description`, `caller_user_name`), `triage/src/helpdesk_triage/seed.py`
- Test: `triage/tests/test_seed.py`
- Screenshots: `docs/screenshots/triage-dry-run.png`, `docs/screenshots/triaged-ticket.png`

**Interfaces:**
- Produces: `seed.main(argv) -> int`, the `helpdesk-seed [--clean] [--file PATH]` command.
  - It creates each incident with `correlation_id = "helpdesk-toolkit-seed"`, `state=1`, no group, and `caller_id` set by user_name (the client looks up the `sys_user` sys_id).
  - `--clean` deletes incidents with that `correlation_id`. If the `itil` role can't delete, it falls back to setting them to state Closed.
  - It adds `ServiceNowClient.create_incident(fields: dict) -> str` and `ServiceNowClient.find_user(user_name: str) -> str`.
- `tickets.json` mix:
  - ≥5 multi-user outages, ≥8 Hardware, ≥6 Network, ≥6 account/password, ≥3 that match nothing
  - ≥3 raised by PDI demo users that Faith marks VIP

- [ ] **Step 1: Write failing tests:** `test_seed_sets_correlation_id`, `test_seed_unknown_caller_is_error_and_continues`. Then implement until pytest passes.
- [ ] **Step 2:** Guide Faith:
  1. Get a PDI at developer.servicenow.com.
  2. Create user `svc_helpdesk_triage` with role `itil` and a password Faith types into `.env` (Claude never sees it).
  3. Mark 1–2 demo callers VIP.
  4. Check the groups Network, Hardware and Service Desk exist. If a name differs, update `rules.toml`.
- [ ] **Step 3:** Run `uv run helpdesk-seed`, then `uv run helpdesk-triage --dry-run`. Expected: 30 lines and no changes in the PDI. Then run without `--dry-run` and check a ticket's work note in ServiceNow. Run triage a second time. Expected: `Triaged 0`.
- [ ] **Step 4:** Faith takes the 2 screenshots. Ask to commit: `feat: seed tickets and live triage run`.

### Task 10 (stretch, cut if time runs short): New-hire tickets start onboarding

**Files:**
- Create: `ad/Private/ConvertFrom-NewHireTicket.ps1`, `ad/Public/Invoke-HelpdeskNewHireTicket.ps1`
- Test: `ad/tests/NewHire.Tests.ps1`

**Interfaces:**
- Produces: `ConvertFrom-NewHireTicket -ShortDescription <string>`. It returns `[pscustomobject]@{FirstName; LastName; Department; Title}`, or `$null` if the text doesn't match `^New hire:\s*(\S+)\s+(.+?)\s*\|\s*(.+?)\s*\|\s*(.+?)\s*$`.
- Produces: `Invoke-HelpdeskNewHireTicket -Instance <string> -Credential <pscredential> [-WhatIf]`.
  - It finds open incidents with `short_descriptionSTARTSWITHNew hire:` through `Invoke-RestMethod`.
  - For each, it writes a temp one-row CSV and calls `New-HelpdeskUser`, then PATCHes the incident: `state=6` (Resolved), `close_code`, `close_notes = "Account <username> created by helpdesk-toolkit. Temporary password given to manager in person."`.
  - A ticket that doesn't parse gets a work note and stays open.

- [ ] **Step 1:** Write failing tests:
  - the parse cases: a valid one, extra spaces, a missing field (gives `$null`), and a last name with a space (`Mary Ann Lee`; first token = first name)
  - `'-WhatIf resolves nothing'`
  - `'unparseable ticket gets work note, not resolved'`

  Mock `Invoke-RestMethod` and `New-HelpdeskUser`.
- [ ] **Step 2:** Implement until Pester and ScriptAnalyzer pass.
- [ ] **Step 3:** Live in the VM: create one `New hire: Ana Lopez | Sales | Account Executive` ticket in the PDI and run with `-WhatIf`, then for real. Check AD and the resolved ticket. Faith takes a screenshot.
- [ ] **Step 4:** Ask to commit: `feat: new-hire tickets trigger onboarding`.

### Task 11: README, resume bullets, publish

**Files:**
- Modify: `README.md`

- [ ] **Step 1:** Write the README sections:
  - What it does (3 lines)
  - Mermaid diagram: CSV → New-HelpdeskUser → AD; Disable-HelpdeskUser → AD; ServiceNow → helpdesk-triage → ServiceNow; new-hire ticket → New-HelpdeskUser (stretch, dashed)
  - Quick start (link `docs/lab-setup.md`; triage `.env` + `uv run`)
  - Dry-run examples
  - Screenshots
  - Tests & CI
  - Safety (disable-not-delete, no secrets in git, least-privilege triage user)
  - What I learned (Faith writes it in their own words; Claude prompts with questions)
  - Cost: $0
  - Teardown (power off the VM; the PDI lapses on its own)
- [ ] **Step 2:** Check that every image link points to a file that exists, and that the Mermaid diagram renders in GitHub's preview after the push.
- [ ] **Step 3:** Run a secret check before the push: `git grep -nI -e "SN_PASSWORD=." -e "service-now.com" -- . ':!.env.example' ':!docs'`. Expected: no hits except placeholders.
- [ ] **Step 4:** Draft 2 resume bullets for Faith (action + tool + result, e.g. "Automated AD onboarding/offboarding for a lab domain with PowerShell (dry-run, logging, Pester-tested in GitHub Actions)…"). They go in the chat, not the repo.
- [ ] **Step 5:** Ask to commit and push. Then confirm CI is green on GitHub.
