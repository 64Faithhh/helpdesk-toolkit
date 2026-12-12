"""The helpdesk-seed command: fills a developer instance with fake tickets to triage.

    uv run helpdesk-seed            # create the tickets in lab/seed/tickets.json
    uv run helpdesk-seed --clean    # remove them again

Every seeded ticket is tagged with CORRELATION_ID, so --clean only touches tickets
this command made, never real ones.
"""

import argparse
import json
import sys
from pathlib import Path

from helpdesk_triage.cli import _client_from_env
from helpdesk_triage.servicenow import ServiceNowClient, ServiceNowError

CORRELATION_ID = "helpdesk-toolkit-seed"
STATE_NEW = "1"
STATE_CANCELED = "8"

# Seeded tickets that are still open (cancelled ones don't count).
SEEDED_QUERY = f"correlation_id={CORRELATION_ID}^state!={STATE_CANCELED}"

# lab/seed/tickets.json (this file is triage/src/helpdesk_triage/seed.py)
DEFAULT_FILE = Path(__file__).resolve().parents[3] / "lab" / "seed" / "tickets.json"


def _seed(client: ServiceNowClient, path: Path) -> int:
    tickets = json.loads(path.read_text(encoding="utf-8"))

    existing = client.find_incidents(SEEDED_QUERY)
    if existing:
        print(
            f"Error: {len(existing)} seeded ticket(s) are already there. "
            "Run helpdesk-seed --clean first, so the tickets aren't doubled.",
            file=sys.stderr,
        )
        return 1

    callers: dict[str, str] = {}
    created = 0
    for t in tickets:
        name = t["caller_user_name"]
        try:
            if name not in callers:
                callers[name] = client.find_user(name)
            number = client.create_incident(
                {
                    "short_description": t["short_description"],
                    "description": t.get("description", ""),
                    "caller_id": callers[name],
                    "state": STATE_NEW,
                    "correlation_id": CORRELATION_ID,
                }
            )
        except ServiceNowError as e:
            # One bad caller shouldn't stop the other tickets.
            print(f"Error: '{t['short_description']}': {e}", file=sys.stderr)
            continue
        created += 1
        print(f"{number}  {t['short_description']}")

    if created < len(tickets):
        print(f"Created {created} of {len(tickets)} ticket(s).", file=sys.stderr)
        return 1
    print(f"Created {created} ticket(s).")
    return 0


def _clean(client: ServiceNowClient) -> int:
    seeded = client.find_incidents(SEEDED_QUERY)
    for row in seeded:
        try:
            client.delete_incident(row["sys_id"])
        except ServiceNowError as e:
            if e.status != 403:
                raise
            # The itil role usually can't delete; cancelling takes it out of the triage queue.
            client.set_fields(
                row["sys_id"],
                {"state": STATE_CANCELED, "work_notes": "Removed by helpdesk-seed --clean."},
            )
        print(f"Removed {row['number']}")
    print(f"Removed {len(seeded)} seeded ticket(s).")
    return 0


def main(argv: list[str] | None = None, client: ServiceNowClient | None = None) -> int:
    parser = argparse.ArgumentParser(
        prog="helpdesk-seed", description="Create (or remove) fake tickets for practice."
    )
    parser.add_argument("--clean", action="store_true", help="remove the seeded tickets")
    parser.add_argument("--file", type=Path, default=DEFAULT_FILE, help="tickets JSON file")
    args = parser.parse_args(argv)

    if client is None:
        client = _client_from_env()
        if client is None:
            return 1
    try:
        return _clean(client) if args.clean else _seed(client, args.file)
    except ServiceNowError as e:
        print(f"Error: {e}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
