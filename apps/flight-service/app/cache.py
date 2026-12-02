import json
from collections.abc import Callable
from redis import Redis, RedisError


def cached(cache: Redis | None, key: str, ttl: int, read: Callable) -> tuple[list, str]:
    if cache is None:
        return read(), "BYPASS"
    try:
        body = cache.get(key)
        if body is not None:
            return json.loads(body), "HIT"
    except (RedisError, ValueError):
        return read(), "BYPASS"
    items = read()
    try:
        cache.setex(key, ttl, json.dumps(items))
    except RedisError:
        return items, "BYPASS"
    return items, "MISS"
