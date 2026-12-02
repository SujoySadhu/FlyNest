class Problem(Exception):
    def __init__(self, status: int, kind: str, detail: str, errors: list | None = None):
        self.status, self.kind, self.detail, self.errors = status, kind, detail, errors


def invalid(field: str, detail: str) -> Problem:
    return Problem(
        400,
        "validation-error",
        "The request contains invalid fields.",
        [{"field": field, "message": detail}],
    )
