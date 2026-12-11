.DEFAULT_GOAL := help

VENV ?= .venv
PYBIN ?= $(VENV)/bin
PYTHON_VERSION ?= 3.12
PIP3 ?= pip3

# Run a command inside the uv-managed .venv. `uv run` auto-discovers ./.venv, so
# recipes need no `activate` and CI needs no PATH/VIRTUAL_ENV export.
UVRUN ?= uv run --no-project

QUARTO_VERSION ?= 1.9.36

# The exact Shinylive web assets the site is built with, so its embedded apps run
# a known shiny. shinylive (py-shinylive) reads SHINYLIVE_ASSETS_VERSION; without
# it, shinylive uses the newest release in its series, checked at most daily, so
# a cached download could keep an older release. Bump the file with each assets
# release; CI caches are keyed on it.
SHINYLIVE_ASSETS_VERSION ?= $(shell cat shinylive-assets-version)
export SHINYLIVE_ASSETS_VERSION
QUARTO_PATH ?= ~/.local/share/qvm/versions/v${QUARTO_VERSION}/bin/quarto

# Any targets that depend on $(VENV) or $(PYBIN) will cause the venv to be
# created using uv (much faster than standard venv). To run a tool inside it,
# use `$(UVRUN) <cmd>` (e.g. `$(UVRUN) pytest ...`).
# check-uv is an order-only prerequisite: it runs (and errors on missing uv)
# only when .venv actually needs to be created, not on every build.
$(VENV): | check-uv
	uv venv --python $(PYTHON_VERSION)

$(PYBIN): $(VENV)


## Build assets and render site
.PHONY: all
all: quartodoc docs site

# Ensure shinylive web assets exist in the shinylive user cache dir.
# Downloading them is a side effect of `base-htmldeps` that the render cache
# in _extensions/quarto-ext/shinylive/shinylive.lua may skip; run it once,
# uncached, before rendering. No-op (~0.1 s) when assets are already present.
#
# Retried with backoff: on a cold cache this downloads the shinylive bundle from
# GitHub releases, and github.com intermittently throttles those downloads
# (HTTP 503 / dropped connections) when many CI jobs ask at once. shinylive uses
# urllib with no retry, so a single blip would otherwise fail the whole build.
.PHONY: shinylive-assets
shinylive-assets: $(PYBIN)
	@for attempt in 1 2 3 4 5; do \
		if $(UVRUN) shinylive extension base-htmldeps --sw-dir . > /dev/null; then \
			exit 0; \
		fi; \
		if [ "$$attempt" = 5 ]; then \
			echo "❌ shinylive asset download failed after 5 attempts" >&2; \
			exit 1; \
		fi; \
		delay=$$((attempt * 5)); \
		echo "⚠️  shinylive asset download failed (attempt $$attempt/5); retrying in $${delay}s" >&2; \
		sleep $$delay; \
	done

## Build website
.PHONY: site
site: $(PYBIN) install-quarto shinylive-assets
	$(UVRUN) ${QUARTO_PATH} render

## Serve the site with live preview (parallel build first if _build is missing; re-renders only edited pages)
.PHONY: serve
serve: $(PYBIN) install-quarto shinylive-assets
	@if [ ! -f _build/index.html ] || [ _quarto.yml -nt _build/index.html ]; then \
		echo "🔵 _build/ is missing or older than _quarto.yml — running parallel build first"; \
		$(MAKE) site-parallel; \
	fi
	$(UVRUN) ${QUARTO_PATH} preview --render none --port $${CONDUCTOR_PORT:-1414}

## Serve with a full serial initial render (use after _quarto.yml/theme/extension changes)
.PHONY: serve-serial
serve-serial: $(PYBIN) install-quarto shinylive-assets
	$(UVRUN) ${QUARTO_PATH} preview

SHARDS ?= 6

## Render the site in SHARDS local parallel jobs and merge into _build (faster than `site` on multi-core machines)
.PHONY: site-parallel
site-parallel: $(PYBIN) install-quarto
	QUARTO_PATH="$(QUARTO_PATH)" SHARDS="$(SHARDS)" scripts/local-parallel-render.sh

