import ssl
from unittest.mock import AsyncMock

import httpx
import pytest
from test_runtime import settings

from sausage_bot.network import HOST, MaxTransport, tls_context


def test_tls_is_scoped_and_verified():
    ctx = tls_context(settings(max_tls12_only=True))
    assert ctx.check_hostname and ctx.verify_mode == ssl.CERT_REQUIRED
    assert ctx.minimum_version == ctx.maximum_version == ssl.TLSVersion.TLSv1_2
    assert tls_context(settings()).maximum_version != ssl.TLSVersion.TLSv1_2


async def test_switch_before_send_and_prefer_working_ip(monkeypatch):
    seen = []

    async def send(req):
        seen.append(req.url.host)
        assert req.headers["host"] == HOST and req.extensions["sni_hostname"] == HOST
        assert req.content == b"test"
        if len(seen) == 1:
            await req.stream.aclose()
            raise httpx.ConnectTimeout("TLS")
        assert b"".join([chunk async for chunk in req.stream]) == b"test"
        return httpx.Response(200)

    transport = MaxTransport(httpx.MockTransport(send))
    monkeypatch.setattr(transport, "resolve", AsyncMock(return_value=["192.0.2.1", "192.0.2.2"]))
    async with httpx.AsyncClient(transport=transport) as client:
        for _ in range(2):
            assert (
                await client.post(f"https://{HOST}/messages", content=b"test")
            ).status_code == 200
    assert seen == ["192.0.2.1", "192.0.2.2", "192.0.2.2"]


@pytest.mark.parametrize(
    "failure", [httpx.ReadTimeout, httpx.WriteError, httpx.RemoteProtocolError]
)
async def test_no_retry_after_possible_send(monkeypatch, failure):
    send = AsyncMock(side_effect=failure("uncertain"))
    transport = MaxTransport(httpx.MockTransport(send))
    monkeypatch.setattr(transport, "resolve", AsyncMock(return_value=["192.0.2.1", "192.0.2.2"]))
    async with httpx.AsyncClient(transport=transport) as client:
        with pytest.raises(failure):
            await client.post(f"https://{HOST}/messages", content=b"test")
    assert send.await_count == 1
