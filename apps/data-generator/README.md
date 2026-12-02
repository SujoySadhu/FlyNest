# Traffic generator

Set the public API URL, account count, demonstration password, action rate and optional seed as in `.env.example`. Install with `pip install -r requirements.txt -r requirements-dev.txt`; run `ruff check .` and `python generator.py`. The generator only calls the configured public API. A zero action rate pauses traffic. The Compose generator profile enables it explicitly.
