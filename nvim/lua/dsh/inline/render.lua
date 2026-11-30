-- Markdown renderer selection and the per-entry content cache.
local M = {}

local ansi = require("dsh.inline.ansi")
local card = require("dsh.inline.card")

local function render_cli(command, reply)
  local source = vim.fn.tempname() .. ".md"
  if not pcall(vim.fn.writefile, vim.split(reply, "\n", { plain = true }), source) then
    return nil
  end
  local output = vim.fn.system(vim.list_extend(vim.deepcopy(command), { source }))
  local status = vim.v.shell_error
  pcall(vim.fn.delete, source)
  if status ~= 0 or output == "" then
    return nil
  end

  local lines = vim.split(output, "\n", { plain = true })
  while #lines > 0 and lines[1]:match("^%s*$") do
    table.remove(lines, 1)
  end
  while #lines > 0 and lines[#lines]:match("^%s*$") do
    table.remove(lines)
  end
  if #lines == 0 then
    return nil
  end
  return lines
end

local function find_leaf()
  if vim.fn.executable("leaf") == 1 then
    return "leaf"
  end
  local home = vim.env.HOME or ""
  for _, path in ipairs({
    home .. "/.cargo/bin/leaf",
    home .. "/.local/bin/leaf",
    "/usr/local/bin/leaf",
  }) do
    if vim.uv.fs_stat(path) then
      return path
    end
  end
end

local function render_with_leaf(reply, width)
  local bin = find_leaf()
  if not bin then
    return nil
  end
  return render_cli({ bin, "--inline", "ansi:" .. tostring(math.max(20, width)) }, reply)
end

local function render_with_pandoc(reply, width)
  return render_cli({
    "pandoc",
    "-f",
    "markdown",
    "-t",
    "ansi",
    "--columns=" .. tostring(math.max(20, width)),
  }, reply)
end

function M.select_renderer()
  local configured = vim.g.dsh_inline_reply_renderer or "auto"
  local leaf_bin = find_leaf()
  if configured == "builtin" then
    return nil, nil
  end
  if configured == "auto" then
    if leaf_bin then
      return "leaf", render_with_leaf
    end
    if vim.fn.executable("pandoc") == 1 then
      return "pandoc", render_with_pandoc
    end
    return nil, nil
  end
  if configured == "leaf" and leaf_bin then
    return "leaf", render_with_leaf
  end
  if configured == "pandoc" and vim.fn.executable("pandoc") == 1 then
    return "pandoc", render_with_pandoc
  end
  return nil, nil
end

---Normalize Unicode spaces that some terminals render as missing-glyph blocks.
---Keeps regular spaces, drops zero-width joiners/separators.
local function sanitize(text)
  return text
    :gsub("\194\160", " ")
    :gsub("\226\128[\139\140\141]", "")
    :gsub("\226\128\175", " ")
    :gsub("\239\187\191", "")
    :gsub("\227\128\128", "  ")
end

---Build (and cache) the card content lines for one reply and width.
---The cache belongs to the entry, so animated redraws reuse the already
---converted chunks instead of re-running leaf/pandoc on every frame.
function M.content(entry, reply, content_width)
  reply = sanitize(reply)
  local name, renderer = M.select_renderer()
  local background = vim.o.background
  local cached = entry.content_cache
  if
    cached
    and cached.reply == reply
    and cached.label == entry.label
    and cached.width == content_width
    and cached.background == background
    and cached.renderer == (name or "builtin")
    and cached.hl_generation == entry.hl_generation
  then
    return cached.lines
  end

  local lines
  if renderer then
    local ok, ansi_lines = pcall(renderer, reply, content_width)
    if ok and ansi_lines then
      lines = ansi.build_ansi_lines(entry, ansi_lines, content_width)
    end
  end
  if not lines then
    lines = card.build_builtin_lines(entry, reply, content_width)
  end

  entry.content_cache = {
    reply = reply,
    label = entry.label,
    width = content_width,
    background = background,
    renderer = name or "builtin",
    hl_generation = entry.hl_generation,
    lines = lines,
  }
  return lines
end

return M