# Deliberately does NOT depend on $(PYBIN), and uses bare python3 rather than
# $(UVRUN): the checker is stdlib-only, and site.yml's `page-links` job runs this
# target in a job that has no uv/venv setup. Requiring the venv there would cost
# a uv install to run a stdlib script -- or, worse, invite CI to invoke the script
# directly and duplicate these flags. Keep it dependency-free so there is exactly
# one definition of how the check is run. (Verified on Python 3.9.)
#
# --anchors is on: scripts/api_anchors.py (via the post-render hook) restores the
# object anchors Quarto drops from the generated api/** pages, so fragments are
# now checkable site-wide rather than reporting ~1,460 dead api interlinks. If
# this starts failing on api/** after a submodule bump, suspect a promised anchor
# with no heading to attach to -- `python3 scripts/api_anchors.py --dir _build`
# reports how many it could not place.
## Check the rendered site in _build for broken internal links and anchors (run `make site-parallel` first)
.PHONY: test-site-links
test-site-links:
	python3 scripts/site_links.py --dir _build --anchors --allow scripts/site-links-allow.txt

# Tests scripts/site_links.py itself. pytest.ini scopes testpaths to components/,
# so this file is never collected by the test-components-* targets.
## Unit-test the internal-link checker
.PHONY: test-site-links-checker
test-site-links-checker: $(PYBIN)
	$(UVRUN) pytest scripts/test_site_links.py -n0

# Same deal for the anchor fixup that makes --anchors gateable.
## Unit-test the generated-api anchor fixup
.PHONY: test-api-anchors
test-api-anchors: $(PYBIN)
	$(UVRUN) pytest scripts/test_api_anchors.py -n0

# Renders a one-page project with q2 to check the vendored shinylive and
# interlinks filters. Needs the shinylive web assets.
.PHONY: test-quarto2-filters
test-quarto2-filters: $(PYBIN) shinylive-assets
	$(UVRUN) pytest scripts/test_quarto2_filters.py -n0

## Serve existing _build without full re-render (fast preview; run `make site` or `make site-parallel` first)
.PHONY: serve-fast
serve-fast: $(PYBIN) install-quarto
	$(UVRUN) ${QUARTO_PATH} preview --render none --port $${CONDUCTOR_PORT:-1414} --no-browser

## Best-effort seed of heavy gitignored caches (_build, shinylive render cache) from a donor checkout
.PHONY: seed-caches
seed-caches:
	@scripts/seed-caches.sh || true

# Fail early with install guidance if uv is not on PATH.
.PHONY: check-uv
check-uv:
	@command -v uv > /dev/null 2>&1 || { \
		echo "❌ uv is not installed. Install it, then re-run:"; \
		echo "   https://docs.astral.sh/uv/getting-started/installation/"; \
		exit 1; \
	}


.PHONY: install-quarto
install-quarto:
	# In CI environments, assume quarto is pre-installed
	@if [ "$(CI)" = "true" ]; then \
		echo "🔍 CI environment detected, checking for quarto..."; \
		if command -v quarto > /dev/null 2>&1; then \
			echo "✓ quarto is available"; \
		else \
			echo "❌ Error: quarto is not available in CI environment" >&2; \
			exit 1; \
		fi; \
	else \
		echo "🔵 Installing quarto"; \
		if ! command -v qvm > /dev/null 2>&1; then \
			if command -v brew > /dev/null 2>&1; then \
				echo "🔹 Installing qvm via Homebrew"; \
				brew install dpastoor/tap/qvm; \
			else \
				echo "❌ Error: qvm is not installed. Please visit https://github.com/dpastoor/qvm/releases/ to install it." >&2; \
				exit 1; \
			fi; \
		fi; \
		qvm install v${QUARTO_VERSION}; \
		echo "🔹 Updating .vscode/settings.json"; \
		awk -v path="${QUARTO_PATH}" '/"quarto.path":/ {gsub(/"quarto.path": ".*"/, "\"quarto.path\": \"" path "\"")} 1' .vscode/settings.json > .vscode/settings.json.tmp && mv .vscode/settings.json.tmp .vscode/settings.json; \
		echo "🔹 Updating .github/workflows/site.yml"; \
		awk -v ver="${QUARTO_VERSION}" '/QUARTO_VERSION:/ {gsub(/QUARTO_VERSION: .*/, "QUARTO_VERSION: " ver)} 1' .github/workflows/site.yml > .github/workflows/site.yml.tmp && mv .github/workflows/site.yml.tmp .github/workflows/site.yml; \
	fi

