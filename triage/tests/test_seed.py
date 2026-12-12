"""Tests for the helpdesk-seed command and the client calls it uses (no network)."""

import json

import pytest
from fakes import FakeResponse, FakeSession

from helpdesk_triage.seed import CORRELATION_ID, main
from helpdesk_triage.servicenow import ServiceNowClient, ServiceNowError

BASE = "https://dev12345.service-now.com"


def client_with(routes):
    session = FakeSession(routes)
    return ServiceNowClient(BASE, "svc_helpdesk_triage", "pw", session=session), session


def users(*pairs):
    """Routes answering a sys_user lookup for each (user_name, sys_id); unknown names get []."""
    routes = [
        (
            "GET",
            f"/table/sys_user?sysparm_query=user_name={name}&",
            FakeResponse(json_data={"result": [{"sys_id": sys_id}]}),
        )
        for name, sys_id in pairs
    ]
    routes.append(("GET", "/table/sys_user", FakeResponse(json_data={"result": []})))
    return routes


NO_SEEDED = ("GET", "/table/incident", FakeResponse(json_data={"result": []}))
CREATED = ("POST", "/table/incident", FakeResponse(json_data={"result": {"number": "INC100"}}))


def write_tickets(tmp_path, tickets):
    path = tmp_path / "tickets.json"
    path.write_text(json.dumps(tickets), encoding="utf-8")
    return path


def ticket(short, caller="abel.tuter", description=""):
    return {"short_description": short, "description": description, "caller_user_name": caller}


# --- client ---


def test_find_user_returns_sys_id():
    client, session = client_with(users(("abel.tuter", "u-abel")))
    assert client.find_user("abel.tuter") == "u-abel"
    assert session.calls[0][2]["params"]["sysparm_query"] == "user_name=abel.tuter"


def test_find_user_unknown_raises():
    client, _ = client_with(users())
    with pytest.raises(ServiceNowError, match="No ServiceNow user 'nobody'"):
        client.find_user("nobody")


def test_create_incident_posts_fields_and_returns_number():
    client, session = client_with([CREATED])
    number = client.create_incident({"short_description": "VPN down"})
    assert number == "INC100"
    method, url, kwargs = session.calls[0]
    assert (method, url) == ("POST", f"{BASE}/api/now/table/incident")
    assert kwargs["json"] == {"short_description": "VPN down"}


def test_delete_handles_empty_204_answer():
    # ServiceNow answers a delete with 204 and no body; that is success, not "asleep".
    client, _ = client_with([("DELETE", "/table/incident/", FakeResponse(status_code=204))])
    client.delete_incident("sys-1")


# --- seed command ---


def test_seed_sets_correlation_id(tmp_path):
    path = write_tickets(tmp_path, [ticket("VPN down for the whole floor")])
    client, session = client_with([NO_SEEDED, *users(("abel.tuter", "u-abel")), CREATED])

    assert main(["--file", str(path)], client=client) == 0

    (_, _, kwargs) = session.calls_to("POST")[0]
    assert kwargs["json"] == {
        "short_description": "VPN down for the whole floor",
        "description": "",
        "caller_id": "u-abel",
        "state": "1",
        "correlation_id": CORRELATION_ID,
    }


def test_seed_unknown_caller_is_error_and_continues(tmp_path, capsys):
    path = write_tickets(
        tmp_path,
        [ticket("Printer jam", caller="nobody"), ticket("Laptop slow", caller="abel.tuter")],
    )
    client, session = client_with([NO_SEEDED, *users(("abel.tuter", "u-abel")), CREATED])

    assert main(["--file", str(path)], client=client) == 1

    assert len(session.calls_to("POST")) == 1  # the second ticket was still created
    err = capsys.readouterr().err
    assert "nobody" in err
    assert "Created 1 of 2" in err


def test_seed_refuses_when_already_seeded(tmp_path, capsys):
    # Running the seed twice would double the tickets, so it stops and says to --clean first.
    path = write_tickets(tmp_path, [ticket("VPN down")])
    seeded = FakeResponse(json_data={"result": [{"sys_id": "s1", "number": "INC1"}]})
    client, session = client_with([("GET", "/table/incident", seeded)])

    assert main(["--file", str(path)], client=client) == 1

    assert session.calls_to("POST") == []
    assert "--clean" in capsys.readouterr().err


def test_seed_lookup_filters_on_correlation_id(tmp_path):
    path = write_tickets(tmp_path, [ticket("VPN down")])
    client, session = client_with([NO_SEEDED, *users(("abel.tuter", "u-abel")), CREATED])
    main(["--file", str(path)], client=client)

    query = session.calls[0][2]["params"]["sysparm_query"]
    assert query == f"correlation_id={CORRELATION_ID}^state!=8"


def test_clean_deletes_seeded_incidents():
    seeded = FakeResponse(
        json_data={
            "result": [{"sys_id": "s1", "number": "INC1"}, {"sys_id": "s2", "number": "INC2"}]
        }
    )
    client, session = client_with(
        [
            ("GET", "/table/incident", seeded),
            ("DELETE", "/table/incident/", FakeResponse(status_code=204)),
        ]
    )

    assert main(["--clean"], client=client) == 0

    urls = [url for _, url, _ in session.calls_to("DELETE")]
    assert urls == [f"{BASE}/api/now/table/incident/s1", f"{BASE}/api/now/table/incident/s2"]


def test_clean_cancels_when_delete_is_not_allowed():
    # The itil role usually can't delete incidents (HTTP 403), so clean cancels them instead.
    seeded = FakeResponse(json_data={"result": [{"sys_id": "s1", "number": "INC1"}]})
    client, session = client_with(
        [
            ("GET", "/table/incident", seeded),
            ("DELETE", "/table/incident/", FakeResponse(status_code=403)),
            ("PATCH", "/table/incident/", FakeResponse(json_data={})),
        ]
    )

    assert main(["--clean"], client=client) == 0

    (_, url, kwargs) = session.calls_to("PATCH")[0]
    assert url == f"{BASE}/api/now/table/incident/s1"
    assert kwargs["json"]["state"] == "8"
