from unittest.mock import AsyncMock, patch

import pytest
from fastapi.testclient import TestClient

from app.main import app
from app.routers import feedback
from app.services.email import EmailSender
from tests.fakes import FakeRedis

client = TestClient(app)
url = "/v1/feedback"
payload = {"category": "idea", "message": "  Aș vrea o opțiune nouă.  "}


@pytest.fixture
def outbox():
    with (
        patch("app.services.rate_limit.Redis.from_url", return_value=FakeRedis()),
        patch.object(feedback.email_sender, "_send", new_callable=AsyncMock) as send,
    ):
        yield send


@pytest.mark.parametrize("reply", [None, "parent@example.org"])
def test_feedback_is_private_and_needs_no_account(outbox, reply):
    data = dict(payload)
    if reply:
        data["reply_email"] = reply
    result = client.post(url, json=data)
    assert result.status_code == 200 and result.json() == {"status": "sent"}
    outbox.assert_awaited_once()
    kwargs = outbox.await_args.kwargs
    assert kwargs["to"] == feedback.email_sender._contact_inbox()
    assert kwargs["reply_to"] == reply and not kwargs["allow_dev_log"]
    assert kwargs["text"].endswith(payload["message"].strip())
    assert payload["message"].strip() not in kwargs["subject"]


@pytest.mark.parametrize("changes", [
    {"message": "  \n "}, {"message": "a" * 2001}, {"category": "review"},
    {"reply_email": "invalid"}, {"reply_email": "a@example.org\r\nBcc: b@example.org"},
    {"child_id": "unexpected"}, {"to": "other@example.org"},
])
def test_bad_input_never_sends(outbox, changes):
    assert client.post(url, json=payload | changes).status_code == 422
    outbox.assert_not_called()


def test_feedback_limit_applies_without_reply_address(outbox):
    for _ in range(5):
        assert client.post(url, json=payload).status_code == 200
    assert client.post(url, json=payload).status_code == 429
    assert outbox.await_count == 5


def test_delivery_failure_is_not_reported_as_success(outbox):
    outbox.side_effect = RuntimeError("private provider details")
    result = client.post(url, json=payload)
    assert result.status_code == 503
    assert "private provider details" not in result.text


@pytest.mark.asyncio
async def test_dev_logging_cannot_leak_feedback_or_look_like_delivery(capsys, caplog):
    sender = EmailSender()
    sender.settings = sender.settings.model_copy(update={
        "dev_magic_code_log": True, "ses_region": "", "ms_graph_sender": "", "smtp_host": "",
    })
    with pytest.raises(RuntimeError):
        await sender.send_feedback(category="other", message="private draft", reply_email=None)
    assert "private draft" not in capsys.readouterr().out + caplog.text
