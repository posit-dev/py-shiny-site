-- Header and app frame for the template pages (templates/*/index.qmd).
--
-- Adds, from the page's front matter:
--   * before the body: a "Back to Templates" link, the title, and links to
--     the app (`appurl`), its code (`sourceurl`), and Shinylive (`shinylive`);
--   * after the body: the running app (`appurl`) in an iframe, `app-height`
--     tall (default 800px), in a `quarto-column-size` column (default
--     column-screen-inset).
--
-- This used to be a full Pandoc page template. A filter works in both
-- Quarto 1 and Quarto 2; Quarto 2 has no `$styles.html()$` partial and
-- reads `$iframe-...$` as the start of an `$if(...)$`.

local function meta_string(meta, key)
  local value = meta[key]
  if value == nil then
    return nil
  end
  local s = pandoc.utils.stringify(value)
  if s == "" then
    return nil
  end
  return s
end

local function escape(s)
  return (s:gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"):gsub('"', "&quot;"))
end

local function link(href, icon, text)
  return '<a href="' .. escape(href) .. '" class="gallery-meta secondary no-icon" target="_blank">'
    .. '<i class="pe-1 bi bi-' .. icon .. '" aria-hidden="true"></i> ' .. text .. "</a>"
end

function Pandoc(doc)
  local meta = doc.meta
  local title = meta_string(meta, "title")
  if title == nil then
    return doc
  end

  local links = {}
  local appurl = meta_string(meta, "appurl")
  local sourceurl = meta_string(meta, "sourceurl")
  local shinylive = meta_string(meta, "shinylive")
  if appurl then table.insert(links, link(appurl, "display", "View App")) end
  if sourceurl then table.insert(links, link(sourceurl, "code-slash", "View Code on GitHub")) end
  if shinylive then table.insert(links, link(shinylive, "cloud", "Edit in Shinylive")) end

  -- A relative link, so that it works under the site's /py/ prefix.
  -- (Quarto 2 does not rewrite root-relative links in raw HTML.)
  local root = ""
  if quarto.project.offset ~= nil then
    root = pandoc.utils.stringify(quarto.project.offset) .. "/"
  end

  local header = table.concat({
    -- `gallery` is for the `.gallery .secondary` rule in quarto-style.scss.
    '<header class="title-block-header gallery">',
    '<p class="p-80 pb-3 fw-500"><a href="' .. root .. 'templates/" class="text-decoration-none">'
      .. '<i class="bi bi-chevron-left" aria-hidden="true"></i> Back to Templates</a></p>',
    '<h1 class="title d-inline me-3 fw-600 mb-1">' .. escape(title) .. "</h1>",
    '<span class="d-block pt-2 pb-4">' .. table.concat(links, "\n") .. "</span>",
    "</header>",
  }, "\n")
  doc.blocks:insert(1, pandoc.RawBlock("html", header))

  if appurl then
    local column = meta_string(meta, "quarto-column-size") or "column-screen-inset"
    local height = meta_string(meta, "app-height") or "800px"
    local frame = table.concat({
      '<div class="' .. escape(column) .. ' pt-2">',
      '<div class="shiny-app-frame position-static px-0">',
      '<iframe src="' .. escape(appurl) .. '" style="height: ' .. escape(height) .. ';"'
        .. ' class="border" title="' .. escape(title) .. ' app"></iframe>',
      "</div>",
      "</div>",
    }, "\n")
    doc.blocks:insert(pandoc.RawBlock("html", frame))
  end

  return doc
end
