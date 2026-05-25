-- yravim — minimal cool-dark theme. Background matches Ghostty's default
-- (#282c34) so the editor blends into the terminal. Accents borrowed from
-- Monokai but on a neutral slate ladder — no yellow undertone.
-- Goals: low eye-fatigue for long sessions, ~4 accent colors doing real work,
-- everything else neutral. The palette table below drives every highlight —
-- change a hex value there and the whole theme shifts.

-- Reset any active colorscheme before applying ours. Without this, leftover
-- highlight groups from a previous `:colorscheme` linger and cause weird mixes.
vim.cmd("highlight clear")
if vim.fn.exists("syntax_on") == 1 then
	vim.cmd("syntax reset")        -- also clear legacy `:syntax`-defined groups
end

vim.o.background = "dark"
vim.g.colors_name = "yravim"     -- Neovim reads this when you run `:colorscheme`

-- ── Palette ─────────────────────────────────────────────────────
-- Names are SEMANTIC (what the color *means*), not literal (what hue it is).
-- That way swapping `green` to a different shade only requires editing here.
local p = {
	-- Backgrounds, darkest → lightest. The 4-tier ladder gives just enough
	-- depth for floats/cursorline/selection without looking like a layer cake.
	-- Anchored on Ghostty's default bg so nvim blends with the terminal.
	bg       = "#282c34",  -- main editor background (matches Ghostty default)
	bg_float = "#2d3139",  -- popups, hover windows, completion menu
	bg_hl    = "#353945",  -- cursorline, gutter highlights
	bg_sel   = "#404552",  -- visual selection, completion-item selection

	-- Foregrounds, brightest → dimmest. Cool neutral grays — no olive tint.
	fg       = "#d8dee9",  -- main text (slightly muted off-white, easier than pure #fff)
	fg_mid   = "#9da3ad",  -- secondary text (statusline inactive, delimiters)
	fg_dim   = "#6a7180",  -- comments, line numbers, inactive UI

	border   = "#3a3f4a",  -- splits, float borders — barely visible by design

	-- Accents — kept deliberately small. Each color has ONE job:
	pink     = "#f92672",  -- keywords, operators, control flow
	green    = "#a6e22e",  -- function/class/method names
	yellow   = "#e6db74",  -- strings
	blue     = "#66d9ef",  -- types, builtins, constants
	-- Used sparingly — present so escape sequences and numbers don't all blur:
	orange   = "#fd971f",  -- numbers, parameters
	purple   = "#ae81ff",  -- escape sequences, special tokens

	-- Diagnostic colors. Reuse accents so the palette stays tight.
	err      = "#f92672",
	warn     = "#fd971f",
	info     = "#66d9ef",
	hint     = "#6a7180",  -- match new fg_dim (was warm olive)

	-- Diff backgrounds — desaturated tints of the accent hues, cool-shifted.
	diff_add = "#2c4030",
	diff_chg = "#2c3a4a",
	diff_del = "#4a2c2c",
}

-- Tiny helper: vim.api.nvim_set_hl(0, group, opts) writes to the global (0)
-- highlight namespace. Wrapping it shaves the boilerplate.
local function hl(group, opts)
	vim.api.nvim_set_hl(0, group, opts)
end

-- ── Editor chrome ───────────────────────────────────────────────
hl("Normal",        { fg = p.fg,     bg = p.bg })
hl("NormalNC",      { fg = p.fg,     bg = p.bg })          -- non-current window
hl("NormalFloat",   { fg = p.fg,     bg = p.bg_float })    -- floats, hover, popups
hl("FloatBorder",   { fg = p.border, bg = p.bg_float })
hl("FloatTitle",    { fg = p.fg,     bg = p.bg_float, bold = true })

hl("Cursor",        { fg = p.bg,     bg = p.fg })
hl("CursorLine",    { bg = p.bg_hl })
hl("CursorLineNr",  { fg = p.fg,     bold = true })
hl("LineNr",        { fg = p.fg_dim })
hl("SignColumn",    { bg = p.bg })
hl("ColorColumn",   { bg = p.bg_hl })
hl("Folded",        { fg = p.fg_dim, bg = p.bg_hl })
hl("FoldColumn",    { fg = p.fg_dim, bg = p.bg })

hl("VertSplit",     { fg = p.border })
hl("WinSeparator",  { fg = p.border })

hl("StatusLine",    { fg = p.fg,     bg = p.bg_hl })
hl("StatusLineNC",  { fg = p.fg_dim, bg = p.bg_hl })

hl("TabLine",       { fg = p.fg_dim, bg = p.bg_float })
hl("TabLineSel",    { fg = p.fg,     bg = p.bg })
hl("TabLineFill",   { bg = p.bg_float })

hl("Pmenu",         { fg = p.fg,     bg = p.bg_float })    -- completion menu
hl("PmenuSel",      { fg = p.fg,     bg = p.bg_sel, bold = true })
hl("PmenuSbar",     { bg = p.bg_float })
hl("PmenuThumb",    { bg = p.fg_dim })

hl("Visual",        { bg = p.bg_sel })
hl("VisualNOS",     { bg = p.bg_sel })

hl("Search",        { fg = p.bg, bg = p.yellow })          -- all matches
hl("IncSearch",     { fg = p.bg, bg = p.orange })          -- match while typing
hl("CurSearch",     { fg = p.bg, bg = p.orange })          -- current `n`/`N` match
hl("MatchParen",    { fg = p.pink, bold = true, underline = true })

hl("NonText",       { fg = p.fg_dim })                    -- `~` past EOF, `eol`, etc
hl("SpecialKey",    { fg = p.fg_dim })
hl("Whitespace",    { fg = p.bg_hl })                     -- listchars renderer
hl("EndOfBuffer",   { fg = p.bg })                        -- hide `~` markers entirely

hl("Conceal",       { fg = p.fg_dim })
hl("Title",         { fg = p.green, bold = true })
hl("Directory",     { fg = p.blue })

-- ── Messages ────────────────────────────────────────────────────
hl("ErrorMsg",      { fg = p.err, bold = true })
hl("WarningMsg",    { fg = p.warn })
hl("ModeMsg",       { fg = p.fg })
hl("MoreMsg",       { fg = p.green })
hl("Question",      { fg = p.green })

-- ── Syntax (legacy groups) ──────────────────────────────────────
-- These predate treesitter. Filetypes WITHOUT a treesitter parser still use
-- them, so we set them as a sensible fallback. Treesitter groups (next
-- section) override these on supported languages.
hl("Comment",       { fg = p.fg_dim, italic = true })

hl("Constant",      { fg = p.blue })
hl("String",        { fg = p.yellow })
hl("Character",     { fg = p.yellow })
hl("Number",        { fg = p.orange })
hl("Float",         { fg = p.orange })
hl("Boolean",       { fg = p.orange })

hl("Identifier",    { fg = p.fg })
hl("Function",      { fg = p.green })

hl("Statement",     { fg = p.pink })
hl("Conditional",   { fg = p.pink })
hl("Repeat",        { fg = p.pink })
hl("Label",         { fg = p.pink })
hl("Operator",      { fg = p.pink })
hl("Keyword",       { fg = p.pink })
hl("Exception",     { fg = p.pink })

hl("PreProc",       { fg = p.pink })
hl("Include",       { fg = p.pink })
hl("Define",        { fg = p.pink })
hl("Macro",         { fg = p.pink })

hl("Type",          { fg = p.blue, italic = true })
hl("StorageClass",  { fg = p.blue, italic = true })
hl("Structure",     { fg = p.blue, italic = true })
hl("Typedef",       { fg = p.blue, italic = true })

hl("Special",       { fg = p.purple })
hl("SpecialChar",   { fg = p.purple })
hl("Tag",           { fg = p.pink })
hl("Delimiter",     { fg = p.fg_mid })
hl("SpecialComment",{ fg = p.fg_dim, italic = true })
hl("Debug",         { fg = p.orange })

hl("Underlined",    { underline = true })
hl("Error",         { fg = p.err, bold = true })
hl("Todo",          { fg = p.bg, bg = p.yellow, bold = true })

-- ── Treesitter (`@`-prefixed groups) ────────────────────────────
-- Modern syntax highlighting. See `:h treesitter-highlight-groups` for the
-- full list. Many groups can `link` to a base group instead of redefining —
-- this keeps related tokens consistent automatically.
hl("@comment",                  { link = "Comment" })
hl("@comment.documentation",    { fg = p.fg_dim, italic = true })

hl("@string",                   { link = "String" })
hl("@string.escape",            { fg = p.purple })
hl("@string.special",           { fg = p.purple })
hl("@string.regex",             { fg = p.orange })

hl("@number",                   { link = "Number" })
hl("@boolean",                  { link = "Boolean" })
hl("@character",                { link = "Character" })

hl("@function",                 { fg = p.green })
hl("@function.builtin",         { fg = p.blue, italic = true })
hl("@function.call",            { fg = p.green })
hl("@function.macro",           { fg = p.purple })
hl("@method",                   { fg = p.green })
hl("@method.call",              { fg = p.green })
hl("@constructor",              { fg = p.blue })

hl("@keyword",                  { fg = p.pink })
hl("@keyword.function",         { fg = p.pink, italic = true })  -- `def`, `function`
hl("@keyword.return",           { fg = p.pink, italic = true })  -- `return`
hl("@keyword.import",           { fg = p.pink })                  -- `import`, `from`
hl("@keyword.operator",         { fg = p.pink })                  -- `and`, `or`, `not`
hl("@conditional",              { fg = p.pink })
hl("@repeat",                   { fg = p.pink })
hl("@exception",                { fg = p.pink })

hl("@operator",                 { fg = p.pink })
hl("@punctuation",              { fg = p.fg_mid })
hl("@punctuation.bracket",      { fg = p.fg_mid })
hl("@punctuation.delimiter",    { fg = p.fg_mid })
hl("@punctuation.special",      { fg = p.purple })

hl("@type",                     { fg = p.blue, italic = true })
hl("@type.builtin",             { fg = p.blue, italic = true })
hl("@type.definition",          { fg = p.blue, italic = true })

hl("@variable",                 { fg = p.fg })
hl("@variable.builtin",         { fg = p.orange, italic = true })  -- `self`, `this`
hl("@variable.parameter",       { fg = p.orange })
hl("@variable.member",          { fg = p.fg })

hl("@property",                 { fg = p.fg })
hl("@field",                    { fg = p.fg })
hl("@attribute",                { fg = p.green })

hl("@constant",                 { fg = p.purple })
hl("@constant.builtin",         { fg = p.purple, italic = true })  -- `True`, `nil`
hl("@constant.macro",           { fg = p.purple })

hl("@namespace",                { fg = p.fg, italic = true })
hl("@module",                   { fg = p.fg, italic = true })
hl("@label",                    { fg = p.pink })

hl("@tag",                      { fg = p.pink })           -- HTML/JSX tag
hl("@tag.attribute",            { fg = p.green })
hl("@tag.delimiter",            { fg = p.fg_mid })

-- ── Markdown / prose ────────────────────────────────────────────
hl("@markup.heading.1",         { fg = p.green,  bold = true })
hl("@markup.heading.2",         { fg = p.blue,   bold = true })
hl("@markup.heading.3",         { fg = p.pink,   bold = true })
hl("@markup.heading.4",         { fg = p.orange, bold = true })
hl("@markup.heading.5",         { fg = p.purple, bold = true })
hl("@markup.heading.6",         { fg = p.fg_mid, bold = true })
hl("@markup.strong",            { bold = true })
hl("@markup.italic",            { italic = true })
hl("@markup.strikethrough",     { strikethrough = true })
hl("@markup.underline",         { underline = true })
hl("@markup.link",              { fg = p.blue })
hl("@markup.link.label",        { fg = p.green })
hl("@markup.link.url",          { fg = p.blue, underline = true })
hl("@markup.list",              { fg = p.pink })
hl("@markup.quote",             { fg = p.fg_dim, italic = true })
hl("@markup.raw",               { fg = p.yellow })
hl("@markup.raw.block",         { bg = p.bg_float })

-- ── Diagnostics ─────────────────────────────────────────────────
-- These show up everywhere LSP/linters report problems: signs, virtual text,
-- floating windows, the location list, etc.
hl("DiagnosticError",                 { fg = p.err })
hl("DiagnosticWarn",                  { fg = p.warn })
hl("DiagnosticInfo",                  { fg = p.info })
hl("DiagnosticHint",                  { fg = p.hint })
hl("DiagnosticOk",                    { fg = p.green })

-- `sp = ...` sets the special-color used for undercurl/underline; the actual
-- character color stays whatever Normal is.
hl("DiagnosticUnderlineError",        { undercurl = true, sp = p.err })
hl("DiagnosticUnderlineWarn",         { undercurl = true, sp = p.warn })
hl("DiagnosticUnderlineInfo",         { undercurl = true, sp = p.info })
hl("DiagnosticUnderlineHint",         { undercurl = true, sp = p.hint })

hl("DiagnosticVirtualTextError",      { fg = p.err,  bg = p.bg })
hl("DiagnosticVirtualTextWarn",       { fg = p.warn, bg = p.bg })
hl("DiagnosticVirtualTextInfo",       { fg = p.info, bg = p.bg })
hl("DiagnosticVirtualTextHint",       { fg = p.hint, bg = p.bg })

-- ── Diff & version control ──────────────────────────────────────
hl("DiffAdd",       { bg = p.diff_add })
hl("DiffChange",    { bg = p.diff_chg })
hl("DiffDelete",    { fg = p.err, bg = p.diff_del })
hl("DiffText",      { bg = p.diff_chg, bold = true })

hl("@diff.plus",    { fg = p.green })
hl("@diff.minus",   { fg = p.err })
hl("@diff.delta",   { fg = p.blue })

-- gitsigns.nvim conventions — harmless placeholders if the plugin isn't
-- installed; the moment it is, signs pick up these colors.
hl("GitSignsAdd",     { fg = p.green })
hl("GitSignsChange",  { fg = p.blue })
hl("GitSignsDelete",  { fg = p.err })

-- ── yravim plugins ──────────────────────────────────────────────
-- Custom highlights consumed by our own plugins. Defined here (not in
-- the plugin file) so all theme colors live in one place — change the
-- palette and these update too.
hl("YravimFuzzyMatch",  { fg = p.pink, bold = true })  -- matched chars in finder

-- ── Spell ──────────────────────────────────────────────────────
hl("SpellBad",      { undercurl = true, sp = p.err })
hl("SpellCap",      { undercurl = true, sp = p.warn })
hl("SpellLocal",    { undercurl = true, sp = p.info })
hl("SpellRare",     { undercurl = true, sp = p.hint })
