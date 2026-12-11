"""Tests for the helpdesk-triage command, using a fake ServiceNow (no network)."""

from fakes import TIMEOUT, FakeResponse, FakeSession, group, incident

from helpdesk_triage.cli import main
from helpdesk_triage.servicenow import ServiceNowClient

BASE = "https://dev12345.service-now.com"


def fake_client(incidents, groups=None, patch=None):
    groups = groups or {"Network": "g-net", "Hardware": "g-hw", "Service Desk": "g-sd"}
    routes = [("GET", "/table/incident", FakeResponse(json_data={"result": incidents}))]
    for name, sys_id in groups.items():
        routes.append(
            ("GET", f"sysparm_query=name={name}&", FakeResponse(json_data=group(sys_id, name)))
        )
    routes.append(("GET", "/table/sys_user_group", FakeResponse(json_data={"result": []})))
    routes.append(("PATCH", "/table/incident/", patch or FakeResponse(json_data={})))
    session = FakeSession(routes)
    return ServiceNowClient(BASE, "u", "p", session=session), session


TWO = [incident("INC1", "VPN down for whole floor"), incident("INC2", "Printer jammed")]


def test_cli_dry_run_makes_no_patch(capsys):
    client, session = fake_client(TWO)
    assert main(["--dry-run"], client=client) == 0

    assert session.calls_to("PATCH") == []
    out = capsys.readouterr().out
    assert "INC1" in out and "-> Network" in out
    assert "INC2" in out and "-> Hardware" in out
    assert "Would triage 2" in out


def test_cli_writes_every_ticket(capsys):
    client, session = fake_client(TWO)
    assert main([], client=client) == 0
    assert len(session.calls_to("PATCH")) == 2
    assert "Triaged 2" in capsys.readouterr().out


def test_cli_no_tickets(capsys):
    client, _ = fake_client([])
    assert main([], client=client) == 0
    assert "Triaged 0" in capsys.readouterr().out


def test_cli_missing_group_changes_nothing(capsys):
    client, session = fake_client(TWO, groups={"Network": "g-net"})  # no Hardware group
    assert main([], client=client) == 1
    assert session.calls_to("PATCH") == []
    assert "Hardware" in capsys.readouterr().err


def test_cli_servicenow_down_returns_1(capsys):
    session = FakeSession([("GET", "/table/incident", TIMEOUT)])
    client = ServiceNowClient(BASE, "u", "p", session=session)
    assert main([], client=client) == 1
    assert "did not answer" in capsys.readouterr().err


def test_cli_failure_midway_reports_progress(capsys):
    client, session = fake_client(TWO, patch=FakeResponse(status_code=500))
    assert main([], client=client) == 1
    err = capsys.readouterr().err
    assert "0 of 2" in err


def test_cli_missing_env_returns_1(monkeypatch, tmp_path, capsys):
    monkeypatch.chdir(tmp_path)  # no .env file here
    for name in ("SN_INSTANCE", "SN_USER", "SN_PASSWORD"):
        monkeypatch.delenv(name, raising=False)
    assert main([]) == 1
    assert "SN_INSTANCE" in capsys.readouterr().err


def test_cli_custom_rules_file(tmp_path, capsys):
    rules = tmp_path / "rules.toml"
    rules.write_text('default_group = "Hardware"\n', encoding="utf-8")
    client, _ = fake_client([incident("INC9", "Anything at all")])
    assert main(["--dry-run", "--rules", str(rules)], client=client) == 0
    assert "-> Hardware" in capsys.readouterr().out
