#!/usr/bin/env bash
#
# One-time setup after the container is created. Runs as the container user,
# from the workspace folder. Everything here is idempotent — a rebuild reruns
# it against volumes that may already be populated.

set -euo pipefail

sudo /usr/local/bin/fix-mounts.sh

# Named volumes cover the node_modules paths, because a bind-mounted checkout may
# hold win32 binaries there (esbuild, rollup, better-sqlite3). This fills them
# with the Linux build. `npm ci` rather than
# `install`, so the container matches the lockfile the way CI does.
if [ -f package-lock.json ]; then
  npm ci
else
  npm install
fi

# The UI ships with a mocked transport so it can run without a backend. In here
# there is always a backend, and an agent debugging a UI that silently talks to
# nothing loses an hour to it.
if [ ! -f tools/downloader/web/.env.local ] && [ -f tools/downloader/web/.env.example ]; then
  cp tools/downloader/web/.env.example tools/downloader/web/.env.local
  echo "[post-create] tools/downloader/web/.env.local created — UI points at the real API"
fi

# A no-op when the image's browsers already match the installed Playwright,
# which is the intent of pinning PLAYWRIGHT_VERSION in the Dockerfile. When
# they have drifted, this is the download the firewall's cdn.playwright.dev
# entry exists for. Runs before postStartCommand installs the firewall anyway.
npx --yes playwright install chromium || echo "[post-create] playwright install skipped"

# A clone in a volume starts as `--depth 1`, and VS Code deepens it in the
# background without reporting a failure. History matters here: ticket and
# release work reads it. By now that fetch has normally finished and this only
# checks. /workspaces is itself a mount only for a clone, so a bind-mounted
# checkout that is shallow on purpose is left alone.
if mountpoint -q /workspaces; then
  if [ "$(git rev-parse --is-shallow-repository)" = "true" ]; then
    git config remote.origin.fetch '+refs/heads/*:refs/remotes/origin/*'
    GIT_TERMINAL_PROMPT=0 git fetch --unshallow --tags origin \
      || echo "[post-create] WARNING: history is still shallow — run: git fetch --unshallow --tags"
  fi
  # Again, for anything the background fetch wrote as root since the first call.
  sudo /usr/local/bin/fix-mounts.sh
fi

# Fails loudly here rather than three prompts into an agent session.
node --version
ffmpeg -version | head -n 1
echo "[post-create] ready"
