-- Pandoc lua filter: render GitHub style alerts (`> [!WARNING]`) as colored LaTeX boxes.
-- Colors and the tcolorbox package are set up in the header include of md-pdf.
local kinds = { note = true, tip = true, important = true, warning = true, caution = true }

function Div(div)
    local kind = div.classes[1]
    if not kinds[kind] or not FORMAT:match("latex") then
        return nil
    end

    local title = kind:gsub("^%l", string.upper)
    local first = div.content[1]
    if first and first.t == "Div" and first.classes:includes("title") then
        title = pandoc.utils.stringify(table.remove(div.content, 1))
    end

    local color = "mdpdf" .. kind
    local blocks = {
        pandoc.RawBlock(
            "latex",
            string.format(
                "\\begin{tcolorbox}[colframe=%s,colback=%s!6,boxrule=0pt,leftrule=3pt,sharp corners]\n"
                    .. "\\textbf{\\color{%s}%s}\\par",
                color,
                color,
                color,
                title
            )
        ),
    }
    for _, block in ipairs(div.content) do
        table.insert(blocks, block)
    end
    table.insert(blocks, pandoc.RawBlock("latex", "\\end{tcolorbox}"))
    return blocks
end
