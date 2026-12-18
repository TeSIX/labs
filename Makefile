SHELL := /bin/bash

.PHONY: check test

check:
	@set -e; for f in install.sh lib/*.sh labs/*.sh; do bash -n "$$f"; done
	@python3 -m py_compile labs/lab08.py labs/lab11.py

test:
	@python3 -m unittest discover -s tests -v