$(QUARTO_PATH): install-quarto

## Update git submodules to commits referenced in this repository
.PHONY: submodules
submodules:
	git submodule init
	git submodule update --depth=0

## Pull latest commits in git submodules
.PHONY: submodules-pull
submodules-pull:
	git submodule update --recursive --remote


_extensions/quarto-ext/shinylive: install-quarto
	${QUARTO_PATH} add --no-prompt quarto-ext/shinylive
	@# Order matters: the Quarto 2 patch is a diff against the cache-patched file,
	@# so it being applied means both are.
	@if git apply --reverse --check scripts/patches/shinylive-quarto2.patch > /dev/null 2>&1; then \
		echo "🔹 shinylive patches already applied; skipping."; \
	else \
		for patch in scripts/patches/shinylive-cache.patch scripts/patches/shinylive-quarto2.patch; do \
			echo "🔹 Applying $$patch"; \
			if ! git apply $$patch; then \
				echo "❌ $$patch no longer applies."; \
				echo "   Upstream quarto-ext/shinylive changed. Re-port it (see the header of"; \
				echo "   $$patch), or delete it if upstream now does the same."; \
				exit 1; \
			fi; \
		done; \
	fi
_extensions/shafayetShafee/line-highlight: install-quarto
	${QUARTO_PATH} add --no-prompt shafayetShafee/line-highlight
_extensions/machow/quartodoc: install-quarto
	${QUARTO_PATH} add --no-prompt machow/quartodoc

## Update Quarto extensions
.PHONY: quarto-extensions
quarto-extensions: _extensions/quarto-ext/shinylive _extensions/shafayetShafee/line-highlight _extensions/machow/quartodoc


# Install python build dependencies
.PHONY: deps
deps: $(PYBIN)
	@# Retried: building the `quarto2` wheel downloads q2 from a GitHub release
	@# (via urllib, no retries), which github.com throttles when many CI jobs ask
	@# at once. uv caches the built wheel, so this is a no-op after the first build.
	@for attempt in 1 2 3 4 5; do \
		if uv pip install -r requirements.txt; then \
			break; \
		fi; \
		if [ "$$attempt" = 5 ]; then \
			echo "❌ uv pip install failed after 5 attempts" >&2; \
			exit 1; \
		fi; \
		delay=$$((attempt * 5)); \
		echo "⚠️  uv pip install failed (attempt $$attempt/5); retrying in $${delay}s" >&2; \
		sleep $$delay; \
	done
	cd py-shiny && $(UVRUN) make ci-install-docs


QUARTODOC_STAMP ?= .quartodoc-stamp

## Build qmd files for Shiny API docs (skips the body when inputs are unchanged)
.PHONY: quartodoc
quartodoc: $(PYBIN) deps install-quarto
	@key="$$(scripts/quartodoc-stamp.sh)"; \
	if [ -f $(QUARTODOC_STAMP) ] && [ "$$(cat $(QUARTODOC_STAMP))" = "$$key" ]; then \
		echo "quartodoc up to date"; \
	else \
		set -e; \
		cd py-shiny/docs && $(UVRUN) make quartodoc; \
		cd $(CURDIR); \
		echo "🔹 Copying generated api/ files (checksum mode: identical files keep their mtimes)"; \
		rsync -ac --exclude="index.qmd" py-shiny/docs/api/ ./api; \
		cp -R py-shiny/docs/_inv py-shiny/docs/objects.json ./; \
		cp py-shiny/docs/api/express/index.qmd ./api/express/_api_index.qmd; \
		cp py-shiny/docs/api/core/index.qmd ./api/core/_api_index.qmd; \
		cp py-shiny/docs/api/testing/index.qmd ./api/testing/_api_index.qmd; \
		echo "$$key" > $(QUARTODOC_STAMP); \
	fi


## Auto generate links and function signatures
.PHONY: docs
docs: docs-update-shinylive-links docs-update-relevant-functions

## Record gallery previews (preview.gif + thumbnail.png); limit with NAMES="slider cards"
.PHONY: docs-gallery-previews
docs-gallery-previews: $(PYBIN) deps
	$(UVRUN) python scripts/record-component-previews.py $(NAMES)

