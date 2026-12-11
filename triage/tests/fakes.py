"""A fake ServiceNow for tests: records every request, returns canned answers. No network."""

import requests


class FakeResponse:
    def __init__(self, status_code=200, json_data=None, text=""):
        self.status_code = status_code
        self._json = json_data
        self.text = text

    def json(self):
        if self._json is None:
            raise ValueError("not JSON")
        return self._json


class FakeSession:
    """Stands in for requests.Session.

    routes: list of (method, url_part, answer). The first route whose method matches
    and whose url_part is in the URL answers. An answer is a FakeResponse, or an
    exception to raise (like requests.Timeout).
    """

    def __init__(self, routes):
        self.routes = routes
        self.calls = []  # (method, url, kwargs)

    def request(self, method, url, **kwargs):
        self.calls.append((method, url, kwargs))
        # Match on the URL plus its query, e.g. ".../sys_user_group?sysparm_query=name=Network"
        params = kwargs.get("params") or {}
        full = url + "?" + "&".join(f"{k}={v}" for k, v in params.items())
        for route_method, url_part, answer in self.routes:
            if route_method == method and url_part in full:
                if isinstance(answer, Exception):
                    raise answer
                return answer
        raise AssertionError(f"Unexpected request: {method} {url}")

    def calls_to(self, method):
        return [c for c in self.calls if c[0] == method]


def incident(number, short, vip="false", description="", sys_id=None):
    return {
        "sys_id": sys_id or f"id-{number}",
        "number": number,
        "short_description": short,
        "description": description,
        "caller_id.vip": vip,
    }


def group(sys_id, name):
    return {"result": [{"sys_id": sys_id, "name": name}]}


TIMEOUT = requests.Timeout("timed out")
CONNECTION_ERROR = requests.ConnectionError("refused")
