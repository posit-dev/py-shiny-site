-- Turn `::: {.definition-list}` divs into real definition lists (<dl>).
--
-- py-shiny's quartodoc renderer (py-shiny/docs/_renderer.py) writes parameter
-- tables in a form that both Quarto 1 and Quarto 2 can parse:
--
--   ::: {.definition-list}
--   * term
--     - definition
--   :::
--
-- Quarto 2 converts that div to a definition list natively. Quarto 1 does not,
-- and would show nested bullets, so this filter does the conversion there.
-- Under a Quarto that already converted the div there is no bullet list left
-- inside it and the filter does nothing.

-- An empty definition is written as `* term` / `  - ` (a bare dash). Pandoc's
-- markdown reader (Quarto 1) takes that dash for a setext underline and gives a
-- level-2 Header holding the term, instead of a term plus an empty bullet.
local function is_empty_definition_item(item)
  return #item == 1 and item[1].t == "Header"
end

local function is_definition_item(item)
  -- A term block followed by one bullet list of definitions.
  return #item == 2
    and (item[1].t == "Plain" or item[1].t == "Para")
    and item[2].t == "BulletList"
end

function Div(div)
  if not div.classes:includes("definition-list") then
    return nil
  end
  if #div.content ~= 1 or div.content[1].t ~= "BulletList" then
    return nil
  end

  local items = {}
  for _, item in ipairs(div.content[1].content) do
    local definitions = {}
    if is_empty_definition_item(item) then
      definitions = { {} }
    elseif is_definition_item(item) then
      for _, definition in ipairs(item[2].content) do
        -- Pandoc writes a definition as <dd><p>..</p></dd> only when its
        -- blocks are Para; a tight nested bullet gives Plain. Use Para so the
        -- output matches what the old `:   definition` syntax produced.
        local blocks = pandoc.List(definition):map(function(block)
          if block.t == "Plain" then
            return pandoc.Para(block.content)
          end
          return block
        end)
        table.insert(definitions, blocks)
      end
    else
      -- Not a shape described above: leave the div as written.
      return nil
    end
    table.insert(items, { item[1].content, definitions })
  end

  return pandoc.DefinitionList(items)
end
