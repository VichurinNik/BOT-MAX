"""Read-only MAX connectivity check. No polling, messages, API or order database."""

import asyncio
import secrets
import sys

import httpx
from pydantic import SecretStr

from .clients import ApiError, MaxClient
from .config import Settings
from .network import HOST, transport


async def probe() -> None:
    token = sys.stdin.readline().strip()
    if not token or not token.isascii() or not token.isprintable():
        raise SystemExit("Check token file")

    cfg = Settings(
        max_webhook_secret=SecretStr(secrets.token_hex(32)),
        backend_bot_key=SecretStr(secrets.token_hex(32)),
        callback_secret=SecretStr(secrets.token_hex(32)),
    )
    async with httpx.AsyncClient(
        base_url=f"https://{HOST}", transport=transport(cfg), trust_env=False
    ) as http:
        client = MaxClient(http, token)
        me = await client.me()
        print("MAX ID:", me["user_id"], flush=True)
        print("Webhooks:", len((await client.subscriptions())["subscriptions"]))


if __name__ == "__main__":
    try:
        asyncio.run(probe())
    except ApiError as exc:
        raise SystemExit(f"MAX check failed (status {exc.status})") from None
    except (OSError, ValueError):
        raise SystemExit("Check MAX settings and CA file") from None
