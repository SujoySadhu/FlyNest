import os
from dataclasses import dataclass


@dataclass(frozen=True)
class Config:
    database: str
    token: str
    jwks: str
    redis: str
    issuer: str
    audience: str
    cutoff: int
    ttl: int

    @classmethod
    def load(cls) -> "Config":
        return cls(
            os.environ["DATABASE_URL"],
            os.environ["INTERNAL_API_TOKEN"],
            os.environ["AUTH_JWKS_URL"],
            os.getenv("REDIS_URL", ""),
            os.getenv("JWT_ISSUER", "flynest-auth"),
            os.getenv("JWT_AUDIENCE", "flynest-api"),
            int(os.getenv("MIN_HOURS_BEFORE_DEPARTURE", "2")),
            int(os.getenv("SEARCH_CACHE_TTL_SECONDS", "30")),
        )
