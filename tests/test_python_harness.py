# Copyright SUSE LLC
# SPDX-License-Identifier: GPL-2.0-or-later
"""Tests for the Python test and lint harness configuration."""

import tomllib
from pathlib import Path

_ROOT = Path(__file__).resolve().parent.parent


def test_coverage_enforces_statement_and_branch_coverage() -> None:
    config = tomllib.loads((_ROOT / "pyproject.toml").read_text(encoding="utf-8"))
    assert config["tool"]["coverage"]["run"]["source"] == ["tools"]
    assert config["tool"]["coverage"]["run"]["branch"] is True
    assert config["tool"]["coverage"]["report"]["fail_under"] == 100


def test_python_make_targets_document_help_text() -> None:
    lines = (_ROOT / "Makefile").read_text(encoding="utf-8").splitlines()
    targets = (
        "test-python",
        "test-python-unit",
        "test-python-static-checks",
        "check-ruff",
        "check-types",
        "check-lock",
    )
    for target in targets:
        assert any(line.startswith(f"{target}:") and "## " in line for line in lines), target


def test_dependency_updates_are_configured_for_uv_and_mergify() -> None:
    dependabot = (_ROOT / ".github" / "dependabot.yml").read_text(encoding="utf-8")
    mergify = (_ROOT / ".mergify.yml").read_text(encoding="utf-8")
    assert "package-ecosystem: 'uv'" in dependabot
    assert "uv\\.lock" in mergify
    assert "pyproject\\.toml" in mergify
