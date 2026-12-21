# Copyright SUSE LLC
# SPDX-License-Identifier: GPL-2.0-or-later
"""Tests for tools/check-line-coverage."""

import json
import runpy
import sys
from importlib.machinery import SourceFileLoader
from importlib.util import module_from_spec, spec_from_loader
from pathlib import Path

import pytest

_TOOL_PATH = Path(__file__).resolve().parent.parent / "tools" / "check-line-coverage"
_LOADER = SourceFileLoader("check_line_coverage", str(_TOOL_PATH))
_SPEC = spec_from_loader(_LOADER.name, _LOADER)
assert _SPEC is not None
check_line_coverage = module_from_spec(_SPEC)
sys.modules["check_line_coverage"] = check_line_coverage
_LOADER.exec_module(check_line_coverage)


def _write_report(tmp_path: Path, coverage: dict[str, dict[str, int]]) -> Path:
    report = tmp_path / "codecov.json"
    report.write_text(json.dumps({"coverage": coverage}), encoding="utf-8")
    return report


def _write_source(tmp_path: Path, content: str) -> str:
    source = tmp_path / "source.py"
    source.write_text(content, encoding="utf-8")
    return str(source)


def test_no_arguments_prints_usage(capsys: pytest.CaptureFixture[str]) -> None:
    assert check_line_coverage.main([]) == 1
    captured = capsys.readouterr()
    assert captured.err == f"Usage: {sys.argv[0]} build/cover_db/codecov.json\n"
    assert not captured.out


def test_missing_input_file_errors(tmp_path: Path, capsys: pytest.CaptureFixture[str]) -> None:
    missing = tmp_path / "missing.json"
    assert check_line_coverage.main([str(missing)]) == 1
    assert capsys.readouterr().err == f"Input file {missing} does not exist\n"


def test_reports_uncovered_lines_with_github_annotation(
    tmp_path: Path, capsys: pytest.CaptureFixture[str], monkeypatch: pytest.MonkeyPatch
) -> None:
    source = _write_source(tmp_path, "line one\nline two\n")
    report = _write_report(tmp_path, {source: {"1": 1, "2": 0}})
    monkeypatch.setenv("GITHUB_ACTIONS", "true")
    assert check_line_coverage.main([str(report)]) == 1
    captured = capsys.readouterr()
    label = f"{source}:2"
    assert captured.out == (
        f"{label:<60} | line two\n"
        f"::warning file={source},line=2,title=Uncovered Line::line two\n"
        "::notice ::Found 1 uncovered lines.\n"
    )
    assert captured.err == "Checking for uncovered lines\n1 uncovered lines\n"


def test_all_covered_returns_success_without_github_actions(
    tmp_path: Path, capsys: pytest.CaptureFixture[str], monkeypatch: pytest.MonkeyPatch
) -> None:
    source = _write_source(tmp_path, "covered\n")
    report = _write_report(tmp_path, {source: {"1": 1}})
    monkeypatch.delenv("GITHUB_ACTIONS", raising=False)
    assert check_line_coverage.main([str(report)]) == 0
    captured = capsys.readouterr()
    assert not captured.out
    assert captured.err == "Checking for uncovered lines\nAll lines covered \\o/\n"


def test_warns_about_missing_source_files(
    tmp_path: Path, capsys: pytest.CaptureFixture[str], monkeypatch: pytest.MonkeyPatch
) -> None:
    missing = tmp_path / "missing.py"
    report = _write_report(tmp_path, {str(missing): {"1": 0}})
    monkeypatch.setenv("GITHUB_ACTIONS", "false")
    assert check_line_coverage.main([str(report)]) == 0
    captured = capsys.readouterr()
    assert not captured.out
    assert captured.err == (
        f"Checking for uncovered lines\nWarning: File '{missing}' not found.\nAll lines covered \\o/\n"
    )


def test_limit_stops_after_configured_lines(
    tmp_path: Path, capsys: pytest.CaptureFixture[str], monkeypatch: pytest.MonkeyPatch
) -> None:
    source = _write_source(tmp_path, "first\nsecond\nthird\n")
    report = _write_report(tmp_path, {source: {"1": 0, "2": 0, "3": 0}})
    monkeypatch.delenv("GITHUB_ACTIONS", raising=False)
    assert check_line_coverage.main([str(report), "1"]) == 1
    captured = capsys.readouterr()
    assert captured.out == f"{f'{source}:1':<60} | first\n"
    assert captured.err == (
        "Checking for uncovered lines\nReached limit of 1 printed lines. Stopping.\n1 uncovered lines\n"
    )


def test_line_beyond_file_prints_empty_content(
    tmp_path: Path, capsys: pytest.CaptureFixture[str], monkeypatch: pytest.MonkeyPatch
) -> None:
    source = _write_source(tmp_path, "only line\n")
    report = _write_report(tmp_path, {source: {"5": 0}})
    monkeypatch.delenv("GITHUB_ACTIONS", raising=False)
    assert check_line_coverage.main([str(report)]) == 1
    captured = capsys.readouterr()
    assert captured.out == f"{f'{source}:5':<60} | \n"
    assert captured.err == "Checking for uncovered lines\n1 uncovered lines\n"


def test_script_entrypoint_exits_with_status(
    capsys: pytest.CaptureFixture[str], monkeypatch: pytest.MonkeyPatch
) -> None:
    monkeypatch.setattr(sys, "argv", [str(_TOOL_PATH)])
    with pytest.raises(SystemExit) as error:
        runpy.run_path(str(_TOOL_PATH), run_name="__main__")
    assert error.value.code == 1
    assert "Usage:" in capsys.readouterr().err
