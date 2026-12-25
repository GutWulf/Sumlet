#!/bin/bash
# Check the index as well as the working copy so partial staging is safe.
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"
source tools/env.sh
index=$(mktemp -d)
trap 'rm -rf -- "$index"' EXIT
git ls-files -z -- previews/ | git checkout-index --prefix="$index/" --stdin -z
shopt -s dotglob
swift tools/PreviewMetadata.swift "$index"/previews/* previews/*
