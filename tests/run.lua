-- Test suite for md-pdf.nvim. Run from the repo root:
--   nvim --headless --clean -l tests/run.lua
-- No pandoc or LaTeX needed, external commands are stubbed.

---@diagnostic disable: param-type-mismatch, missing-parameter

vim.opt.rtp:prepend(".")

local failures, passed = 0, 0

local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then
        passed = passed + 1
        print("ok   " .. name)
    else
        failures = failures + 1
        print("FAIL " .. name .. "\n     " .. tostring(err))
    end
end

local function eq(actual, expected, msg)
    if not vim.deep_equal(actual, expected) then
        error(
            string.format(
                "%s\n     expected: %s\n     actual:   %s",
                msg or "not equal",
                vim.inspect(expected),
                vim.inspect(actual)
            ),
            2
        )
    end
end

local function contains(list, value)
    return vim.tbl_contains(list, value)
end

local function tmpdir()
    local dir = vim.fn.tempname()
    vim.fn.mkdir(dir, "p")
    return dir
end

-- Silence and record notifications.
local notes = {}
vim.notify = function(msg, level)
    table.insert(notes, { msg = msg, level = level })
end

------------------------------------------------------------------------------
-- utils.parse_semver
------------------------------------------------------------------------------
local parse = require("md-pdf.utils").parse_semver

test("parse_semver: 2-part", function()
    eq(parse("1.2"), { major = 1, minor = 2, full = "1.2" })
end)

test("parse_semver: 3-part with v prefix", function()
    eq(parse("v1.2.3"), { major = 1, minor = 2, patch = 3, full = "1.2.3" })
end)

test("parse_semver: 4-part without leading text", function()
    eq(parse("1.2.3.4"), { major = 1, minor = 2, patch = 3, build_num = 4, full = "1.2.3.4" })
end)

test("parse_semver: 4-part with prerelease", function()
    eq(
        parse("v1.2.3.4-beta"),
        { major = 1, minor = 2, patch = 3, build_num = 4, prerelease = "beta", full = "1.2.3.4-beta" }
    )
end)

test("parse_semver: prerelease and build metadata", function()
    eq(parse("1.2.3-alpha.1+build.5"), {
        major = 1,
        minor = 2,
        patch = 3,
        prerelease = "alpha.1",
        build = "build.5",
        full = "1.2.3-alpha.1+build.5",
    })
end)

test("parse_semver: real pandoc --version output", function()
    local out = "pandoc 3.1.11.1\nFeatures: +server +lua\nScripting engine: Lua 5.4\n"
    eq(parse(out), { major = 3, minor = 1, patch = 11, build_num = 1, full = "3.1.11.1" })
    eq(parse("pandoc 3.8\nFeatures: +lua").minor, 8)
end)

test("parse_semver: garbage returns nil", function()
    eq(parse("pandoc"), nil)
    eq(parse(""), nil)
end)

------------------------------------------------------------------------------
-- utils.log
------------------------------------------------------------------------------
local log = require("md-pdf.utils").log

test("log: prefixes message and sets level", function()
    notes = {}
    log.info("hi")
    log.warn(42)
    log.error("bad")
    eq(notes, {
        { msg = "md-pdf: hi" },
        { msg = "md-pdf: 42", level = vim.log.levels.WARN },
        { msg = "md-pdf: bad", level = vim.log.levels.ERROR },
    })
end)

------------------------------------------------------------------------------
-- config
------------------------------------------------------------------------------
local config = require("md-pdf.config")

test("config: setup without options uses defaults", function()
    config.setup()
    eq(config.options.margins, "1.5cm")
    eq(config.options.toc, true)
    eq(config.options.pdf_engine, "pdflatex")
end)

test("config: setup merges user options", function()
    config.setup({ margins = "2cm", fonts = { main_font = "Inter" } })
    eq(config.options.margins, "2cm")
    eq(config.options.fonts, { main_font = "Inter" })
    eq(config.options.highlight, "tango")
end)

