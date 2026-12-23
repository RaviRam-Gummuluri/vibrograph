import unittest
from dataclasses import replace
from unittest.mock import Mock

from deploy_render import Configuration, DeploymentError, RequestError, deploy

COMMIT = "a" * 40
VERSION = "1.6.1"
ENVIRONMENT = {
    "RENDER_API_KEY": "fake-management-token",
    "RENDER_SERVICE_ID": "srv-test",
    "RENDER_API_URL": "https://api-test.onrender.com",
    "GITHUB_REPOSITORY": "Example/vibrograph",
    "DEFAULT_BRANCH": "main",
    "DATABASE_URL": "postgresql://test:fake-password@database.example/catalog?sslmode=require",
    "ADMIN_TOKEN": "fake-admin-token",
    "VERCEL_ADMIN_URL": "https://admin-test.vercel.app/",
    "GEMINI_API_KEY": "fake-gemini-token",
}


class RenderDeploymentTest(unittest.TestCase):
    def setUp(self):
        self.config = Configuration.from_environment(ENVIRONMENT)
        self.service = {
            "id": self.config.service_id,
            "type": "web_service",
            "repo": "https://github.com/example/vibrograph",
            "branch": "main",
            "rootDir": "services/api",
            "autoDeployTrigger": "off",
            "serviceDetails": {
                "url": self.config.service_url,
                "healthCheckPath": "/ready",
                "envSpecificDetails": {
                    "buildCommand": "pip install -r requirements.txt",
                    "startCommand": "uvicorn app:app --host 0.0.0.0 --port $PORT",
                },
            },
        }

    def test_runtime_configuration_updates_and_exact_commit_verification(self):
        pending = iter(
            [
                {"status": "queued"},
                {"status": "build_in_progress"},
                {"status": "live", "commit": {"id": COMMIT}},
            ]
        )
        ready = iter(
            [
                {"status": "ok", "version": "1.6.0", "commit": "b" * 40},
                {"status": "ok", "version": VERSION, "commit": COMMIT},
            ]
        )
        calls = []

        def request(method, url, *, token=None, payload=None):
            calls.append((method, url, token, payload))
            if url.endswith("/ready"):
                self.assertIsNone(token)
                return next(ready)
            self.assertEqual(token, self.config.api_key)
            if method == "PUT":
                return {}
            if method == "POST":
                self.assertEqual(payload, {"commitId": COMMIT})
                return {"id": "dep-test"}
            if url.endswith("/deploys/dep-test"):
                return next(pending)
            return self.service

        result = deploy(self.config, COMMIT, VERSION, request=request, pause=Mock())
        self.assertEqual(result, "dep-test")
        updates = {
            url.rsplit("/", 1)[1]: payload["value"]
            for method, url, _, payload in calls
            if method == "PUT"
        }
        self.assertEqual(updates, self.config.runtime)
        self.assertEqual(updates["ADMIN_ORIGINS"], "https://admin-test.vercel.app")
        self.assertEqual(sum(method == "POST" for method, *_ in calls), 1)

    def test_configures_root_directory_and_health_check_before_deploy(self):
        self.service["rootDir"] = ""
        self.service["serviceDetails"]["healthCheckPath"] = "/"
        self.service["serviceDetails"]["envSpecificDetails"] = {}
        responses = [self.service, {}] + [{}] * len(self.config.runtime)
        responses += [
            {"id": "dep-test"},
            {"status": "live", "commit": {"id": COMMIT}},
            {"status": "ok", "version": VERSION, "commit": COMMIT},
        ]
        request = Mock(side_effect=responses)
        deploy(self.config, COMMIT, VERSION, request=request, pause=Mock())
        patch = request.call_args_list[1]
        self.assertEqual(patch.args[0], "PATCH")
        self.assertEqual(patch.kwargs["payload"], {
            "rootDir": "services/api",
            "serviceDetails": {
                "healthCheckPath": "/ready",
                "envSpecificDetails": {
                    "buildCommand": "pip install -r requirements.txt",
                    "startCommand": "uvicorn app:app --host 0.0.0.0 --port $PORT",
                },
            },
        })

    def test_rejects_auto_deploy_before_updating_any_secrets(self):
        self.service["autoDeployTrigger"] = "commit"
        request = Mock(return_value=self.service)
        with self.assertRaisesRegex(DeploymentError, "Disable automatic deploys"):
            deploy(self.config, COMMIT, VERSION, request=request, pause=Mock())
        self.assertEqual(request.call_count, 1)

    def test_rejects_wrong_service_url_before_updating_secrets(self):
        request = Mock(return_value=self.service)
        config = replace(self.config, service_url="https://wrong-api.onrender.com")
        with self.assertRaisesRegex(DeploymentError, "does not match"):
            deploy(config, COMMIT, VERSION, request=request, pause=Mock())
        self.assertEqual(request.call_count, 1)

    def test_failed_deploy_stops_without_publication_success(self):
        responses = [self.service] + [{}] * len(self.config.runtime)
        responses += [{"id": "dep-test"}, {"status": "build_failed"}]
        request = Mock(side_effect=responses)
        with self.assertRaisesRegex(DeploymentError, "build_failed"):
            deploy(self.config, COMMIT, VERSION, request=request, pause=Mock())

    def test_live_wrong_commit_is_rejected(self):
        responses = [self.service] + [{}] * len(self.config.runtime)
        responses += [
            {"id": "dep-test"},
            {"status": "live", "commit": {"id": "b" * 40}},
        ]
        request = Mock(side_effect=responses)
        with self.assertRaisesRegex(DeploymentError, "different Git commit"):
            deploy(self.config, COMMIT, VERSION, request=request, pause=Mock())

    def test_transient_status_errors_are_retried(self):
        responses = [self.service] + [{}] * len(self.config.runtime)
        responses += [
            {"id": "dep-test"},
            RequestError("Temporary error", retryable=True),
            {"status": "live", "commit": {"id": COMMIT}},
            {"status": "ok", "version": VERSION, "commit": COMMIT},
        ]
        pause = Mock()
        result = deploy(
            self.config,
            COMMIT,
            VERSION,
            request=Mock(side_effect=responses),
            pause=pause,
        )
        self.assertEqual(result, "dep-test")
        pause.assert_called_once_with(10)

    def test_never_accepts_sqlite_for_hosted_database(self):
        with self.assertRaisesRegex(DeploymentError, "PostgreSQL"):
            Configuration.from_environment(
                {**ENVIRONMENT, "DATABASE_URL": "sqlite:///catalog.db"}
            )

    def test_optional_ai_key_does_not_erase_existing_value(self):
        config = Configuration.from_environment({**ENVIRONMENT, "GEMINI_API_KEY": ""})
        self.assertNotIn("GEMINI_API_KEY", config.runtime)


if __name__ == "__main__":
    unittest.main()
