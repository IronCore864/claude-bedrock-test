# Project notes for Claude

- Python 3.12, standard library only. Tests use pytest: `PYTHONPATH=src pytest -q`.
- Use type hints on all public functions.
- Represent money as integer cents, never as floats.
- Raise `ValueError` for invalid input. Never fail silently.
