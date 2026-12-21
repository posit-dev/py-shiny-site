"""Check that the vendored shinylive and interlinks filters work under Quarto 2.

Renders a one-page project with `q2` (from the `quarto2` package) that uses both
filters, then checks the HTML. Needs the shinylive web assets, which
`make shinylive-assets` downloads.

Run with `make test-quarto2-filters`.
"""

from __future__ import annotations

import json
import re
import shutil
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parent.parent

QUARTO_YML = """\
project:
  type: website
  output-dir: _site
filters:
  - shinylive
  - interlinks
engines:
  - jupyter:
      claims: [python]
"""

# A page one folder down, so that relative paths to the site root are tested.
PAGE_QMD = """\
---
title: Test
---

See [](`shiny.ui.input_text`).

```{shinylive-python}
#| standalone: true
from shiny.express import ui

ui.input_text("x", "X")
```
"""

INVENTORY = {
    "project": "shiny",
    "version": "1",
    "count": 1,
    "items": [
        {
            "name": "shiny.ui.input_text",
            "domain": "py",
            "role": "function",
            "priority": "1",
            "uri": "api/ui.input_text.html#shiny.ui.input_text",
            "dispname": "-",
        }
    ],
}


@pytest.fixture(scope="module")
def rendered(tmp_path_factory: pytest.TempPathFactory) -> tuple[Path, str]:
    q2 = shutil.which("q2")
    assert q2 is not None, "q2 not found; run `make deps` (it comes from `quarto2`)"

    proj = tmp_path_factory.mktemp("q2-project")
    shutil.copytree(ROOT / "_extensions", proj / "_extensions")
    (proj / "_quarto.yml").write_text(QUARTO_YML)
    (proj / "objects.json").write_text(json.dumps(INVENTORY))
    (proj / "sub").mkdir()
    (proj / "sub" / "page.qmd").write_text(PAGE_QMD)

    result = subprocess.run(
        [q2, "render"], cwd=proj, capture_output=True, text=True, timeout=300
    )
    output = result.stdout + result.stderr
    assert result.returncode == 0, output
    assert "Rendered 1 of 1 files" in output, output
    return proj / "_site", (proj / "_site" / "sub" / "page.html").read_text()


def test_interlink_resolves_to_inventory_uri(rendered: tuple[Path, str]) -> None:
    _, html = rendered
    assert 'href="../api/ui.input_text.html#shiny.ui.input_text"' in html


def test_shinylive_block_becomes_app(rendered: tuple[Path, str]) -> None:
    _, html = rendered
    # The filter turns the block into the class that shinylive's JS looks for.
    assert re.search(r'<pre class="shinylive-python[ "]', html)
    assert "{shinylive-python}" not in html
    assert '<meta name="shinylive:serviceworker_dir" content="..">' in html


def test_shinylive_scripts_are_modules_that_exist(rendered: tuple[Path, str]) -> None:
    site, html = rendered
    scripts = re.findall(r'<script src="([^"]*shinylive[^"]*\.js)"([^>]*)>', html)
    names = {Path(src).name for src, _ in scripts}
    assert {"load-shinylive-sw.js", "run-python-blocks.js"} <= names, scripts
    for src, attribs in scripts:
        assert 'type="module"' in attribs, src
        assert (site / "sub" / src).resolve().is_file(), src


def test_service_worker_is_at_site_root(rendered: tuple[Path, str]) -> None:
    site, _ = rendered
    assert (site / "shinylive-sw.js").is_file()
