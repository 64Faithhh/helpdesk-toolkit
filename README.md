# Help Desk Toolkit

PowerShell scripts for Active Directory onboarding and offboarding, plus Python ticket triage for ServiceNow. Built and tested in a home lab. (Work in progress.)

## Ticket triage (ServiceNow)

Scores new, unassigned incidents by impact and urgency, routes each to a team, and writes a work note saying why.

![A triaged ticket: impact and urgency High, routed to Network, with the reasons in a work note](docs/screenshots/triaged-ticket.png)

Setup: copy `.env.example` to `.env` and fill in your developer instance and its integration user (role `itil`). Then, from the `triage` folder:

```powershell
uv sync
uv run helpdesk-seed                # add 30 practice tickets
uv run helpdesk-triage --dry-run    # show what would change, change nothing
uv run helpdesk-triage              # write the changes
uv run helpdesk-seed --clean        # remove the practice tickets
```

If Windows Smart App Control blocks `uv run`, call the same commands through Python:
`.\.venv\Scripts\python.exe -m helpdesk_triage.cli --dry-run` (or `helpdesk_triage.seed`).

![Dry run output: 30 tickets with impact, urgency and team, nothing changed](docs/screenshots/triage-dry-run.png)