## Write gallery-debug.html (every thumbnail beside its GIF) and open it
.PHONY: gallery-debug
gallery-debug: $(PYBIN)
	$(UVRUN) python scripts/gallery-debug-page.py
	open gallery-debug.html 2>/dev/null || xdg-open gallery-debug.html

## Update shinylive links
.PHONY: docs-update-shinylive-links
docs-update-shinylive-links: $(PYBIN) deps
	$(UVRUN) python components/update-shinylive-links.py $(FILES)

RELEVANT_FUNCTIONS_STRICT ?=

# The build/setup chain "falls forward": an unresolvable (rotted/renamed) title
# is warned about and left as-authored so it never aborts a local build or
# `make ai-setup`. CI sets RELEVANT_FUNCTIONS_STRICT=1 so the same rot fails the
# check -- the correct fields are still required before merge.
#
# Only the `##` line immediately above the target reaches `make help`; a
# multi-line `##` block silently drops the target from the listing.
## Regenerate relevant-functions href/signature from the API pages
.PHONY: docs-update-relevant-functions
docs-update-relevant-functions: $(PYBIN) deps quartodoc
	$(UVRUN) python components/update-relevant-functions.py \
		$(if $(RELEVANT_FUNCTIONS_STRICT),--strict,--no-strict) $(FILES)

# Install the Playwright browser used by the test-apps-* targets (idempotent; ~no-op once
# present). Skipped when a remote Playwright server is configured
# (PW_TEST_CONNECT_WS_ENDPOINT set, e.g. by CI's setup-playwright-remote action).
.PHONY: install-playwright
install-playwright: $(PYBIN) deps
	@if [ -n "$$PW_TEST_CONNECT_WS_ENDPOINT" ]; then \
		echo "Remote Playwright configured; skipping local browser install."; \
	else \
		$(UVRUN) playwright install chromium; \
	fi

# ---- browser tests: one target per test file, `install-playwright` required ----

## Smoke-test every components/**/app*.py (does every example app boot?)
.PHONY: test-components-smoke
test-components-smoke: $(PYBIN) deps install-playwright
	$(UVRUN) pytest components/test_examples_smoke.py $(PYTEST_ARGS)

## Run the per-component interaction tests (does each example app behave?)
.PHONY: test-components-examples
test-components-examples: $(PYBIN) deps install-playwright
	$(UVRUN) pytest components/*/*/test_*.py $(PYTEST_ARGS)

# ---- non-browser tests -------------------------------------------------------
#
# These still need `deps`: components/conftest.py imports playwright and
# shiny.pytest at module scope, so collecting anything under components/ requires
# the full install. They do not need the browser binary, hence no
# `install-playwright` -- the `page` fixture is never requested.

## Check every component page ships a runnable example app
.PHONY: test-components-pages
test-components-pages: $(PYBIN) deps
	$(UVRUN) pytest components/test_component_pages.py $(PYTEST_ARGS)

## Check every public shiny.ui / shiny.express.ui export has a doc page
.PHONY: test-components-exist
test-components-exist: $(PYBIN) deps
	$(UVRUN) pytest components/test_ui_api_has_page.py $(PYTEST_ARGS)

## Unit-test the relevant-functions generator helpers
.PHONY: test-components-relevant-functions
test-components-relevant-functions: $(PYBIN) deps
	$(UVRUN) pytest components/test_relevant_functions.py $(PYTEST_ARGS)

## Unit-test the components/conftest.py helpers
.PHONY: test-components-conftest
test-components-conftest: $(PYBIN) deps
	$(UVRUN) pytest components/test_conftest.py $(PYTEST_ARGS)

## Remove Quarto website build files
.PHONY: clean
clean:
	rm -rf _build
	rm -rf .quarto/shinylive-cache
	rm -rf components/static
	cd py-shiny/docs && make clean

.PHONY: clean-extensions
clean-extensions:
	rm -rf _extensions

.PHONY: clean-venv
clean-venv:
	rm -rf $(VENV)

## Remove all build files (Quarto website, quarto extensions, venv)
.PHONY: distclean
distclean: clean clean-extensions clean-venv

SHINYLIVE_ARTIFACT_DIR ?= _shinylive-pr-build
SHINYLIVE_BRANCH ?= main

