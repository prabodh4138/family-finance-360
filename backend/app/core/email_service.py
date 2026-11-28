"""Email delivery helpers for password reset OTP notifications."""
from __future__ import annotations

import logging
import smtplib
import ssl
from email.message import EmailMessage
import httpx
from app.core.config import settings

logger = logging.getLogger(__name__)


def _build_otp_bodies(full_name: str, otp_code: str, expire_minutes: int) -> tuple[str, str, str]:
    subject = f"{otp_code} is your Family Finance 360 verification code"
    display_name = full_name or "Family Member"

    text_body = (
        f"Hello {display_name},\n\n"
        f"We received a request to reset the password for your Family Finance 360 account.\n\n"
        f"Your 6-digit One-Time Password (OTP) is: {otp_code}\n\n"
        f"This code expires in {expire_minutes} minutes and can only be used once.\n\n"
        f"If you did not request this password reset, please ignore this email.\n\n"
        f"— Family Finance 360"
    )

    html_body = f"""
    <div style="font-family: 'Segoe UI', Arial, sans-serif; max-width: 520px; margin: 0 auto; padding: 24px; background: #f5f7f5; border-radius: 12px;">
      <div style="background: #ffffff; border: 1px solid #e7ede8; border-radius: 12px; padding: 28px;">
        <div style="font-size: 11px; font-weight: 700; letter-spacing: 1.4px; color: #236b49; text-transform: uppercase;">
          Family Finance 360
        </div>
        <h2 style="margin: 8px 0 12px; color: #183326; font-size: 20px;">Password Reset Verification Code</h2>
        <p style="color: #4b5e53; font-size: 14px; line-height: 1.6; margin: 0 0 18px;">
          Hello <strong>{display_name}</strong>,<br/>
          Use the 6-digit OTP below to verify your email address and reset your password.
        </p>
        <div style="background: #eaf4ee; border: 1px dashed #236b49; border-radius: 10px; padding: 16px; text-align: center; margin: 18px 0;">
          <span style="font-size: 32px; font-weight: 800; letter-spacing: 8px; color: #10251d;">{otp_code}</span>
        </div>
        <p style="color: #6b7d72; font-size: 12px; line-height: 1.5; margin: 0;">
          This code will expire in <strong>{expire_minutes} minutes</strong> and works for a single reset attempt.
          If you did not request this code, you can safely ignore this email.
        </p>
      </div>
    </div>
    """
    return subject, text_body, html_body


def send_otp_email(to_email: str, full_name: str, otp_code: str) -> tuple[bool, str, str | None]:
    """Send an OTP verification email via Resend or SMTP.

    Returns `(sent, delivery_mode, error_detail)` where `delivery_mode` is one of
    `"resend"`, `"smtp"`, or `"unconfigured"`.
    """
    subject, text_body, html_body = _build_otp_bodies(full_name, otp_code, settings.otp_expire_minutes)

    if settings.resend_api_key:
        sender = settings.resend_from or settings.smtp_from or "Family Finance 360 <onboarding@resend.dev>"
        try:
            resp = httpx.post(
                "https://api.resend.com/emails",
                headers={
                    "Authorization": f"Bearer {settings.resend_api_key.strip()}",
                    "Content-Type": "application/json",
                },
                json={
                    "from": sender,
                    "to": [to_email],
                    "subject": subject,
                    "text": text_body,
                    "html": html_body,
                },
                timeout=15.0,
            )
            if 200 <= resp.status_code < 300:
                return True, "resend", None
            logger.error("Resend email delivery failed (%s): %s", resp.status_code, resp.text)
            return False, "resend", f"Email provider error ({resp.status_code})"
        except Exception as exc:
            logger.exception("Resend email delivery exception: %s", exc)
            return False, "resend", str(exc)

    if settings.smtp_host and settings.smtp_user and settings.smtp_password:
        sender = (settings.smtp_from or settings.smtp_user).strip()
        msg = EmailMessage()
        msg["Subject"] = subject
        msg["From"] = f"{settings.app_name} <{sender}>" if "<" not in sender else sender
        msg["To"] = to_email
        msg.set_content(text_body)
        msg.add_alternative(html_body, subtype="html")

        try:
            context = ssl.create_default_context()
            if settings.smtp_use_ssl or settings.smtp_port == 465:
                with smtplib.SMTP_SSL(settings.smtp_host.strip(), settings.smtp_port, timeout=15, context=context) as server:
                    server.login(settings.smtp_user.strip(), settings.smtp_password.strip())
                    server.send_message(msg)
            else:
                with smtplib.SMTP(settings.smtp_host.strip(), settings.smtp_port, timeout=15) as server:
                    if settings.smtp_use_tls:
                        server.starttls(context=context)
                    server.login(settings.smtp_user.strip(), settings.smtp_password.strip())
                    server.send_message(msg)
            return True, "smtp", None
        except Exception as exc:
            logger.exception("SMTP email delivery failed: %s", exc)
            return False, "smtp", str(exc)

    return False, "unconfigured", "SMTP or Resend credentials are not configured."
