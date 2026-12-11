"""Tests for the ServiceNow client, using a fake session (no network)."""

import pytest
from fakes import CONNECTION_ERROR, TIMEOUT, FakeResponse, FakeSession, group, incident

from helpdesk_triage.rules import Decision, Ticket
from helpdesk_triage.servicenow import ServiceNowClient, ServiceNowError

BASE = "https://dev12345.service-now.com"


def client_with(routes):
    session = FakeSession(routes)
    return ServiceNowClient(BASE, "svc_helpdesk_triage", "pw", session=session), session


def test_get_untriaged_parses_vip():
    data = {"result": [incident("INC1", "VPN down", vip="true"), incident("INC2", "Printer")]}
    client, _ = client_with([("GET", "/table/incident", FakeResponse(json_data=data))])

    tickets = client.get_untriaged()

    assert [t.number for t in tickets] == ["INC1", "INC2"]
    assert tickets[0].caller_vip is True
    assert tickets[1].caller_vip is False


def test_query_params_exact():
    client, session = client_with(
        [("GET", "/table/incident", FakeResponse(json_data={"result": []}))]
    )
    client.get_untriaged()

    method, url, kwargs = session.calls[0]
    assert url == f"{BASE}/api/now/table/incident"
    assert kwargs["params"]["sysparm_query"] == "state=1^assignment_groupISEMPTY"
    assert kwargs["params"]["sysparm_fields"] == (
        "sys_id,number,short_description,description,caller_id.vip"
    )
    assert kwargs["params"]["sysparm_limit"] == 100
    assert kwargs["auth"] == ("svc_helpdesk_triage", "pw")
    assert kwargs["timeout"] == 15


def test_trailing_slash_in_instance_url_is_ok():
    session = FakeSession([("GET", "/table/incident", FakeResponse(json_data={"result": []}))])
    ServiceNowClient(BASE + "/", "u", "p", session=session).get_untriaged()
    assert session.calls[0][1] == f"{BASE}/api/now/table/incident"


def test_401_message():
    client, _ = client_with([("GET", "/table/incident", FakeResponse(status_code=401))])
    with pytest.raises(ServiceNowError, match="SN_USER"):
        client.get_untriaged()


def test_server_error_mentions_asleep():
    client, _ = client_with([("GET", "/table/incident", FakeResponse(status_code=503))])
    with pytest.raises(ServiceNowError, match="asleep"):
        client.get_untriaged()


def test_html_instead_of_json_mentions_asleep():
    # A sleeping developer instance answers with a web page, not JSON.
    page = FakeResponse(status_code=200, json_data=None, text="<html>Instance hibernating</html>")
    client, _ = client_with([("GET", "/table/incident", page)])
    with pytest.raises(ServiceNowError, match="asleep"):
        client.get_untriaged()


def test_timeout_message():
    client, _ = client_with([("GET", "/table/incident", TIMEOUT)])
    with pytest.raises(ServiceNowError, match="did not answer"):
        client.get_untriaged()


def test_connection_error_message():
    client, _ = client_with([("GET", "/table/incident", CONNECTION_ERROR)])
    with pytest.raises(ServiceNowError, match="SN_INSTANCE"):
        client.get_untriaged()


def test_group_lookup_and_cache():
    client, session = client_with(
        [("GET", "/table/sys_user_group", FakeResponse(json_data=group("g-net", "Network")))]
    )
    assert client.group_sys_id("Network") == "g-net"
    assert client.group_sys_id("Network") == "g-net"
    assert len(session.calls) == 1  # second lookup came from the cache
    assert session.calls[0][2]["params"]["sysparm_query"] == "name=Network"


def test_group_not_found():
    empty = FakeResponse(json_data={"result": []})
    client, _ = client_with([("GET", "/table/sys_user_group", empty)])
    with pytest.raises(ServiceNowError, match="Assignment group 'Nope' not found"):
        client.group_sys_id("Nope")


def test_update_payload():
    client, session = client_with([("PATCH", "/table/incident/", FakeResponse(json_data={}))])
    ticket = Ticket("sys-1", "INC1", "VPN down", "", False)
    decision = Decision(1, 2, "Network", ["impact High: matched 'outage'", "group Network"])

    client.update(ticket, decision, "g-net")

    method, url, kwargs = session.calls[0]
    assert url == f"{BASE}/api/now/table/incident/sys-1"
    assert kwargs["json"] == {
        "impact": "1",
        "urgency": "2",
        "assignment_group": "g-net",
        "work_notes": (
            "Triaged by helpdesk-toolkit:\n- impact High: matched 'outage'\n- group Network"
        ),
    }
