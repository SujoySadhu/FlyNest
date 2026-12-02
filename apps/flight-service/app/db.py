from sqlalchemy import create_engine
from sqlalchemy.engine import Engine, make_url


def database(url: str) -> Engine:
    return create_engine(
        make_url(url).set(drivername="postgresql+psycopg"),
        pool_size=5,
        max_overflow=5,
        pool_timeout=1,
        connect_args={"connect_timeout": 1, "options": "-c statement_timeout=5000"},
    )
