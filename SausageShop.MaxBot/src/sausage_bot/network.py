"""MAX-only transport. Preserve HTTPS identity when trying alternate DNS answers."""

import asyncio
import socket
import ssl
import time

import httpx

from .config import Settings

HOST = "platform-api2.max.ru"


def tls_context(cfg: Settings) -> ssl.SSLContext:
    ctx = ssl.create_default_context()
    if cfg.max_ca_file:
        ctx.load_verify_locations(cafile=str(cfg.max_ca_file))
    if cfg.max_tls12_only:
        ctx.minimum_version = ctx.maximum_version = ssl.TLSVersion.TLSv1_2
    return ctx


class MaxTransport(httpx.AsyncBaseTransport):
    def __init__(self, inner: httpx.AsyncBaseTransport):
        self.inner = inner
        self.preferred = ""
        self.addresses: list[str] = []
        self.expires = 0.0

    async def resolve(self) -> list[str]:
        if time.monotonic() >= self.expires:
            try:
                rows = await asyncio.wait_for(
                    asyncio.get_running_loop().getaddrinfo(
                        HOST, 443, family=socket.AF_INET, type=socket.SOCK_STREAM
                    ),
                    timeout=4,
                )
            except (OSError, TimeoutError) as exc:
                raise httpx.ConnectError("MAX DNS unavailable") from exc
            self.addresses = list(dict.fromkeys(str(row[4][0]) for row in rows))
            self.expires = time.monotonic() + 60
        return self.addresses

    async def handle_async_request(self, request: httpx.Request) -> httpx.Response:
        url = request.url
        if url.scheme != "https" or url.host != HOST or url.port not in (443, None):
            raise httpx.UnsupportedProtocol("Unexpected MAX origin")
        addresses = await self.resolve()
        ordered = sorted(addresses, key=lambda ip: ip != self.preferred)
        for ip in ordered[:3]:
            # httpcore closes the attempt's stream even on a failed TCP connect.
            # MAX sends buffered JSON. Each attempt needs an independent stream.
            attempt = httpx.Request(
                request.method,
                url.copy_with(host=ip),
                headers=request.headers,
                content=request.content,
            )
            timeout = dict(request.extensions.get("timeout", {}))
            timeout["connect"] = min(timeout.get("connect") or 3.0, 3.0)
            attempt.extensions = {**request.extensions, "sni_hostname": HOST, "timeout": timeout}
            try:
                response = await self.inner.handle_async_request(attempt)
            except (httpx.ConnectTimeout, httpx.ConnectError):
                # No HTTP request was sent. Never replay a write/read failure.
                continue
            self.preferred = ip
            return response
        self.expires = 0.0
        raise httpx.ConnectError("MAX connection failed", request=request)

    async def aclose(self) -> None:
        await self.inner.aclose()


def transport(cfg: Settings) -> httpx.AsyncBaseTransport:
    inner = httpx.AsyncHTTPTransport(verify=tls_context(cfg), trust_env=False)
    return MaxTransport(inner) if cfg.max_ipv4_failover else inner
