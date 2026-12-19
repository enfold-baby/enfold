"""Private support messages from the app, including from signed-out devices."""

from fastapi import APIRouter, HTTPException, Request

from app.schemas import FeedbackCreate
from app.services.email import EmailSender
from app.services.rate_limit import client_ip, enforce_limits

router = APIRouter(prefix="/v1/feedback", tags=["feedback"])
email_sender = EmailSender()


@router.post("")
async def submit_feedback(payload: FeedbackCreate, request: Request) -> dict[str, str]:
    # No account, care records, or mailing-list subscription required.
    limit_message = "Please try again later."
    await enforce_limits([
        (f"feedback:ip:{client_ip(request)}", 5, 3600, limit_message),
        ("feedback:all", 100, 3600, limit_message),
    ])
    try:
        await email_sender.send_feedback(
            category=payload.category,
            message=payload.message,
            reply_email=payload.reply_email,
        )
    except Exception:
        raise HTTPException(status_code=503, detail="Feedback delivery unavailable.") from None
    return {"status": "sent"}
