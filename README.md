This repository contains the sources for the [Shiny for Python](https://shiny.posit.co/py/) web site.

## Quick start for contributors

```bash
git clone https://github.com/posit-dev/py-shiny-site.git
cd py-shiny-site
make ai-setup   # submodules, Python deps, generated API docs, component previews
make serve      # live preview at http://localhost:1414
```

`make ai-setup` is a one-command initialization for any fresh checkout or git
worktree. It also seeds heavy gitignored artifacts (`_build/`, render caches)
from a sibling checkout when one exists — on a machine that already has a
built copy of the site, a new worktree is ready in seconds. Prerequisites it
doesn't install for you:

- [**uv**](https://docs.astral.sh/uv/getting-started/installation/) — the
  Python package/venv manager. `make` runs every Python tool through it; if uv
  isn't on your `PATH`, `make` stops immediately with the install link above.
- `git`.

The Python venv is created by `make` on demand. Quarto 2 (`q2`) comes from the
`quarto2` package in `requirements.txt`, so `make deps` installs it.

Running `make` by itself lists all targets.

## Everyday development

| Command | What it does |
|---|---|
| `make serve` | Render the whole site with Quarto 2 (`q2`, about 30 s), serve it, and re-render the pages you edit. |
| `make site` | Full site build into `_build/` (about 30 s). |
| `make serve-fast` | Serve the existing `_build/` as is, without rendering. |
| `make quartodoc` | Regenerate API reference qmds from the py-shiny submodule. Skips itself when nothing relevant changed (submodule commit, `_renderer.py`, quartodoc configs, `requirements.txt`). |
| `make docs` | Rebuild component static previews and Shinylive links. |
| `make clean` | Remove build outputs and render caches. |

### Notes on the build

- The vendored shinylive Quarto extension is patched to memoize its subprocess
  calls in `.quarto/shinylive-cache/` (see the note in `CLAUDE.md` and
  `scripts/patches/shinylive-cache.patch`). **If you edit
  `_extensions/quarto-ext/shinylive/shinylive.lua`, regenerate the patch file**
  so `make quarto-extensions` can re-apply it after extension upgrades.

## Working in the virtualenv

`make` runs everything through `uv` inside a uv-managed virtualenv at `.venv/`.
To run commands in it yourself, prefix them with `uv run` — it auto-discovers
`.venv`, so there's nothing to activate:

```bash
uv run python -c "import shiny; print(shiny.__version__)"
uv run pytest components/layout/accordion/test_accordion.py
```

## Testing example apps

Every example app under `components/` is exercised by Playwright tests
(reusing py-shiny's public testing API — no custom runner):

```bash
make test-components-smoke     # does every app-*.py boot?
make test-components-examples  # do the per-component example apps behave?

# non-browser checks, one target per test file
make test-components-pages              # every page ships a runnable app
make test-components-exist              # every public ui export has a doc page
make test-components-relevant-functions # relevant-functions generator helpers
make test-components-conftest           # conftest.py helpers
make test-site-links-checker            # the internal-link checker
```

`pytest.ini` defaults to the chromium browser and xdist (`-n auto`); narrow a
run with `PYTEST_ARGS`, e.g. `make test-components-smoke PYTEST_ARGS='-k "layout/accordion"'`.
See the `testing-example-apps` skill for how to add tests for a component.

## Pulling changes

```bash
git pull
make submodules   # sync py-shiny submodule to the referenced commit
make all          # quartodoc + components + site
```

If something looks stale, `make clean` (or `make distclean` to also remove
extensions and the venv) and rebuild.

Note: submodules check out a specific commit in detached-HEAD mode. If you
develop inside `py-shiny/`, check out a branch there and keep it in sync with
the commit this repo references.

## Updating Quarto extensions

Extensions are checked into `_extensions/` so no install step is needed. To
update them:

```bash
make clean-extensions quarto-extensions
```

then commit the result. This re-downloads the extensions and re-applies the
local shinylive cache patch — it fails loudly if upstream changed in a way
that breaks the patch (see `scripts/patches/shinylive-cache.patch` for how to
re-port or retire it).

## CI and deployment

- Every push to a PR builds the site on GitHub Actions: one job renders the
  whole site with `q2`, then a deploy job publishes a preview to Netlify
  (`pr-<N>--pyshiny.netlify.app`). Superseded runs are cancelled automatically.
- Commits to `main` deploy to production the same way.
- Two more workflows run on every PR, each covering one concern and reporting
  one required check:
  - **`test-apps`** — everything that boots an app in a browser: the
    per-component interaction tests and the smoke sweep, both sharded 6 ways
    (`make test-components-examples` / `make test-components-smoke`). They use a cached Docker Playwright
    browser, so no per-job browser download. Check: `done-test-apps / verify`.
  - **`test-docs`** — browserless checks over doc content: the component
    Shinylive links and `relevant-functions` fields are regenerated and the job
    fails if the committed values are out of date, plus unit tests for the
    the helper scripts in `scripts/`. So after editing any `app-*.py`, run
    `make docs-update-shinylive-links` (optionally scoped with `FILES="..."`)
    and commit the updated `index.qmd`. Check: `done-test-docs / verify`.
- Broken internal links are checked in the site workflow rather than
  `test-docs`, since the checker needs the rendered site that workflow's
  `combine` job produces (`make test-site-links` locally).
- Each workflow exposes exactly one required check, a `done-*` aggregator that
  calls the reusable `.github/workflows/_done.yml` and fails if any job it
  covers did not succeed. Jobs can be added or re-sharded inside a workflow
  without touching branch protection.
- Other shared workflow setup lives in local composite actions under
  `.github/internal/` (`setup-uv`, `setup-py-shiny-site`,
  `setup-playwright-remote`).

## Site quality checks

`make compare-versions` runs a viewport comparison between production and a
local build (Playwright + vision model). Run it before merging changes that
could affect rendered output site-wide. See `CLAUDE.md` for details and
filtering options.
