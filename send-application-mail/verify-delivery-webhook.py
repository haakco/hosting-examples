"""Verify a Hosting delivery webhook using the exact bytes from the request."""

import argparse
import base64
import hashlib
import hmac
import os
import sys
import time


def verify(secret: str, event_id: str, timestamp: str, signature: str, body: bytes) -> bool:
    """Check the signature and allow five minutes of clock skew."""
    if not secret or not timestamp.isascii() or not timestamp.isdecimal() or len(timestamp) > 12:
        return False
    if not signature.isascii() or abs(time.time() - int(timestamp)) > 300:
        return False

    signed = f"{event_id}.{timestamp}.".encode() + body
    digest = hmac.new(secret.encode(), signed, hashlib.sha256).digest()
    expected = b"v1," + base64.b64encode(digest)
    return hmac.compare_digest(signature.encode(), expected)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("event_id", help="Webhook-Id header")
    parser.add_argument("timestamp", help="Webhook-Timestamp header")
    parser.add_argument("signature", help="Webhook-Signature header")
    args = parser.parse_args()
    secret = os.environ.get("HOSTING_WEBHOOK_SIGNING_SECRET", "")
    body = sys.stdin.buffer.read(64 * 1024 + 1)
    if len(body) > 64 * 1024 or not verify(secret, args.event_id, args.timestamp, args.signature, body):
        print("Webhook verification failed.", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
