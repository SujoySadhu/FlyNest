import hmac
import threading
import time
from uuid import UUID, uuid4

import httpx
import jwt
from fastapi import Request

from .config import Config
from .problems import Problem


class Keys:
    def __init__(self, config: Config):
        self.config = config
        self.keys = {}
        self.updated = 0.0
        self.lock = threading.Lock()
        self.stop = threading.Event()

    def refresh(self, request_id: str | None = None) -> None:
        with self.lock:
            response = httpx.get(
                self.config.jwks,
                timeout=2,
                headers={"X-Request-ID": request_id or str(uuid4())},
            )
            response.raise_for_status()
            self.keys = {
                key.key_id: key.key
                for key in jwt.PyJWKSet.from_dict(response.json()).keys
            }
            self.updated = time.monotonic()

    def run(self) -> None:
        while not self.stop.is_set():
            try:
                self.refresh()
                delay = 600
            except (httpx.HTTPError, ValueError, jwt.PyJWTError):
                delay = 5
            self.stop.wait(delay)

    def claims(self, token: str, request_id: str) -> dict:
        try:
            header = jwt.get_unverified_header(token)
            if header.get("alg") != "RS256":
                raise ValueError()
            kid = header["kid"]
            if kid not in self.keys or time.monotonic() - self.updated >= 600:
                self.refresh(request_id)
            data = jwt.decode(
                token,
                self.keys[kid],
                algorithms=["RS256"],
                issuer=self.config.issuer,
                audience=self.config.audience,
                leeway=30,
                options={"require": ["sub", "role", "iss", "aud", "exp"]},
            )
            UUID(data["sub"])
            if data["role"] not in ("customer", "admin"):
                raise ValueError()
            return data
        except (ValueError, KeyError, TypeError, jwt.PyJWTError, httpx.HTTPError):
            raise Problem(
                401, "unauthorized", "A valid bearer token is required."
            ) from None


def admin(request: Request) -> None:
    scheme, _, token = request.headers.get("authorization", "").partition(" ")
    if scheme.lower() != "bearer":
        raise Problem(401, "unauthorized", "A valid bearer token is required.")
    if (
        request.app.state.keys.claims(token, request.state.request_id)["role"]
        != "admin"
    ):
        raise Problem(403, "forbidden", "Administrator access is required.")


def internal(request: Request) -> None:
    if not hmac.compare_digest(
        request.headers.get("x-internal-token", "").encode(),
        request.app.state.config.token.encode(),
    ):
        raise Problem(401, "unauthorized", "Invalid internal credentials.")
