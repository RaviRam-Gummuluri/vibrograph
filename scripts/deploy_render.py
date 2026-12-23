"""Publish a selected Git commit to an existing Render web service."""

import argparse
import json
import os
import re
import sys
import time
from dataclasses import dataclass, field
from urllib.error import HTTPError, URLError
from urllib.parse import urlsplit
from urllib.request import HTTPRedirectHandler, Request, build_opener

RENDER_API = "https://api.render.com/v1"
FAILED_STATUSES = {
    "build_failed",
    "update_failed",
    "pre_deploy_failed",
    "canceled",
    "deactivated",
}
PENDING_STATUSES = {
    "created",
    "queued",
    "build_in_progress",
    "pre_deploy_in_progress",
    "update_in_progress",
}


class DeploymentError(RuntimeError):
    pass


class RequestError(DeploymentError):
    def __init__(self, message, *, retryable=False):
        super().__init__(message)
        self.retryable = retryable


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, request, fp, code, message, headers, new_url):
        return None


def request_json(method, url, *, token=None, payload=None):
    headers = {"Accept": "application/json"}
    if token:
        headers["Authorization"] = f"Bearer {token}"
    data = None
    if payload is not None:
        data = json.dumps(payload).encode()
        headers["Content-Type"] = "application/json"
    request = Request(url, data=data, headers=headers, method=method)
    try:
        with build_opener(NoRedirect()).open(request, timeout=30) as response:
            body = response.read()
            return json.loads(body) if body else {}
    except HTTPError as exc:
        raise RequestError(
            f"{method} request failed with HTTP {exc.code}",
            retryable=exc.code == 429 or exc.code >= 500,
        ) from None
    except (URLError, TimeoutError, OSError):
        raise RequestError(
            f"{method} request could not reach the server", retryable=True
        ) from None
    except (ValueError, UnicodeError):
        raise DeploymentError(f"{method} request did not return valid JSON") from None


def required(environment, name):
    value = environment.get(name, "").strip()
    if not value:
        raise DeploymentError(f"Configure {name} in the GitHub repository secrets or variables.")
    return value


def https_origin(value, name):
    parsed = urlsplit(value)
    if (
        parsed.scheme != "https"
        or not parsed.hostname
        or parsed.username
        or parsed.password
        or parsed.path not in ("", "/")
        or parsed.query
        or parsed.fragment
        or any(character.isspace() for character in value)
    ):
        raise DeploymentError(f"{name} must be an HTTPS origin without a path.")
    return f"https://{parsed.netloc}"


@dataclass(frozen=True)
class Configuration:
    api_key: str = field(repr=False)
    service_id: str
    service_url: str
    repository: str
    branch: str
    runtime: dict[str, str] = field(repr=False)

    @classmethod
    def from_environment(cls, environment):
        database = required(environment, "DATABASE_URL")
        if not database.startswith(
            ("postgres://", "postgresql://", "postgresql+psycopg://")
        ):
            raise DeploymentError("DATABASE_URL must reference PostgreSQL.")
        service_id = required(environment, "RENDER_SERVICE_ID")
        if not re.fullmatch(r"srv-[a-zA-Z0-9_-]+", service_id):
            raise DeploymentError("RENDER_SERVICE_ID must be a Render service ID.")
        runtime = {
            "DATABASE_URL": database,
            "ADMIN_TOKEN": required(environment, "ADMIN_TOKEN"),
            "ADMIN_ORIGINS": https_origin(
                required(environment, "VERCEL_ADMIN_URL"), "VERCEL_ADMIN_URL"
            ),
        }
        for name in ("GEMINI_API_KEY", "GEMINI_MODEL"):
            value = environment.get(name, "").strip()
            if value:
                runtime[name] = value
        return cls(
            api_key=required(environment, "RENDER_API_KEY"),
            service_id=service_id,
            service_url=https_origin(
                required(environment, "RENDER_API_URL"), "RENDER_API_URL"
            ),
            repository=required(environment, "GITHUB_REPOSITORY"),
            branch=required(environment, "DEFAULT_BRANCH"),
            runtime=runtime,
        )


