-- 在 Neovim 右侧栏跑 dst（dsh-TUI），并把 dsh.nvim 的发送动作接在会话就绪之后。
--
-- 默认流程：
--   <leader>ac  打开（或切回）右侧栏里的 dst，连接它
--   <leader>ab  没有会话就先开 dst，等它注册进
--               ~/.dsh-tui/inject/servers.json 后再把 buffer 送进输入框
--   <leader>aB  同上，先开 dst 再带 @file 提问
--   <leader>ap  同上，先开 dst 再输入 prompt
--
-- 本模块自己启动的 dst 会记下 sessionId，发送时直接命中它；即使外部终端里
-- 还有一个 cwd 相同的 dst，也不会弹“选择会话”，始终走右侧栏这个。
local M = {}

local api = vim.api
local uv = vim.uv

local state = {
  buf = nil, -- 本模块启动的 dst 终端 buffer
  session_id = nil, -- 这个终端对应的 dsh 会话
  launched_at = 0, -- 终端启动时间（epoch ms），用来认领新会话
  waiting = false, -- 正在等新会话注册
}

local function notify(message, level)
  vim.notify("[dsh-tui] " .. message, level or vim.log.levels.INFO)
end

local function normalize(path)
  return vim.fs.normalize(path)
end

local function overlaps(a, b)
  if a == "" or b == "" then
    return false
  end
  a, b = normalize(a), normalize(b)
  return a == b or a:sub(1, #b + 1) == b .. "/" or b:sub(1, #a + 1) == a .. "/"
end

local function now_ms()
  local ok, sec, usec = pcall(uv.gettimeofday)
  if ok and type(sec) == "number" then
    return sec * 1000 + math.floor((usec or 0) / 1000)
  end
  return os.time() * 1000
end

---当前 cwd 是否已有可注入的 dst 会话（不区分是不是本模块开的）。
---@return boolean
local function has_session()
  local ok, discovery = pcall(require, "dsh.server.discovery")
  if not ok then
    return false
  end
  local cwd = vim.fn.getcwd()
  for _, record in ipairs(discovery.read_records()) do
    if overlaps(record.cwd, cwd) then
      return true
    end
  end
  return false
end

---本模块启动的 dst 对应的注入端点；没开或还没注册时返回 nil。
---@return dsh.server.Server?
function M.target()
  local ok, discovery = pcall(require, "dsh.server.discovery")
  if not ok then
    return nil
  end
  local cwd = vim.fn.getcwd()
  local records = discovery.read_records()

  if state.session_id then
    for _, record in ipairs(records) do
      if record.session_id == state.session_id and overlaps(record.cwd, cwd) then
        return {
          socket_path = record.socket_path,
          session_id = record.session_id,
          cwd = record.cwd,
        }
      end
    end
    state.session_id = nil
  end

  if state.launched_at == 0 then
    return nil
  end
  local best
  for _, record in ipairs(records) do
    if overlaps(record.cwd, cwd) and (record.started_at or 0) >= state.launched_at - 1000 then
      if not best or (record.started_at or 0) > (best.started_at or 0) then
        best = record
      end
    end
  end
  if not best then
    return nil
  end
  state.session_id = best.session_id
  return {
    socket_path = best.socket_path,
    session_id = best.session_id,
    cwd = best.cwd,
  }
end

---可执行文件/命令。`vim.g.dsh_tui_command` 可覆盖（字符串或 argv 表），
---方便用别的启动器或在测试里换成假 TUI。
---@return string|string[]?
function M.command()
  local custom = vim.g.dsh_tui_command
  if type(custom) == "table" and #custom > 0 then
    return custom
  end
  if type(custom) == "string" and custom ~= "" then
    return custom
  end
  for _, name in ipairs({ "dst", "dsh-tui" }) do
    if vim.fn.executable(name) == 1 then
      return name
    end
  end
end

local function find_win(buf)
  for _, win in ipairs(api.nvim_list_wins()) do
    if api.nvim_win_get_buf(win) == buf then
      return win
    end
  end
end

local function job_running(buf)
  local job = vim.b[buf].terminal_job_id
  if type(job) ~= "number" or job <= 0 then
    return false
  end
  local ok, result = pcall(vim.fn.jobwait, { job }, 0)
  return ok and result[1] == -1
end

---右侧栏宽度（列）。默认占 42%，至少 30 列，给左侧留 20 列。
local function sidebar_width()
  local available = math.max(20, vim.o.columns - 20)
  local width = math.floor(vim.o.columns * 0.42)
  return math.max(30, math.min(width, available))
end

---打开 dst，或切回已经由本模块打开的那个终端。
---@return integer? bufnr
function M.open()
  local buf = state.buf
  if buf and api.nvim_buf_is_valid(buf) and job_running(buf) then
    local win = find_win(buf)
    if win then
      api.nvim_set_current_win(win)
    else
      vim.cmd("botright vertical sbuffer " .. buf)
      vim.cmd(("vertical resize %d"):format(sidebar_width()))
    end
    vim.cmd.startinsert()
    return buf
  end

  local cmd = M.command()
  if not cmd then
    notify("找不到 dst / dsh-tui（可用 vim.g.dsh_tui_command 指定）", vim.log.levels.WARN)
    return nil
  end
  local spawn = type(cmd) == "table" and cmd or vim.fn.shellescape(cmd)

  -- 必须新开一个空 buffer 再 termopen：termopen() 会把“当前 buffer”直接
  -- 变成终端，用 split 会连带把用户正在编辑的文件 buffer 吞掉。
  vim.cmd("botright vnew")
  vim.cmd(("vertical resize %d"):format(sidebar_width()))
  local newbuf = api.nvim_get_current_buf()
  state.launched_at = now_ms()
  state.session_id = nil
  local ok, job = pcall(vim.fn.termopen, spawn, {
    cwd = vim.fn.getcwd(),
    -- TUI 在 Nvim 内嵌终端里不能启用 win32-input-mode（9001），
    -- 否则方向键会变成字面量 "[A"/"[B"。
    env = { DSH_TUI_DISABLE_WIN32_INPUT_MODE = "1" },
  })
  if not ok or type(job) ~= "number" or job <= 0 then
    state.launched_at = 0
    pcall(vim.cmd, "close")
    notify("启动 dst 失败: " .. tostring(job), vim.log.levels.ERROR)
    return nil
  end

  state.buf = newbuf
  vim.bo[newbuf].bufhidden = "hide"
  vim.wo.number = false
  vim.wo.relativenumber = false
  vim.wo.signcolumn = "no"
  vim.wo.wrap = false
  vim.cmd.startinsert()

  api.nvim_create_autocmd("TermClose", {
    buffer = newbuf,
    once = true,
    callback = function()
      if state.buf == newbuf then
        state.buf = nil
        state.session_id = nil
        state.launched_at = 0
      end
      -- 正常退出就收回分屏；非零退出保留终端，方便看报错。
      if vim.v.event.status == 0 then
        local win = find_win(newbuf)
        if win and #api.nvim_list_wins() > 1 then
          pcall(api.nvim_win_close, win, true)
        end
      end
    end,
  })
  return newbuf
end

---在源 buffer 的上下文里执行动作（打开 dst 后焦点已经在终端里了，
---不能让动作去引用终端 buffer）。
local function run_in(buf, action)
  if buf and api.nvim_buf_is_valid(buf) then
    api.nvim_buf_call(buf, action)
  else
    action()
  end
end

local function send_to(server, text)
  local opts = require("dsh.config").opts()
  require("dsh.api.prompt").send(server, text, opts.auto_submit ~= false)
end

local function send_buffer_to(server)
  local opts = require("dsh.config").opts()
  local ref = require("dsh.context").buffer_reference(0, server.cwd)
  if not ref then
    notify("当前 buffer 没有文件名，无法作为 @file 发送", vim.log.levels.WARN)
    return
  end
  send_to(server, (opts.prompt_prefix or "") .. ref .. " ")
end

local function ask_buffer_to(server)
  local opts = require("dsh.config").opts()
  local ref = require("dsh.context").buffer_reference(0, server.cwd)
  local default = ref and (ref .. " ") or (opts.prompt_prefix or "")
  vim.ui.input({ prompt = "dsh: ", default = default }, function(input)
    if input == nil or input == "" then
      return
    end
    send_to(server, (opts.prompt_prefix or "") .. input)
  end)
end

local function ask_to(server)
  vim.ui.input({ prompt = "dsh: ", default = "" }, function(input)
    if input == nil or input == "" then
      return
    end
    send_to(server, input)
  end)
end

---确保当前 cwd 有 dst 会话，然后再执行 `action(server?)`。
---`server` 是本模块启动的会话；为 nil 时表示复用外部会话，交给 dsh.nvim 自己发现。
---没有会话就打开 dst，并等它在 servers.json 里注册（最多 20s）。
---@param action fun(server: dsh.server.Server?)
function M.with_session(action)
  local source = api.nvim_get_current_buf()
  local target = M.target()
  if target then
    run_in(source, function()
      action(target)
    end)
    return
  end

  -- 右侧栏的 dst 已经在跑但还没注册好：等它，别退回外部会话。
  local ours_running = state.buf and api.nvim_buf_is_valid(state.buf) and job_running(state.buf)
  if not ours_running and has_session() then
    run_in(source, action)
    return
  end
  if state.waiting then
    notify("dst 正在启动，稍后再按一次")
    return
  end
  if not ours_running and not M.open() then
    return
  end

  state.waiting = true
  local attempts = 0
  local timer = uv.new_timer()
  timer:unref()
  timer:start(250, 250, vim.schedule_wrap(function()
    attempts = attempts + 1
    local server = M.target()
    if server then
      timer:stop()
      timer:close()
      state.waiting = false
      -- 会话注册后 UI 还差最后一帧，稍等一下再注入。
      vim.defer_fn(function()
        run_in(source, function()
          action(server)
        end)
      end, 800)
    elseif attempts >= 80 then
      timer:stop()
      timer:close()
      state.waiting = false
      notify("等待 dst 就绪超时，看看终端里有没有报错", vim.log.levels.WARN)
    end
  end))
end

function M.send_buffer()
  M.with_session(function(server)
    if server then
      send_buffer_to(server)
    else
      require("dsh").send_buffer()
    end
  end)
end

function M.ask_buffer()
  M.with_session(function(server)
    if server then
      ask_buffer_to(server)
    else
      require("dsh").ask_buffer()
    end
  end)
end

function M.ask()
  M.with_session(function(server)
    if server then
      ask_to(server)
    else
      require("dsh").ask()
    end
  end)
end

return M
