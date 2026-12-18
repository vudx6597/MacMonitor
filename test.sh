#!/bin/bash
# Unit tests (pure rules, parsing, export) then an integration check on a real child process.
set -eu
cd "$(dirname "$0")"
mkdir -p .build
clang Tools/Fixture.c -o .build/fixture
swift test
swift run -c release MonitorCheck
