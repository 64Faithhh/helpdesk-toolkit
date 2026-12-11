"""Talks to ServiceNow's Table API (a web address programs use to read and write records).

Every failure becomes a ServiceNowError with a plain message saying what to check.
"""

import requests

from helpdesk_triage.rules import Decision, Ticket

WAKE_HINT = "The instance may be asleep: wake it at developer.servicenow.com."


class ServiceNowError(Exception):
    """Something went wrong talking to ServiceNow. The message says what to check."""


class ServiceNowClient:
    def __init__(
        self,
        base_url: str,
        user: str,
        password: str,
        session: requests.Session | None = None,
        timeout: float = 15,
    ):
        self.base_url = base_url.rstrip("/")
        self.auth = (user, password)
        self.session = session or requests.Session()
        self.timeout = timeout
        self._group_ids: dict[str, str] = {}

    def _request(self, method: str, path: str, **kwargs) -> dict:
        url = f"{self.base_url}/api/now/table/{path}"
        try:
            resp = self.session.request(
                method,
                url,
                auth=self.auth,
                headers={"Accept": "application/json"},
                timeout=self.timeout,
                **kwargs,
            )
        except requests.Timeout as e:
            raise ServiceNowError(
                f"ServiceNow did not answer within {self.timeout}s. {WAKE_HINT}"
            ) from e
        except requests.ConnectionError as e:
            raise ServiceNowError(
                f"Could not connect to {self.base_url}. Check SN_INSTANCE in .env. {WAKE_HINT}"
            ) from e

        if resp.status_code == 401:
            raise ServiceNowError(
                "ServiceNow refused the login (HTTP 401). Check SN_USER and SN_PASSWORD in .env."
            )
        if resp.status_code >= 400:
            raise ServiceNowError(
                f"ServiceNow answered HTTP {resp.status_code} for {method} {path}. {WAKE_HINT}"
            )
        try:
            return resp.json()
        except ValueError as e:
            # A sleeping developer instance answers with a web page instead of JSON.
            raise ServiceNowError(f"ServiceNow sent a web page, not data. {WAKE_HINT}") from e

    def get_untriaged(self) -> list[Ticket]:
        """New incidents (state 1) with no assignment group yet."""
        data = self._request(
            "GET",
            "incident",
            params={
                "sysparm_query": "state=1^assignment_groupISEMPTY",
                "sysparm_fields": "sys_id,number,short_description,description,caller_id.vip",
                "sysparm_limit": 100,
            },
        )
        return [
            Ticket(
                sys_id=row["sys_id"],
                number=row["number"],
                short_description=row.get("short_description") or "",
                description=row.get("description") or "",
                caller_vip=row.get("caller_id.vip") == "true",
            )
            for row in data.get("result", [])
        ]

    def group_sys_id(self, name: str) -> str:
        """Look up an assignment group's internal ID (sys_id) by its name. Cached."""
        if name not in self._group_ids:
            data = self._request(
                "GET",
                "sys_user_group",
                params={"sysparm_query": f"name={name}", "sysparm_fields": "sys_id,name"},
            )
            rows = data.get("result", [])
            if not rows:
                raise ServiceNowError(
                    f"Assignment group '{name}' not found in ServiceNow. "
                    "Fix the name in rules.toml or create the group."
                )
            self._group_ids[name] = rows[0]["sys_id"]
        return self._group_ids[name]

    def update(self, ticket: Ticket, decision: Decision, group_id: str) -> None:
        """Write impact, urgency, group and a work note explaining why."""
        note = "Triaged by helpdesk-toolkit:\n- " + "\n- ".join(decision.reasons)
        self._request(
            "PATCH",
            f"incident/{ticket.sys_id}",
            json={
                "impact": str(decision.impact),
                "urgency": str(decision.urgency),
                "assignment_group": group_id,
                "work_notes": note,
            },
        )
