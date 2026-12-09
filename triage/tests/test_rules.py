"""Tests for the triage scoring rules. No network: tickets are built by hand."""

from pathlib import Path

import pytest

from helpdesk_triage.rules import Decision, Ticket, load_rules, score

RULES_FILE = Path(__file__).parent.parent / "rules.toml"


@pytest.fixture(scope="module")
def rules():
    return load_rules(RULES_FILE)


def ticket(short: str, description: str = "", vip: bool = False) -> Ticket:
    return Ticket(
        sys_id="abc123",
        number="INC0010001",
        short_description=short,
        description=description,
        caller_vip=vip,
    )


def test_vpn_down_whole_floor(rules):
    d = score(ticket("VPN down for whole floor"), rules)
    assert (d.impact, d.urgency, d.group) == (1, 1, "Network")


def test_printer_single_user(rules):
    d = score(ticket("Printer jammed"), rules)
    assert (d.impact, d.urgency, d.group) == (3, 3, "Hardware")


def test_vip_bumps_urgency(rules):
    d = score(ticket("Laptop slow"), rules)
    assert d.urgency == 2
    d_vip = score(ticket("Laptop slow", vip=True), rules)
    assert d_vip.urgency == 1
    assert any("VIP" in r for r in d_vip.reasons)


def test_vip_cannot_go_above_high(rules):
    d = score(ticket("Email down, can't work", vip=True), rules)
    assert d.urgency == 1


def test_unknown_goes_to_default(rules):
    d = score(ticket("Question about expense form"), rules)
    assert d.group == "Service Desk"
    assert (d.impact, d.urgency) == (3, 3)


def test_empty_description(rules):
    d = score(ticket("Locked out of account", description=""), rules)
    assert d.group == "Service Desk"


def test_none_description(rules):
    d = score(ticket("Wifi keeps dropping", description=None), rules)  # type: ignore[arg-type]
    assert d.group == "Network"


def test_keywords_in_description_count(rules):
    d = score(ticket("Help please", description="The whole floor lost internet"), rules)
    assert (d.impact, d.group) == (1, "Network")


def test_case_does_not_matter(rules):
    d = score(ticket("VPN DOWN"), rules)
    assert (d.urgency, d.group) == (1, "Network")


def test_first_route_in_file_order_wins(rules):
    # "vpn" (Network) and "password" (Service Desk) both match: Network is listed first.
    d = score(ticket("VPN password expired"), rules)
    assert d.group == "Network"


def test_reasons_explain_every_raise(rules):
    d = score(ticket("Whole floor printer down"), rules)
    assert any(r.startswith("impact High") for r in d.reasons)
    assert any(r.startswith("urgency High") for r in d.reasons)
    assert any(r.startswith("group Hardware") for r in d.reasons)


def test_default_group_has_a_reason(rules):
    d = score(ticket("Question about expense form"), rules)
    assert any("default" in r for r in d.reasons)


def test_decision_is_returned(rules):
    assert isinstance(score(ticket("Printer jammed"), rules), Decision)


def test_load_rules_rejects_missing_default(tmp_path):
    bad = tmp_path / "rules.toml"
    bad.write_text('[impact]\nhigh = ["outage"]\n', encoding="utf-8")
    with pytest.raises(ValueError, match="default_group"):
        load_rules(bad)
