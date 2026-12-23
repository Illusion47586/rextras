-- Rex actions for worktrees and artifacts. Loaded from ~/.config/rex/init.lua.
local HOME = os.getenv("HOME")
-- This file is <repo>/lua/rextras.lua, wherever the repo is.
local BIN = debug.getinfo(1, "S").source:gsub("^@", ""):gsub("lua/[^/]*$", "") .. "bin/"
local ARTIFACTS = HOME .. "/.rex/artifacts"
local TERM = "com.superlogical.terminal"
-- The server starts with a short PATH, and rex-preview needs node and rex.
local ENV = { PATH = table.concat({
  HOME .. "/.local/bin", HOME .. "/.local/share/mise/shims", "/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin",
  HOME .. "/Library/Application Support/com.superlogical.rex/RexServer/Versions/Current/Rex Server.app/Contents/MacOS",
}, ":") }

local function run(argv, cwd)
  local r, err = rex.exec(argv, { cwd = cwd, env = ENV, timeout = 90 })
  if not r then error(err, 0) end
  if not r.ok then error((r.stderr ~= "" and r.stderr or r.stdout):gsub("%s+$", ""), 0) end
  return r.stdout
end

-- Show text in the palette, one row per line, since an action has no other output.
local function show(title, text)
  local items, n = {}, 0
  for line in (text or ""):gsub(HOME:gsub("%p", "%%%0"), "~"):gmatch("[^\n]+") do
    n = n + 1; items[n] = { id = tostring(n), title = line }
  end
  rex.ui.pick{ title = title, items = items, confirm = "Done" }
end

local function pane_dir(ctx)
  local r = rex.block.call(TERM, "process", { block_id = ctx.block_id })
  if r and r.foreground and r.foreground.cwd then return r.foreground.cwd end
  for _, p in ipairs(r and r.ancestors or {}) do if p.cwd then return p.cwd end end
  return HOME
end

local function open_tab(label, dir, input)
  local ok, err = rex.session.new_window{
    window_label = label:sub(1, 128),
    layout = rex.layout.block{ flavor = TERM .. ".shell", options = { cwd = dir, initial_input = input } },
  }
  if not ok then error(err, 0) end
end