## This is essential the first time you want to use the dev shinylive build, but is not
## necessary after, as shinylive will use the lastest cached artifact
## By default searches main branch. Supply SHINYLIVE_BRANCH to test a specific branch.
## Usage: make use-dev-shinylive [SHINYLIVE_BRANCH=feature-branch]
## Download and install dev shinylive artifact from py-shiny CI/CD (requires gh and jq)
.PHONY: use-dev-shinylive
use-dev-shinylive: $(PYBIN) deps
	@command -v gh jq > /dev/null || (echo "❌ Install: brew install gh jq && gh auth login" && exit 1)
	@gh auth status > /dev/null 2>&1 || (echo "❌ Authenticate: gh auth login" && exit 1)
	@echo "🔵 Finding shinylive-build artifact in py-shiny workflows on branch: $(SHINYLIVE_BRANCH)..."; \
	RUN_IDS=$$(gh run list --repo posit-dev/py-shiny --workflow build-docs.yaml --branch $(SHINYLIVE_BRANCH) --limit 20 --json databaseId --jq '.[].databaseId'); \
	FOUND=false; \
	for RUN_ID in $$RUN_IDS; do \
		if gh api repos/posit-dev/py-shiny/actions/runs/$$RUN_ID/artifacts --jq '.artifacts[].name' 2>/dev/null | grep -q '^shinylive-build$$'; then \
			echo "🔹 Found artifact in run $$RUN_ID"; \
			rm -rf $(SHINYLIVE_ARTIFACT_DIR) && \
			$(UVRUN) python -c "import appdirs, shutil; shutil.rmtree(appdirs.user_cache_dir('shinylive'), ignore_errors=True)" && \
			rm -rf .quarto/shinylive-cache && \
			gh run download --repo posit-dev/py-shiny --name shinylive-build --dir $(SHINYLIVE_ARTIFACT_DIR) $$RUN_ID && \
			$(UVRUN) shinylive assets install-from-local "$(SHINYLIVE_ARTIFACT_DIR)" && \
			echo "✓ Shinylive artifact installed from branch $(SHINYLIVE_BRANCH)" && \
			FOUND=true && \
			break; \
		fi; \
	done; \
	if [ "$$FOUND" != "true" ]; then \
		echo "❌ No shinylive-build artifact found in recent py-shiny builds on branch $(SHINYLIVE_BRANCH)"; \
		exit 1; \
	fi


## Clean shinylive artifact download
.PHONY: clean-dev-shinylive
clean-dev-shinylive:
	rm -rf $(SHINYLIVE_ARTIFACT_DIR)


# ---------------------------------------------------------------------------
# Site quality checks (require Node.js + AWS credentials for Bedrock)
# ---------------------------------------------------------------------------

COMPARE_OLD_URL ?= https://shiny.posit.co/py
COMPARE_NEW_URL ?= http://localhost:1414
AWS_PROFILE ?= claude

## Compare two builds for regressions using Claude vision (run before merging major changes)
.PHONY: compare-versions
compare-versions:
	cd tests && npm install --silent
	cd tests && AWS_PROFILE=$(AWS_PROFILE) npm run compare -- --old $(COMPARE_OLD_URL) --new $(COMPARE_NEW_URL) $(if $(FILTER),--filter $(FILTER),) $(if $(EXCLUDE),--exclude $(EXCLUDE),)



# ----------------------------------------------------------------------------
# Setup
# ----------------------------------------------------------------------------

## Initialize a fresh worktree/workspace: submodules, seeded caches, deps, generated docs
.PHONY: ai-setup
ai-setup:
	$(MAKE) submodules
	$(MAKE) seed-caches
	$(MAKE) deps
	$(MAKE) quartodoc
	$(MAKE) docs



define PRINT_HELP_PYSCRIPT
import re, sys

prev_line_help = None
for line in sys.stdin:
	if line.strip().startswith(".PHONY"):
		continue
	if prev_line_help is None:
		match = re.match(r"^## (.*)", line)
		if match:
			prev_line_help = match.groups()[0]
		else:
			prev_line_help = None
	else:
		match = re.match(r'^([a-zA-Z_-]+)', line)
		if match:
			target = match.groups()[0]
			print("%-22s %s" % (target, prev_line_help))

		target = None
		prev_line_help = None

endef
export PRINT_HELP_PYSCRIPT

.PHONY: help
help:
	@python3 -c "$$PRINT_HELP_PYSCRIPT" < $(MAKEFILE_LIST)
