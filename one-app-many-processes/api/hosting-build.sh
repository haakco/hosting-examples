#!/bin/sh
# Hosting runs this in `api/`, with the whole repository beside it.
set -eu
npm --prefix ../frontend ci
npm --prefix ../frontend run build
rm -rf public
cp -R ../frontend/dist public
rm -rf ../frontend/node_modules # Everything left in the repository ships with the release.