local function worktrees(cwd, all)
  local items = {}
  for line in run({ BIN .. "rex-wt", "list", all and "--all" or nil }, cwd):gmatch("[^\n]+") do
    local state, branch, repo, path = line:match("^(.-)\t(.-)\t(.-)\t(.*)$")
    if path then items[#items + 1] = { state = state, branch = branch, repo = repo, path = path } end
  end
  return items
end

local function new_worktree(ctx, args, base)
    local dir = pane_dir(ctx)
    local branch = args.branch or rex.ui.input{ title = "Branch for the new worktree", placeholder = "feature/…", confirm = "Next" }
    if not branch or branch == "" then return end
    local start = args.start or rex.ui.pick{ title = "Start with", items = {
      { id = "claude", title = "Claude Code", icon = "star" },
      { id = "codex", title = "Codex", icon = "code" },
      { id = "shell", title = "Shell only", icon = "terminal" },
    } }
    if not start then return end
    local path = run({ BIN .. "rex-wt", "new", branch, "--no-setup", base and "--base" or nil, base }, dir):gsub("%s+$", "")
    -- Set up in the tab, where the output can be seen. The agent starts if that works.
    local steps = {}
    local saved = rex.exec({ BIN .. "rex-wt", "setup" }, { cwd = path, env = ENV })
    if saved and saved.ok then steps[1] = "rex-wt run-setup" end
    if start == "claude" or start == "codex" then steps[#steps + 1] = start end
    open_tab(branch, path, #steps > 0 and table.concat(steps, " && ") .. "\n" or nil)
    -- Tidy up finished worktrees in the background.
    rex.exec.start({ BIN .. "rex-wt", "clean" }, { env = ENV, detach = true, stdout = false, stderr = false })
    return path
end

rex.action{
  name = "worktree_new", title = "Worktree: New…", category = "Worktrees",
  description = "Create a worktree from the latest default branch and open it in a new tab.",
  args = { branch = "string?", start = "string?" },
  run = function(ctx, args) return new_worktree(ctx, args) end,
}

rex.action{
  name = "worktree_new_from_current", title = "Worktree: New from Current Branch…", category = "Worktrees",
  description = "Create a worktree that starts from the commit this pane is on. Uncommitted changes stay behind.",
  args = { branch = "string?", start = "string?" },
  run = function(ctx, args)
    return new_worktree(ctx, args, (run({ "git", "rev-parse", "HEAD" }, pane_dir(ctx)):gsub("%s+$", "")))
  end,
}

rex.action{
  name = "worktree_setup", title = "Worktree: Setup Command…", category = "Worktrees",
  description = "Choose what runs in each new worktree of this repo, such as installing packages.",
  run = function(ctx)
    local dir = pane_dir(ctx)
    local saved = rex.exec({ BIN .. "rex-wt", "setup" }, { cwd = dir, env = ENV })
    local value = saved and saved.ok and saved.stdout or run({ BIN .. "rex-wt", "setup", "--suggest" }, dir)
    local command = rex.ui.input{ title = "Run in each new worktree", placeholder = "Leave empty for nothing",
      value = (value:gsub("%s+$", "")), confirm = "Save" }
    if not command then return end
    if command:match("^%s*$") then
      if saved and saved.ok then return run({ BIN .. "rex-wt", "setup", "--unset" }, dir) end
      return
    end
    return run({ BIN .. "rex-wt", "setup", command }, dir)
  end,
}

rex.action{
  name = "worktree_open", title = "Worktree: Open…", category = "Worktrees",
  run = function(ctx)
    local items = {}
    for _, w in ipairs(worktrees(HOME, true)) do
      items[#items + 1] = { id = w.path, title = w.branch, subtitle = w.repo, detail = w.state, icon = "branch" }
    end
    local path = rex.ui.pick{ title = #items > 0 and "Open worktree" or "No Rex worktrees yet", items = items }
    if path then open_tab(path:match("[^/]+$"), path) end
  end,
}

rex.action{
  name = "worktree_clean", title = "Worktree: Choose What to Remove…", category = "Worktrees",
  description = "Remove worktrees. Any with uncommitted changes or in use are kept.",
  run = function(ctx)
    local items = {}
    for _, w in ipairs(worktrees(HOME, true)) do
      if w.state == "merged" or w.state == "idle" or w.state == "active" then
        items[#items + 1] = { id = w.path, title = w.branch, subtitle = w.repo, detail = w.state,
          icon = "branch", selected = w.state ~= "active" }
      end
    end
    local paths = rex.ui.pick{ title = #items > 0 and "Remove worktrees" or "Nothing to clean up",
      items = items, multiple = true, confirm = "Remove" }
    if not paths or #paths == 0 then return end
    show("Removed", run({ BIN .. "rex-wt", "rm", unpack(paths) }, HOME))
  end,
}

rex.action{
  name = "worktree_clean_now", title = "Worktree: Clean Up Finished", category = "Worktrees",
  description = "Remove merged and idle worktrees, and merged branches, in every repo.",
  run = function(ctx)
    local plan, n = run({ BIN .. "rex-wt", "clean", "--dry-run" }, HOME), 0
    local items = {}
    for line in plan:gmatch("would ([^\n]+)") do
      n = n + 1; items[n] = { id = tostring(n), title = (line:gsub("^%l", string.upper)) }
    end
    if n == 0 then return show("Nothing to clean up", plan) end
    table.insert(items, 1, { id = "go", title = "Clean up now", icon = "star" })
    if rex.ui.pick{ title = "Clean up " .. n .. " finished", items = items } ~= "go" then return end
    show("Cleaned up", run({ BIN .. "rex-wt", "clean" }, HOME))
  end,
}

rex.action{
  name = "worktree_run_setup", title = "Worktree: Run Setup Again", category = "Worktrees",
  description = "Run this repo's setup command in the current worktree, in a new tab.",
  run = function(ctx)
    local dir = pane_dir(ctx)
    run({ BIN .. "rex-wt", "setup" }, dir)   -- fails with a hint if there is none
    open_tab("setup", dir, "rex-wt run-setup\n")
  end,
}

rex.action{
  name = "worktree_files", title = "Worktree: Files to Copy…", category = "Worktrees",
  description = "Choose git-ignored files, such as .env, to copy into each new worktree of this repo.",
  run = function(ctx)
    local dir = pane_dir(ctx)
    local git_dir = run({ "git", "rev-parse", "--path-format=absolute", "--git-common-dir" }, dir):gsub("%s+$", "")
    local repo = git_dir:gsub("/%.git$", "")
    local file = repo .. "/.worktreeinclude"
    local lines, has = {}, {}
    local f = io.open(file)
    if f then for l in f:lines() do lines[#lines + 1] = l; has[l] = true end f:close() end
    local items, offered = {}, {}
    local found = run({ "git", "ls-files", "-z", "--others", "--ignored", "--exclude-standard", "--directory" }, repo)
    for path in found:gmatch("%Z+") do
      if not path:find("node_modules/", 1, true) and not path:find("\n", 1, true) and #items < 500 then
        local pattern = "/" .. path:gsub("[%*%?%[%]\\]", "\\%0"):gsub(" $", "\\ ")
        offered[pattern] = true
        items[#items + 1] = { id = pattern, title = path, icon = path:sub(-1) == "/" and "folder" or "document", selected = has[pattern] or false }
      end
    end
    local picked = rex.ui.pick{ title = #items > 0 and "Copy into new worktrees" or "This repo has no ignored files to copy",
      items = items, multiple = true, confirm = "Save" }
    if not picked or #items == 0 then return end
    -- Keep lines written by hand. Only the ones offered here can change.
    local out = {}
    for _, l in ipairs(lines) do if not offered[l] then out[#out + 1] = l end end
    for _, p in ipairs(picked) do out[#out + 1] = p end
    if #out == 0 then os.remove(file); return end
    local w, err = io.open(file, "w")
    if not w then error(err, 0) end
    w:write(table.concat(out, "\n"), "\n"); w:close()
  end,
}

rex.action{
  name = "worktree_schedule", title = "Worktree: Daily Cleanup…", category = "Worktrees",
  description = "Turn the daily cleanup on or off, set the idle limit, and see what it removed.",
  run = function(ctx)
    local status = run({ BIN .. "rex-wt", "schedule" }, HOME)
    local days = run({ BIN .. "rex-wt", "idle-days" }, HOME):gsub("%s+$", "")
    local on = status:find("^Daily cleanup is on") ~= nil
    local items = {
      { id = on and "off" or "on", title = on and "Turn off" or "Turn on", icon = "clock" },
      { id = "days", title = "Change idle limit", detail = days .. (days == "1" and " day" or " days"), icon = "gear" },
    }
    local first = true
    for line in status:gmatch("[^\n]+") do
      if not first then items[#items + 1] = { id = "log" .. #items, title = line } end
      first = false
    end
    local choice = rex.ui.pick{ title = status:match("[^\n]+"), items = items }
    if choice == "on" or choice == "off" then
      show("Daily cleanup", run({ BIN .. "rex-wt", "schedule", choice }, HOME))
    elseif choice == "days" then
      local n = rex.ui.input{ title = "Remove worktrees idle for this many days", value = days, confirm = "Save" }
      if n then show("Idle limit", run({ BIN .. "rex-wt", "idle-days", n }, HOME)) end
    end
  end,
}

rex.action{
  name = "artifact_open", title = "Artifact: Open…", category = "Artifacts",
  description = "Show an artifact, HTML file, URL or port in a pane.",
  args = { target = "string?" },
  run = function(ctx, args)
    local dir, target = pane_dir(ctx), args.target
    if not target then
      local items, seen = {}, {}
      local function add(root, depth, icon)
        local r = rex.exec({ "/bin/sh", "-c",
          [[find "$1" -maxdepth "$2" \( -name node_modules -o -name .git -o -name Library \) -prune -o -name '*.html' -type f -exec stat -f '%m	%N' {} + 2>/dev/null | sort -rn | head -40 | cut -f2-]],
          "sh", root, tostring(depth) }, { timeout = 5 })
        for path in (r and r.stdout or ""):gmatch("[^\n]+") do
          if not seen[path] then
            seen[path] = true
            local folder, file = path:match("([^/]+)/([^/]+)$")
            items[#items + 1] = { id = path, title = file == "index.html" and folder or file,
              subtitle = path:gsub("^" .. HOME:gsub("%p", "%%%0"), "~"), icon = icon }
          end
        end
      end
      add(ARTIFACTS, 2, "star")
      if dir ~= HOME and dir ~= "/" then add(dir, 4, "document") end
      target = rex.ui.pick{ title = "Open artifact", placeholder = "Filter, or type a path, URL or port",
        items = items, allow_other = true }
      if type(target) == "table" then target = target.text end
    end
    if not target or target == "" then return end
    return run({ BIN .. "rex-preview", "--focus", "--block", ctx.block_id, target }, dir)
  end,
}

for _, a in ipairs{
  { "reload", "Artifact: Reload", "Reload the preview beside this pane." },
  { "browser", "Artifact: Open in Browser", "Open the previewed page in your browser." },
  { "close", "Artifact: Close", "Close the preview beside this pane." },
} do
  rex.action{
    name = "artifact_" .. a[1], title = a[2], description = a[3], category = "Artifacts",
    run = function(ctx) return run({ BIN .. "rex-preview", "--" .. a[1], "--block", ctx.block_id }, HOME) end,
  }
end

rex.action{
  name = "artifact_delete", title = "Artifact: Delete…", category = "Artifacts",
  description = "Move saved artifacts to the Trash.",
  run = function(ctx)
    local r = rex.exec({ "/bin/ls", "-1t", ARTIFACTS })
    local items = {}
    for name in (r and r.stdout or ""):gmatch("[^\n]+") do items[#items + 1] = { id = name, icon = "star" } end
    local picked = rex.ui.pick{ title = #items > 0 and "Move artifacts to the Trash" or "No saved artifacts",
      items = items, multiple = true, confirm = "Move to Trash" }
    if not picked or #picked == 0 then return end
    local argv = { "/usr/bin/trash" }
    for _, name in ipairs(picked) do argv[#argv + 1] = ARTIFACTS .. "/" .. name end
    run(argv)
  end,
}

rex.bind("ctrl+cmd+n", "worktree_new")
rex.bind("ctrl+cmd+o", "worktree_open")
rex.bind("ctrl+cmd+w", "worktree_clean")
rex.bind("ctrl+cmd+p", "artifact_open")
