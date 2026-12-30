#!/bin/sh
# Hosting runs this after `composer install`. Node.js and npm are in its build image.
set -eu
npm ci
npm run build
rm -rf node_modules # Everything left in the repository ships with the release.
