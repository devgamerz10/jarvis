#!/bin/bash
# Runs the JarvisCore unit tests. Works on Linux and macOS. Run from the repo root.
set -euo pipefail
python3 -m unittest discover tests
cd JarvisCore
swift test
