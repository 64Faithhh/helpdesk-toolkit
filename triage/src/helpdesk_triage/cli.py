"""The helpdesk-triage command.

    uv run helpdesk-triage --dry-run   # show what would change, change nothing
    uv run helpdesk-triage             # write the changes to ServiceNow

Login comes from a .env file (see .env.example): SN_INSTANCE, SN_USER, SN_PASSWORD.
"""

import argparse
import os
import sys
from pathlib import Path

from dotenv import find_dotenv, load_dotenv

from helpdesk_triage.rules import load_rules, score
from helpdesk_triage.servicenow import ServiceNowClient, ServiceNowError

# triage/rules.toml (this file is triage/src/helpdesk_triage/cli.py)
DEFAULT_RULES = Path(__file__).resolve().parents[2] / "rules.toml"


def _client_from_env() -> ServiceNowClient | None:
    load_dotenv(find_dotenv(usecwd=True))
    names = ("SN_INSTANCE", "SN_USER", "SN_PASSWORD")
    missing = [n for n in names if not os.environ.get(n)]
    if missing:
        print(
            f"Error: missing {', '.join(missing)}. Copy .env.example to .env and fill it in.",
            file=sys.stderr,
        )
        return None
    return ServiceNowClient(*(os.environ[n] for n in names))


def main(argv: list[str] | None = None, client: ServiceNowClient | None = None) -> int:
    parser = argparse.ArgumentParser(
        prog="helpdesk-triage",
        description="Score new, unassigned ServiceNow incidents and route them.",
    )
    parser.add_argument("--dry-run", action="store_true", help="show changes, write nothing")
    parser.add_argument("--rules", type=Path, default=DEFAULT_RULES, help="path to rules.toml")
    args = parser.parse_args(argv)

    rules = load_rules(args.rules)
    if client is None:
        client = _client_from_env()
        if client is None:
            return 1

    plan = []
    done = 0
    try:
        tickets = client.get_untriaged()
        plan = [(t, score(t, rules)) for t in tickets]

        # Look up every group first, so a wrong group name stops the run before any change.
        group_ids = {d.group: client.group_sys_id(d.group) for _, d in plan}

        for ticket, decision in plan:
            print(
                f"{ticket.number}  impact={decision.impact} urgency={decision.urgency}"
                f"  -> {decision.group}"
            )
            if not args.dry_run:
                client.update(ticket, decision, group_ids[decision.group])
                done += 1
    except ServiceNowError as e:
        print(f"Error: {e}", file=sys.stderr)
        if plan and not args.dry_run:
            print(f"Stopped after updating {done} of {len(plan)} tickets.", file=sys.stderr)
        return 1

    if args.dry_run:
        print(f"Would triage {len(plan)} ticket(s) (dry run: nothing changed).")
    else:
        print(f"Triaged {done} ticket(s).")
    return 0


if __name__ == "__main__":
    sys.exit(main())