def validate_service(service, config):
    if service.get("id") != config.service_id or service.get("type") != "web_service":
        raise DeploymentError("The selected Render service is not a web service.")
    expected_repo = f"https://github.com/{config.repository}".lower()
    actual_repo = (service.get("repo") or "").rstrip("/").removesuffix(".git").lower()
    if actual_repo != expected_repo or service.get("branch") != config.branch:
        raise DeploymentError(
            "The Render service must be linked to this repository and its default branch."
        )
    trigger = service.get("autoDeployTrigger")
    if (trigger is not None and trigger != "off") or (
        trigger is None and service.get("autoDeploy") != "no"
    ):
        raise DeploymentError(
            "Disable automatic deploys in the Render service settings."
        )
    details = service.get("serviceDetails") or {}
    if (details.get("url") or "").rstrip("/") != config.service_url:
        raise DeploymentError(
            "RENDER_API_URL does not match the selected Render service's HTTPS URL."
        )


def deploy(
    config, commit, version, request=request_json, pause=time.sleep, max_polls=120
):
    if not re.fullmatch(r"[0-9a-f]{40}", commit):
        raise DeploymentError("A full Git commit SHA is required.")
    service_endpoint = f"{RENDER_API}/services/{config.service_id}"
    service = request("GET", service_endpoint, token=config.api_key)
    validate_service(service, config)

    # Configure only the linked, validated service before syncing credentials.
    details = service.get("serviceDetails") or {}
    changes = {}
    if (service.get("rootDir") or "").strip("/") != "services/api":
        changes["rootDir"] = "services/api"
    commands = {
        "buildCommand": "pip install -r requirements.txt",
        "startCommand": "uvicorn app:app --host 0.0.0.0 --port $PORT",
    }
    current_commands = details.get("envSpecificDetails") or {}
    service_details = {}
    if details.get("healthCheckPath") != "/ready":
        service_details["healthCheckPath"] = "/ready"
    if any(current_commands.get(key) != value for key, value in commands.items()):
        service_details["envSpecificDetails"] = commands
    if service_details:
        changes["serviceDetails"] = service_details
    if changes:
        request("PATCH", service_endpoint, token=config.api_key, payload=changes)
        print("Render build and health check settings synchronized.")

    for key, value in config.runtime.items():
        request(
            "PUT",
            f"{service_endpoint}/env-vars/{key}",
            token=config.api_key,
            payload={"value": value},
        )
    print("Render runtime configuration synchronized.")

    deployment = request(
        "POST",
        f"{service_endpoint}/deploys",
        token=config.api_key,
        payload={"commitId": commit},
    )
    deploy_id = deployment.get("id", "")
    if not re.fullmatch(r"dep-[a-zA-Z0-9_-]+", deploy_id):
        raise DeploymentError("Render did not return a deployment ID.")
    print(f"Render deployment {deploy_id} started.")
    endpoint = f"{service_endpoint}/deploys/{deploy_id}"
    for _ in range(max_polls):
        try:
            current = request("GET", endpoint, token=config.api_key)
        except RequestError as exc:
            if not exc.retryable:
                raise
            print("Temporary deployment status error; retrying.")
            pause(10)
            continue
        status = current.get("status")
        print(f"Render status: {status}")
        if status == "live":
            if (current.get("commit") or {}).get("id") != commit:
                raise DeploymentError("Render deployed a different Git commit.")
            break
        if status in FAILED_STATUSES or status not in PENDING_STATUSES:
            raise DeploymentError(f"Render deployment ended with status {status}.")
        pause(10)
    else:
        raise DeploymentError(f"Timed out waiting for Render deployment {deploy_id}.")

    # The public service request must never receive the Render management token.
    for _ in range(12):
        try:
            ready = request("GET", f"{config.service_url}/ready")
        except RequestError as exc:
            if not exc.retryable:
                raise
        else:
            if (
                ready.get("status") == "ok"
                and ready.get("version") == version
                and ready.get("commit") == commit
            ):
                return deploy_id
        pause(5)
    raise DeploymentError(
        "Render is live, but its readiness endpoint did not confirm the selected version and commit."
    )


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--commit", required=True)
    parser.add_argument("--version", required=True)
    args = parser.parse_args()
    try:
        config = Configuration.from_environment(os.environ)
        deploy_id = deploy(config, args.commit, args.version)
    except DeploymentError as exc:
        print(f"Deployment failed: {exc}", file=sys.stderr)
        return 1
    if output := os.getenv("GITHUB_OUTPUT"):
        with open(output, "a", encoding="utf-8") as stream:
            stream.write(f"url={config.service_url}\ndeploy_id={deploy_id}\n")
    print(f"Published API {args.version} at {config.service_url}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
