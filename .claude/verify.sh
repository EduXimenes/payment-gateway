#!/usr/bin/env bash
# Fast project verification. Run by the devflow Stop hook whenever Claude edits
# files, and by you at any time. Keep it under ~2 minutes: slow tests
# (integration, e2e, mutation) belong in CI.
set -euo pipefail
cd "$(dirname "$0")/.."

step() { printf '\n==> %s\n' "$1"; }

step "build"
dotnet build --nologo -warnaserror

step "unit tests"
dotnet test --nologo --no-build --filter "Category!=Integration"

step "format / lint"
dotnet format --verify-no-changes --no-restore

printf '\nverify: OK\n'
