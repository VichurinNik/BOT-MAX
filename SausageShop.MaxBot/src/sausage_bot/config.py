"""Configuration is loaded once. Never print a validation error with its input."""

import re
from pathlib import Path
from typing import Literal
from urllib.parse import urlsplit
from zoneinfo import ZoneInfo

from pydantic import Field, SecretStr, model_validator
from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    model_config = SettingsConfigDict(
        extra="forbid", hide_input_in_errors=True, env_ignore_empty=True
    )
    bot_mode: Literal["webhook", "polling", "mock"] = "mock"
    max_allowed_chat_id: int | None = Field(default=None, lt=0, ge=-(2**63))
    max_bot_token: SecretStr = SecretStr("")
    max_webhook_secret: SecretStr
    backend_bot_key: SecretStr
    callback_secret: SecretStr
    backend_base_url: str = "http://sausage-api:8080"
    contacts: str = ""
    business_timezone: str = "Europe/Moscow"
    pin_announcements: bool = False
    outbox_enabled: bool = False
    outbox_poll_interval: float = Field(default=3, ge=0.5, le=60)
    http_timeout: float = Field(default=10, gt=0, le=30)
    webhook_host: str = "127.0.0.1"
    webhook_port: int = Field(default=8443, ge=1, le=65535)
    tls_cert: Path | None = None
    tls_key: Path | None = None
    max_ca_file: Path | None = None
    max_tls12_only: bool = False
    max_ipv4_failover: bool = False
    state_dir: Path = Path("state")
    mock_capture: bool = False

    @model_validator(mode="after")
    def check(self):
        token = self.max_bot_token.get_secret_value()
        hook = self.max_webhook_secret.get_secret_value()
        keys = [
            self.backend_bot_key.get_secret_value(),
            hook,
            self.callback_secret.get_secret_value(),
        ]
        if token and (not token.isascii() or not token.isprintable() or " " in token):
            raise ValueError("Check token format")
        if (self.bot_mode == "mock") == bool(token) or (
            self.mock_capture and self.bot_mode != "mock"
        ):
            raise ValueError("Check transport and token")
        if (
            not re.fullmatch("[a-zA-Z0-9-]{32,256}", hook)
            or any(len(k) < 32 or not k.isascii() for k in keys)
            or len(set(keys + [token])) != 4
        ):
            raise ValueError("Check independent service secrets")
        parsed = urlsplit(self.backend_base_url)
        if (
            not parsed.hostname
            or parsed.username
            or parsed.query
            or parsed.fragment
            or parsed.path not in ("", "/")
            or not (
                parsed.scheme == "https"
                or (
                    parsed.scheme == "http"
                    and parsed.hostname in ("sausage-api", "localhost", "127.0.0.1", "::1")
                )
            )
        ):
            raise ValueError("Unsafe backend origin")
        if bool(self.tls_cert) != bool(self.tls_key) or (
            not self.tls_cert and self.webhook_host not in ("127.0.0.1", "localhost", "::1")
        ):
            raise ValueError("TLS required")
        ZoneInfo(self.business_timezone)
        return self


def load() -> Settings:
    values = {}
    for key, name in {
        "backend_bot_key": "bot",
        "max_webhook_secret": "webhook",
        "callback_secret": "callback",
        "max_bot_token": "max-token",
    }.items():
        file = Path("/run/secrets") / name
        if file.exists():
            values[key] = file.read_text().strip()
    return Settings(**values)  # type: ignore[arg-type]
