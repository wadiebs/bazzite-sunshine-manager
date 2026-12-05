"""Local Sunshine Web UI API client (HTTP Basic authentication)."""

import base64
import http.client
import json
import ssl
import urllib.error
import urllib.request

from common.session_cleanup import REMOVE_APP_CLEANUP_FIELD, remove_app_session_cleanup


class SunshineAPIError(RuntimeError):
    pass


class SunshineAPIUnavailableError(SunshineAPIError):
    """The local Sunshine HTTPS API could not be reached."""


class _NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


class SunshineAPI:
    def __init__(self, username, password, port=47990, verify_tls=False):
        if not username or not password or ":" in username:
            raise SunshineAPIError("Provide a Sunshine username (without ':') and password.")
        if not 1 <= port <= 65535:
            raise SunshineAPIError("Sunshine API port must be between 1 and 65535.")
        self.url = f"https://localhost:{port}"
        token = base64.b64encode(f"{username}:{password}".encode()).decode("ascii")
        self.headers = {"Authorization": f"Basic {token}", "Content-Type": "application/json"}
        context = ssl.create_default_context()
        if not verify_tls:
            # Sunshine ships a self-signed certificate; this client is localhost-only.
            context.check_hostname = False
            context.verify_mode = ssl.CERT_NONE
        self.opener = urllib.request.build_opener(
            urllib.request.ProxyHandler({}), _NoRedirect(),
            urllib.request.HTTPSHandler(context=context),
        )

    def _request(self, method, path, payload=None):
        request = urllib.request.Request(
            self.url + path, headers=self.headers, method=method,
            data=json.dumps(payload).encode() if payload is not None else None,
        )
        try:
            with self.opener.open(request, timeout=15) as response:
                body = response.read()
                if path == "/api/restart" and not body:
                    return {}
                result = json.loads(body)
        except urllib.error.HTTPError as exc:
            if exc.code in (401, 403):
                raise SunshineAPIError("Sunshine authentication/access denied; check username and password.") from None
            raise SunshineAPIError(f"Sunshine API returned HTTP {exc.code}.") from None
        except http.client.RemoteDisconnected as exc:
            if path == "/api/restart":
                # Sunshine can exit before sending an HTTP response.
                return {}
            raise SunshineAPIError(f"Sunshine API disconnected at {self.url}.") from exc
        except (urllib.error.URLError, OSError) as exc:
            raise SunshineAPIUnavailableError(
                f"Cannot reach Sunshine API at {self.url}; check that Sunshine is running."
            ) from exc
        except (ValueError, UnicodeError):
            raise SunshineAPIError("Sunshine API returned invalid JSON.") from None
        if not isinstance(result, dict) or result.get("status") is False:
            raise SunshineAPIError("Sunshine API reported a failed request.")
        return result

    def list_apps(self):
        apps = self._request("GET", "/api/apps").get("apps")
        if not isinstance(apps, list) or any(
            not isinstance(app, dict) or not isinstance(app.get("name"), str)
            for app in apps
        ):
            raise SunshineAPIError("Sunshine API returned an invalid application list.")
        return apps

    def get_config(self):
        return self._request("GET", "/api/config")

    def set_global_prep_commands(self, commands):
        config = self.get_config()
        for field in ("status", "platform", "version"):
            config.pop(field, None)
        if config.get("global_prep_cmd", []) == commands:
            return False
        config["global_prep_cmd"] = commands
        if self._request("POST", "/api/config", config).get("status") is not True:
            raise SunshineAPIError("Sunshine API did not confirm the global command settings were saved.")
        return True

    def upsert_app(self, app):
        # Saves can reorder the list, so indexes must never be cached across saves.
        existing = self.list_apps()
        matches = [i for i, item in enumerate(existing) if item["name"] == app["name"]]
        if len(matches) > 1:
            raise SunshineAPIError(f"Multiple Sunshine applications named {app['name']!r}; resolve duplicates first.")
        index = matches[0] if matches else -1
        payload = dict(existing[index]) if index >= 0 else {}
        update = dict(app)
        if update.pop(REMOVE_APP_CLEANUP_FIELD, False):
            remove_app_session_cleanup(payload)
        payload.update(update)
        payload["index"] = index
        # Older importers emit config-compatible placeholders, not API field types.
        if payload.get("detached") is False:
            payload["detached"] = []
        if payload.get("cmd") == []:
            payload["cmd"] = ""
        if self._request("POST", "/api/apps", payload).get("status") is not True:
            raise SunshineAPIError("Sunshine API did not confirm the application was saved.")
        return "Updated" if index >= 0 else "Created"

    def restart(self):
        self._request("POST", "/api/restart")