test("config: default_preview_cmd per OS", function()
    local real = vim.uv.os_uname
    local cases = { Linux = "xdg-open", Darwin = "open", Windows_NT = "powershell.exe", Plan9 = nil }
    for sys, expected in pairs(cases) do
        vim.uv.os_uname = function()
            return { sysname = sys }
        end
        eq(config.default_preview_cmd(), expected, sys)
    end
    vim.uv.os_uname = real
end)

------------------------------------------------------------------------------
-- init.lua internals
------------------------------------------------------------------------------
local md_pdf = require("md-pdf")
local I = md_pdf._internal

test("trim_quotes", function()
    eq(I.trim_quotes(nil), nil)
    eq(I.trim_quotes('  "a b"  '), "a b")
    eq(I.trim_quotes("'x'"), "x")
    eq(I.trim_quotes([["x']]), [["x']])
    eq(I.trim_quotes("plain"), "plain")
end)

test("detokenize_path", function()
    eq(I.detokenize_path(nil), nil)
    eq(I.detokenize_path("/a_b/c.png"), "\\detokenize{/a_b/c.png}")
end)

local function write_md(lines)
    local dir = tmpdir()
    local path = dir .. "/doc.md"
    vim.fn.writefile(lines, path)
    return path, dir
end

test("resolve_header_logo_path: relative, quoted, titlegraphic", function()
    local path, dir = write_md({ "---", "title: x", "logo: 'img/logo.png'", "---", "body" })
    eq(I.resolve_header_logo_path(path, dir), dir .. "/img/logo.png")
    path, dir = write_md({ "---", "titlegraphic: ../logo.png", "---" })
    eq(I.resolve_header_logo_path(path, dir), vim.fs.normalize(dir .. "/../logo.png"))
end)

test("resolve_header_logo_path: absolute and home paths", function()
    local path, dir = write_md({ "---", "logo: /abs/logo.png", "---" })
    eq(I.resolve_header_logo_path(path, dir), "/abs/logo.png")
    path, dir = write_md({ "---", "logo: ~/logo.png", "---" })
    eq(I.resolve_header_logo_path(path, dir), vim.fn.expand("~/logo.png"))
end)

test("resolve_header_logo_path: no front matter, logo after block, missing file", function()
    local path, dir = write_md({ "# no front matter", "logo: x.png" })
    eq(I.resolve_header_logo_path(path, dir), nil)
    path, dir = write_md({ "---", "title: x", "---", "logo: x.png" })
    eq(I.resolve_header_logo_path(path, dir), nil)
    path, dir = write_md({ "---", 'logo: ""', "---" })
    eq(I.resolve_header_logo_path(path, dir), nil)
    eq(I.resolve_header_logo_path("/does/not/exist.md", "/does/not"), nil)
end)

local function read_header(include)
    local header = table.concat(vim.fn.readfile(include), "\n")
    os.remove(include)
    return header
end

test("build_header_args: title page disabled still writes base header", function()
    config.setup({ title_page = false, toc = true, toc_new_page = false })
    local path, dir = write_md({ "# hi" })
    local flags, include = I.build_header_args(path, dir)
    eq(flags, { "--include-in-header=" .. include })
    local header = read_header(include)
    assert(header:find("\\usepackage{fvextra}", 1, true), "fvextra missing")
    assert(header:find("\\usepackage{tcolorbox}", 1, true), "tcolorbox missing")
    assert(not header:find("etoolbox", 1, true), "etoolbox without toc_new_page")
end)

test("build_header_args: title page without logo", function()
    config.setup({ title_page = true, toc = false })
    local path, dir = write_md({ "# hi" })
    local flags, include = I.build_header_args(path, dir)
    eq(flags, { "-V", "classoption=titlepage", "--include-in-header=" .. include })
    assert(not read_header(include):find("titling", 1, true), "titling without logo")
end)

test("build_header_args: logo and toc_new_page", function()
    config.setup({ title_page = true, toc = true, toc_new_page = true })
    local path, dir = write_md({ "---", "logo: logo.png", "---" })
    local flags, include = I.build_header_args(path, dir)
    eq(flags, { "-V", "classoption=titlepage", "--include-in-header=" .. include })
    local header = read_header(include)
    assert(header:find("\\detokenize{" .. dir .. "/logo.png}", 1, true), "logo missing:\n" .. header)
    assert(header:find("\\usepackage{etoolbox}", 1, true), "etoolbox missing")
end)

------------------------------------------------------------------------------
-- convert_md_to_pdf, viewer state and BufWritePost (vim.system stubbed)
------------------------------------------------------------------------------
local calls = {}
local pandoc_version = "pandoc 3.8.2"
local real_system = vim.system
vim.system = function(cmd, _, on_exit)
    table.insert(calls, { cmd = cmd, on_exit = on_exit })
    local out = { code = 0, stdout = "", stderr = "" }
    if cmd[2] == "--version" then
        out.stdout = pandoc_version
    end
    return {
        wait = function()
            return out
        end,
    }
end

local function find_call(pred)
    for i = #calls, 1, -1 do
        if pred(calls[i].cmd) then
            return calls[i]
        end
    end
end

local function convert_call()
    return find_call(function(cmd)
        return cmd[1] == "pandoc" and cmd[2] == "--standalone"
    end)
end

local function open_md(lines)
    local path = write_md(lines or { "# hi" })
    vim.cmd.edit(path)
    vim.bo.filetype = "markdown"
    return path
end

local function fresh(opts)
    calls, notes = {}, {}
    I.reset()
    md_pdf.setup(opts)
end

test("convert: rejects non-markdown buffers", function()
    fresh()
    vim.cmd.enew()
    vim.bo.filetype = "text"
    md_pdf.convert_md_to_pdf()
    eq(#calls, 0)
    eq(notes[1].level, vim.log.levels.ERROR)
end)

test("convert: builds pandoc args from options", function()
    fresh({
        margins = "2cm",
        output_path = "out",
        pdf_engine = "lualatex",
        fonts = { main_font = "Inter", mono_font = "Fira Code" },
        pandoc_user_args = { "--number-sections -V fontsize=12pt" },
    })
    local path = open_md()
    local dir = vim.fn.fnamemodify(path, ":h")
    md_pdf.convert_md_to_pdf()
    local args = convert_call().cmd
    assert(vim.fn.isdirectory(dir .. "/out") == 1, "output dir not created")
    for _, want in ipairs({
        "geometry:margin=2cm",
        path,
        "--output=" .. dir .. "/out/doc.pdf",
        "--resource-path=" .. dir,
        "--syntax-highlight=tango",
        "--pdf-engine=lualatex",
        "--toc",
        "mainfont:Inter",
        "monofont:Fira Code",
        "--number-sections",
        "fontsize=12pt",
    }) do
        assert(contains(args, want), want .. " missing from " .. vim.inspect(args))
    end
    assert(not contains(args, "sansfont:nil"))
end)

test("convert: old pandoc uses --highlight-style", function()
    fresh()
    pandoc_version = "pandoc 3.1.11.1"
    open_md()
    md_pdf.convert_md_to_pdf()
    pandoc_version = "pandoc 3.8.2"
    assert(contains(convert_call().cmd, "--highlight-style=tango"))
end)

test("convert: warns about fonts with pdflatex", function()
    fresh({ fonts = { main_font = "Inter" } })
    open_md()
    md_pdf.convert_md_to_pdf()
    local warned = vim.iter(notes):any(function(n)
        return n.level == vim.log.levels.WARN and n.msg:find("utf-8", 1, true) ~= nil
    end)
    assert(warned, vim.inspect(notes))
end)

test("convert: success opens viewer once, removes header include", function()
    fresh({ preview_cmd = "zathura", title_page = true })
    open_md()
    md_pdf.convert_md_to_pdf()
    local call = convert_call()
    local include = vim.iter(call.cmd):find(function(a)
        return vim.startswith(a, "--include-in-header=")
    end)
    include = include:sub(#"--include-in-header=" + 1)
    assert(vim.uv.fs_stat(include), "header include not written")

    call.on_exit({ code = 0, stdout = "", stderr = "" })
    assert(not vim.uv.fs_stat(include), "header include not removed")
    local viewer = find_call(function(cmd)
        return cmd[1] == "zathura"
    end)
    assert(viewer, "viewer not started")

    -- second conversion while viewer open must not start another viewer
    md_pdf.convert_md_to_pdf()
    convert_call().on_exit({ code = 0, stdout = "", stderr = "" })
    local viewers = vim.iter(calls)
        :filter(function(c)
            return c.cmd[1] == "zathura"
        end)
        :totable()
    eq(#viewers, 1)
end)

test("convert: pandoc error does not open viewer, warning does", function()
    fresh({ preview_cmd = "zathura" })
    open_md()
    md_pdf.convert_md_to_pdf()
    convert_call().on_exit({ code = 1, stdout = "", stderr = "Error producing PDF" })
    assert(not find_call(function(cmd)
        return cmd[1] == "zathura"
    end), "viewer opened after error")

    md_pdf.convert_md_to_pdf()
    convert_call().on_exit({ code = 0, stdout = "", stderr = "[WARNING] Missing character" })
    assert(find_call(function(cmd)
        return cmd[1] == "zathura"
    end), "viewer not opened after warning")
end)

test("BufWritePost: reconverts only while viewer open", function()
    fresh({ preview_cmd = "zathura" })
    open_md()

    calls = {}
    vim.cmd("silent write")
    eq(convert_call(), nil, "converted before first manual conversion")

    md_pdf.convert_md_to_pdf()
    convert_call().on_exit({ code = 0, stdout = "", stderr = "" })
    local viewer = find_call(function(cmd)
        return cmd[1] == "zathura"
    end)

    calls = {}
    vim.cmd("silent write")
    assert(convert_call(), "no reconversion while viewer open")

    viewer.on_exit({ code = 0 })
    calls = {}
    vim.cmd("silent write")
    eq(convert_call(), nil, "reconverted after viewer closed")
end)

test("BufWritePost: ignore_viewer_state keeps converting", function()
    fresh({ preview_cmd = "zathura", ignore_viewer_state = true })
    open_md()
    md_pdf.convert_md_to_pdf()
    convert_call().on_exit({ code = 0, stdout = "", stderr = "" })
    find_call(function(cmd)
        return cmd[1] == "zathura"
    end).on_exit({ code = 0 })

    calls = {}
    vim.cmd("silent write")
    assert(convert_call(), "no reconversion with ignore_viewer_state")
end)

test("preview_cmd: function and invalid values", function()
    fresh({
        preview_cmd = function()
            return "my-viewer"
        end,
    })
    open_md()
    md_pdf.convert_md_to_pdf()
    convert_call().on_exit({ code = 0, stdout = "", stderr = "" })
    assert(find_call(function(cmd)
        return cmd[1] == "my-viewer"
    end), "function preview_cmd not used")

    fresh({ preview_cmd = 42 })
    open_md()
    md_pdf.convert_md_to_pdf()
    convert_call().on_exit({ code = 0, stdout = "", stderr = "" })
    assert(find_call(function(cmd)
        return cmd[1] == config.default_preview_cmd()
    end), "invalid preview_cmd did not fall back to default")
end)

test("convert: skips unchanged markdown and options", function()
    fresh({ preview_cmd = "zathura" })
    local path = open_md()
    local pdf = vim.fn.fnamemodify(path, ":h") .. "/doc.pdf"
    vim.fn.writefile({}, pdf) -- stub pandoc writes nothing, fake the output

    local function converts()
        calls = {}
        md_pdf.convert_md_to_pdf()
        local call = convert_call()
        if call then
            call.on_exit({ code = 0, stdout = "", stderr = "" })
        end
        return call ~= nil
    end

    assert(converts(), "first conversion skipped")
    assert(not converts(), "unchanged file reconverted")
    vim.fn.writefile({ "# changed" }, path)
    assert(converts(), "changed file not reconverted")
    md_pdf.setup({ preview_cmd = "zathura", margins = "3cm" })
    assert(converts(), "changed options not reconverted")
    vim.uv.fs_unlink(pdf)
    assert(converts(), "missing pdf not rebuilt")
end)

vim.system = real_system

print(string.format("\n%d passed, %d failed", passed, failures))
os.exit(failures == 0 and 0 or 1)
