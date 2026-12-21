# PROVE: Test application for Perl tests
PROVE ?= tools/prove_wrapper
PROVE_JOBS ?= $(shell nproc 2>/dev/null || echo 1)
PROVE_JOBS_ARGS ?= -j$(PROVE_JOBS)

SH_FILES ?= $(shell file --mime-type $$(git ls-files) test/*.t | sed -n 's/^\(.*\):.*text\/x-shellscript.*$$/\1/p')
SH_SHELLCHECK_FILES ?= $(shell file --mime-type * | sed -n 's/^\(.*\):.*text\/x-shellscript.*$$/\1/p')

PYTHON_FILES ?= $(shell (git ls-files --cached --others --exclude-standard | xargs file --mime-type 2>/dev/null | grep -E 'text/x-script\.python|text/x-python' | cut -d: -f1; git ls-files --cached --others --exclude-standard '*.py') | sort -u)
SOURCE_FILES ?= $(PYTHON_FILES)
ISOLATE ?= 1

ifeq ($(ISOLATE),1)
UNSHARE := unshare -r -n
else
UNSHARE :=
endif

UV_AVAILABLE := $(shell uv --version >/dev/null 2>&1 && echo 1)
ifeq ($(UV_AVAILABLE),1)
PYTHON_RUN ?= uv run --locked
else
PYTHON_RUN ?=
endif

PYTEST_XDIST := $(shell $(PYTHON_RUN) python3 -c "import xdist" 2>/dev/null && echo "-n auto" || echo "")

all: help

.PHONY: help
help: ## Display this help
	@grep -E '^[a-zA-Z_-]+:.*?## .*$$' $(MAKEFILE_LIST) | sort | awk 'BEGIN {FS = ":.*?## "}; {printf "\033[36m%-30s\033[0m %s\n", $$1, $$2}'

.PHONY: update-deps
update-deps: ## Update dependencies
	tools/update-deps --cpanfile cpanfile

.PHONY: setup-hooks
setup-hooks: ## Install pre-commit git hooks
	pre-commit install --install-hooks -t commit-msg -t pre-commit

shfmt: ## Format shell scripts via shfmt
	shfmt -w ${SH_FILES}

test-shellcheck: ## Run shfmt and shellcheck tests
	@which shfmt >/dev/null 2>&1 || echo "Command 'shfmt' not found, can not execute shell script formating checks"
	shfmt -d ${SH_FILES}
	@which shellcheck >/dev/null 2>&1 || echo "Command 'shellcheck' not found, can not execute shell script checks"
	if [ -n "${SH_SHELLCHECK_FILES}" ]; then shellcheck -x ${SH_SHELLCHECK_FILES}; fi

.PHONY: test-checkstyle
test-checkstyle: test-tidy test-yaml test-gitlint test-shellcheck test-python-static-checks ## Run checkstyle checks

.PHONY: test
test: test-checkstyle test-author test-t test-python-unit ## Run all tests

.PHONY: test-python-unit
test-python-unit: ## Run Python unit tests with statement and branch coverage
	$(UNSHARE) $(PYTHON_RUN) python3 -m pytest $(PYTEST_XDIST) --cov --cov-report=xml --cov-report=term-missing

.PHONY: test-python-unit-no-coverage
test-python-unit-no-coverage: ## Run Python unit tests without coverage
	$(UNSHARE) $(PYTHON_RUN) python3 -m pytest $(PYTEST_XDIST)

.PHONY: check-ruff
check-ruff: ## Run ruff linting and formatting checks on Python files
	$(PYTHON_RUN) ruff check $(PYTHON_FILES)
	$(PYTHON_RUN) ruff format --check $(PYTHON_FILES)

.PHONY: check-conventions
check-conventions: ## Check Python tests for banned patch decorators
	@if git grep -nE '^[[:space:]]*@(unittest\.mock\.|mock\.)?patch' -- tests $(PYTHON_FILES); then \
		echo "Error: @patch decorator detected. Avoid to prevent argument ordering bugs."; \
		echo "   Fix: Use the 'mocker' fixture (pytest-mock) or a 'with patch():' context manager."; \
		exit 1; \
	fi

.PHONY: check-code-health
check-code-health: ## Find dead Python code
	@echo "Checking Python code health…"
	$(PYTHON_RUN) vulture $(PYTHON_FILES) --min-confidence 80

.PHONY: check-types
check-types: ## Run ty type checker on Python files
	$(PYTHON_RUN) ty check $(PYTHON_FILES)

.PHONY: check-lock
check-lock: ## Verify uv.lock is in sync with pyproject.toml
	uv lock --check

.PHONY: check-tool-versions
check-tool-versions: ## Warn if ty on PATH differs from the locked version
	@locked=$$(uv export --locked --only-dev --no-hashes 2>/dev/null | sed -n 's/^ty==//p'); \
	local=$$(ty --version 2>/dev/null | awk '{print $$2}'); \
	if [ -n "$$locked" ] && [ "$$locked" != "$$local" ]; then \
		echo "Warning: ty $$local on PATH but uv.lock pins ty $$locked; results may differ from CI"; \
	fi

.PHONY: test-python-static-checks
test-python-static-checks: check-ruff check-conventions check-types check-lock check-tool-versions check-code-health ## Run Python static checks

.PHONY: test-python
test-python: test-python-static-checks test-python-unit ## Run Python static checks and unit tests

.PHONY: test-tidy
test-tidy: ## Run tidyall checks
	tools/tidyall --all --check-only

.PHONY: test-yaml
test-yaml: ## Run yamllint checks
	yamllint --strict ./

.PHONY: test-gitlint
test-gitlint: ## Run gitlint checks
	@which gitlint >/dev/null 2>&1 || (echo "Command 'gitlint' not found, can not execute commit message checks. Install with 'python3-gitlint' (openSUSE) or 'pip install gitlint-core'" && false)
	@BASES=$$(for i in upstream/master upstream/main origin/master origin/main master main; do git rev-parse --verify $$i 2>/dev/null; done ||:); \
	BASE=$$(git merge-base --independent $$BASES | head -n 1); \
	gitlint --commits "$$BASE..HEAD" \
		-c general.ignore-fixup-commits=false \
		-c general.ignore-squash-commits=false \
		-c general.ignore-fixup-amend-commits=false

.PHONY: test-author
test-author: ## Run author tests
	"${PROVE}" $(PROVE_JOBS_ARGS) -l -r xt/

.PHONY: test-t
test-t: ## Run unit tests
	"${PROVE}" $(PROVE_JOBS_ARGS) -l -r t/
