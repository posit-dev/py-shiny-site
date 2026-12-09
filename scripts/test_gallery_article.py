"""Check the HTML that templates/_partials/gallery-article.lua adds to a page.

Renders a one-page project with `q2` (from the `quarto2` package). The filter
works the same in Quarto 1; q2 is used because it renders in about a second.

Run with `make test-gallery-article`.
"""

from __future__ import annotations

import re
import shutil
import subprocess
from pathlib import Path


ROOT = Path(__file__).resolve().parent.parent
FILTER = ROOT / "templates" / "_partials" / "gallery-article.lua"

QUARTO_YML = """\
project:
  type: website
  output-dir: _site
"""

METADATA_YML = """\
filters:
  - ../_partials/gallery-article.lua
"""

PAGE_FULL = """\
---
title: "Data & AI dashboard"
appurl: https://example.com/app/?a=1&b=2
sourceurl: https://github.com/example/code
app-height: 600px
quarto-column-size: column-page
---

Body text.
"""

PAGE_NO_APP = """\
---
title: No app
---

Body text.
"""


def render(tmp_path: Path, page: str) -> str:
    q2 = shutil.which("q2")
    assert q2 is not None, "q2 not found; run `make deps` (it comes from `quarto2`)"
    (tmp_path / "_quarto.yml").write_text(QUARTO_YML)
    (tmp_path / "templates" / "_partials").mkdir(parents=True)
    shutil.copy(FILTER, tmp_path / "templates" / "_partials" / FILTER.name)
    (tmp_path / "templates" / "one").mkdir()
    (tmp_path / "templates" / "one" / "_metadata.yml").write_text(METADATA_YML)
    (tmp_path / "templates" / "one" / "index.qmd").write_text(page)
    result = subprocess.run(
        [q2, "render"], cwd=tmp_path, capture_output=True, text=True, timeout=120
    )
    assert result.returncode == 0, result.stdout + result.stderr
    return (tmp_path / "_site" / "templates" / "one" / "index.html").read_text()


def header(html: str) -> str:
    m = re.search(r'<header class="title-block-header gallery">(.*?)</header>', html, re.S)
    assert m, html
    return m.group(1)


def test_header_has_back_link_title_and_links(tmp_path: Path) -> None:
    h = header(render(tmp_path, PAGE_FULL))
    # Relative, so it works under the site's /py/ prefix.
    assert '<a href="../../templates/" class="text-decoration-none">' in h
    assert re.search(r"</i> Back to Templates</a>", h)
    # The title is escaped, and it is the page's only <h1> in the header.
    assert h.count("<h1") == 1
    assert ">Data &amp; AI dashboard</h1>" in h
    assert '<a href="https://example.com/app/?a=1&amp;b=2"' in h
    assert "</i> View App</a>" in h
    assert '<a href="https://github.com/example/code"' in h
    assert "</i> View Code on GitHub</a>" in h
    assert "Edit in Shinylive" not in h


def test_icons_are_hidden_from_screen_readers(tmp_path: Path) -> None:
    h = header(render(tmp_path, PAGE_FULL))
    icons = re.findall(r"<i [^>]*>", h)
    assert len(icons) == 3
    assert all('aria-hidden="true"' in i for i in icons), icons


def test_app_frame_has_title_height_and_column(tmp_path: Path) -> None:
    html = render(tmp_path, PAGE_FULL)
    m = re.search(r'<div class="([^"]*)">\s*<div class="shiny-app-frame[^"]*">\s*(<iframe[^>]*>)', html)
    assert m, html
    column, iframe = m.groups()
    assert column == "column-page pt-2"
    assert 'src="https://example.com/app/?a=1&amp;b=2"' in iframe
    assert 'style="height: 600px;"' in iframe
    # An iframe needs a name for screen readers.
    assert 'title="Data &amp; AI dashboard app"' in iframe
    # The frame comes after the body.
    assert html.index("Body text.") < html.index("shiny-app-frame")


def test_no_app_means_no_app_link_or_frame(tmp_path: Path) -> None:
    html = render(tmp_path, PAGE_NO_APP)
    h = header(html)
    assert ">No app</h1>" in h
    assert "View App" not in h
    assert "shiny-app-frame" not in html


def test_frame_defaults(tmp_path: Path) -> None:
    page = "---\ntitle: Defaults\nappurl: https://example.com/\n---\n\nBody text.\n"
    html = render(tmp_path, page)
    assert '<div class="column-screen-inset pt-2">' in html
    assert 'style="height: 800px;"' in html
