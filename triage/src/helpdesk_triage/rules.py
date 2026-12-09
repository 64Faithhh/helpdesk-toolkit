"""Scoring rules: a ticket goes in, a decision (impact, urgency, group, reasons) comes out.

This file never talks to ServiceNow, so it is easy to test.
"""

import re
import tomllib
from dataclasses import dataclass, field
from pathlib import Path

LEVEL_NAMES = {1: "High", 2: "Medium", 3: "Low"}


@dataclass(frozen=True)
class Ticket:
    sys_id: str
    number: str
    short_description: str
    description: str
    caller_vip: bool


@dataclass(frozen=True)
class Decision:
    impact: int  # 1 High, 2 Medium, 3 Low
    urgency: int  # 1 High, 2 Medium, 3 Low
    group: str
    reasons: list[str] = field(default_factory=list)


@dataclass(frozen=True)
class Rules:
    impact_high: list[str]
    impact_medium: list[str]
    urgency_high: list[str]
    urgency_medium: list[str]
    routes: dict[str, list[str]]  # group -> keywords, in file order
    default_group: str


def load_rules(path: Path) -> Rules:
    """Read rules.toml into a Rules object."""
    with open(path, "rb") as f:
        data = tomllib.load(f)

    if not data.get("default_group"):
        raise ValueError(f"{path}: 'default_group' is missing")

    impact = data.get("impact", {})
    urgency = data.get("urgency", {})
    return Rules(
        impact_high=impact.get("high", []),
        impact_medium=impact.get("medium", []),
        urgency_high=urgency.get("high", []),
        urgency_medium=urgency.get("medium", []),
        routes={r["group"]: r["keywords"] for r in data.get("routes", [])},
        default_group=data["default_group"],
    )


def _first_match(text: str, keywords: list[str]) -> str | None:
    """Return the first keyword found in text as a whole word, or None."""
    for kw in keywords:
        if re.search(r"\b" + re.escape(kw.lower()) + r"\b", text):
            return kw
    return None


def _level(text: str, high: list[str], medium: list[str]) -> tuple[int, str | None]:
    """Return (level, matched keyword): 1 if a high word matches, 2 if medium, else 3."""
    if kw := _first_match(text, high):
        return 1, kw
    if kw := _first_match(text, medium):
        return 2, kw
    return 3, None


def score(ticket: Ticket, rules: Rules) -> Decision:
    """Decide impact, urgency and group for one ticket, and say why."""
    text = f"{ticket.short_description or ''} {ticket.description or ''}".lower()
    text = text.replace("’", "'")  # curly apostrophe (from Word/Outlook) -> straight
    reasons: list[str] = []

    impact, kw = _level(text, rules.impact_high, rules.impact_medium)
    if kw:
        reasons.append(f"impact {LEVEL_NAMES[impact]}: matched '{kw}'")

    urgency, kw = _level(text, rules.urgency_high, rules.urgency_medium)
    if kw:
        reasons.append(f"urgency {LEVEL_NAMES[urgency]}: matched '{kw}'")

    if ticket.caller_vip and urgency > 1:
        urgency -= 1
        reasons.append(f"urgency raised to {LEVEL_NAMES[urgency]}: VIP caller")

    group = rules.default_group
    for route_group, keywords in rules.routes.items():
        if kw := _first_match(text, keywords):
            group = route_group
            reasons.append(f"group {group}: matched '{kw}'")
            break
    else:
        reasons.append(f"group {group}: no keyword matched (default)")

    return Decision(impact=impact, urgency=urgency, group=group, reasons=reasons)
