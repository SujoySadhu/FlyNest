lint:
	ruff check .
	ruff format --check .
test:
	pytest -q
run:
	uvicorn app.main:app --port 8002 --no-access-log
