-- Live, read-only view of a Claude session's reply log.
--
-- claude-reply-log.sh's Stop hook writes each session's turns to
-- ~/.claude/replies/<session-id>.md. The prefix+v tmux binding opens this view
-- in a split beside the Claude pane (`claude-reply-log.sh view`), running
--   nvim -R -c "lua require('claude-tmux.replies').follow({ pane = '%12', script = '…' })"
--
-- Every second it asks `claude-reply-log.sh chain --pane <pane>` which reply
-- files belong to the pane's session (its wb task's earlier sessions first, so a
-- /clear just adds the new session below), and rebuilds the buffer when any of
-- them changed. One buffer, filetype=markdown, so render-markdown.nvim attaches.
--
-- In the view, ]] and [[ jump between answers and K toggles a float with the
-- prompt (or the numbered point) an answer replies to and the artifacts it names.

local uv = vim.uv or vim.loop

local M = {}

local function read_lines(path)
	local f = io.open(path, "r")
	if not f then
		return {}
	end
	local lines = vim.split(f:read("*a"), "\n", { plain = true })
	f:close()
	return lines
end

-- A reply file minus its frontmatter (which only ever starts on line 1).
local function body(path)
	local lines = read_lines(path)
	if lines[1] ~= "---" then
		return lines
	end
	for i = 2, #lines do
		if lines[i] == "---" then
			return vim.list_slice(lines, i + 1)
		end
	end
	return lines
end

-- path..mtime..size of every file, so any write to any of them shows up.
local function signature(paths)
	local parts = {}
	for _, p in ipairs(paths) do
		local st = uv.fs_stat(p)
		parts[#parts + 1] = p .. ":" .. (st and (st.mtime.sec .. "." .. st.mtime.nsec .. ":" .. st.size) or "-")
	end
	return table.concat(parts, "|")
end

-- Cursor on the last line, with that line at the bottom of the window.
local function pin_bottom(win, buf)
	vim.api.nvim_win_set_cursor(win, { vim.api.nvim_buf_line_count(buf), 0 })
	vim.api.nvim_win_call(win, function()
		vim.cmd("normal! zb")
	end)
end

-- Draws a divider above the turn whose anchor carries `id` (the first turn Jet
-- has not seen), taking the turn's `## ` heading line, just above the anchor,
-- as its start. Returns the new lines and the divider text's line number, or
-- the lines unchanged and nil when no turn carries that id.
function M.with_divider(lines, id, count)
	if not id or id == "" then
		return lines, nil
	end
	local needle = '"prompt_id":"' .. id .. '"'
	for i, l in ipairs(lines) do
		if l:sub(1, 11) == "<!-- turn {" and l:find(needle, 1, true) then
			local at = (i > 1 and lines[i - 1]:sub(1, 3) == "## ") and i - 1 or i
			local text = "──── " .. (count and count > 0 and (count .. " ") or "") .. "unseen since you left ────"
			local out = vim.list_slice(lines, 1, at - 1)
			vim.list_extend(out, { "", text, "" })
			vim.list_extend(out, vim.list_slice(lines, at))
			return out, at + 1
		end
	end
	return lines, nil
end

-- Answer navigation. A turn is `## <time> · <prompt>`, then `### Prompt`
-- (Jet's text quoted with `> `), `### Reply` and maybe `### Artifacts`. The
-- answers in a reply are its top-level headings: Claude's `##` arrive as
-- `####`, but whatever level a reply's headings start at counts.
-- `]]`/`[[` stop at every turn heading and every answer heading.

-- The log's own `###` headings; any other `###` is Claude's `#` in a reply.
local SECTIONS = { Prompt = true, Reply = true, Artifacts = true }

-- Fence-aware split of the buffer into turns:
--   { line, last, prompt = { text… }, artifacts = { … },
--     reply = { from, to } or nil, answers = { { line, last, number } … } }
function M.parse(lines)
	local turns, fence, t, section, heads = {}, false, nil, nil, nil
	local function close(at)
		if not t then
			return
		end
		t.last = at
		if t.reply then
			t.reply.to = t.reply.to or at
		end
		local min
		for _, h in ipairs(heads) do
			min = (not min or h.level < min) and h.level or min
		end
		for _, h in ipairs(heads) do
			if h.level == min then
				local prev = t.answers[#t.answers]
				if prev then
					prev.last = h.line - 1
				end
				t.answers[#t.answers + 1] = { line = h.line, number = h.number }
			end
		end
		if #t.answers > 0 then
			t.answers[#t.answers].last = t.reply.to
		end
		turns[#turns + 1] = t
		t = nil
	end
	for i, l in ipairs(lines) do
		local is_fence = l:match("^%s*```") or l:match("^%s*~~~")
		if is_fence then
			fence = not fence
		end
		if not fence and not is_fence and l:match("^#+ ") then
			local hashes = #l:match("^#+")
			if hashes <= 2 then
				close(i - 1)
				if hashes == 2 then
					t = { line = i, prompt = {}, artifacts = {}, answers = {} }
					heads, section = {}, nil
				end
			elseif t and SECTIONS[l:match("^### (%a+)%s*$") or ""] then
				if t.reply and not t.reply.to then
					t.reply.to = i - 1
				end
				section = l:match("^### (%a+)")
				if section == "Reply" then
					t.reply = { from = i }
				end
			elseif t and section == "Reply" then
				local text = l:gsub("^#+%s*", ""):gsub("^%*%*", "")
				local n = text:match("^[#Qq](%d%d?)%f[%D]") or text:match("^(%d%d?)[%.%):]")
				heads[#heads + 1] = { line = i, level = hashes, number = tonumber(n) }
			end
		elseif t and section == "Prompt" then
			t.prompt[#t.prompt + 1] = (l:gsub("^> ?", ""))
		elseif t and section == "Artifacts" and l:match("^%- ") then
			t.artifacts[#t.artifacts + 1] = l:sub(3)
		end
	end
	close(#lines)
	return turns
end

-- The line numbers `]]`/`[[` stop at, in order.
function M.stops(turns)
	local out = {}
	for _, t in ipairs(turns) do
		out[#out + 1] = t.line
		for _, a in ipairs(t.answers) do
			out[#out + 1] = a.line
		end
	end
	return out
end

-- Point <n> of a prompt numbered `1.`/`1)`: its line through the line before
-- the next point at the same indent. Nil when the prompt has no point <n>.
function M.prompt_point(prompt, n)
	local points, indent = {}, nil
	for i, l in ipairs(prompt) do
		local lead, num = l:match("^(%s*)(%d%d?)[%.%)]%s")
		if num and (not indent or #lead <= indent) then
			if not indent or #lead < indent then
				indent, points = #lead, {}
			end
			points[#points + 1] = { line = i, number = tonumber(num) }
		end
	end
	for k, p in ipairs(points) do
		if p.number == n then
			local last = points[k + 1] and points[k + 1].line - 1 or #prompt
			while last > p.line and prompt[last]:match("^%s*$") do
				last = last - 1
			end
			return vim.list_slice(prompt, p.line, last)
		end
	end
end

-- Links and file paths mentioned in lines[from..to], deduplicated, in order.
function M.mentions(lines, from, to)
	local out, seen = {}, {}
	local function add(s)
		s = s:gsub("[%.,;:]+$", "")
		if s ~= "" and not seen[s] then
			seen[s] = true
			out[#out + 1] = s
		end
	end
	for i = from, to do
		local l = lines[i] or ""
		for url in l:gmatch("https?://[^%s%)%]>`'\"]+") do
			add(url)
		end
		for code in l:gmatch("`([^`]+)`") do
			if not code:find("%s") and not code:match("^https?://") and code:find("/") and code:find("%.") then
				add(code)
			end
		end
		for path in l:gmatch("%f[%S]([~/][%w%._%-]*/[%w%._%-/]+)") do
			if path:sub(1, 1) == "/" or path:sub(1, 2) == "~/" then
				add(path)
			end
		end
	end
	return out
end

-- What the float shows for the cursor on <row>: the prompt (just point N when
-- the answer is numbered N and the prompt has that point), and the artifacts.
function M.context(lines, row, turns)
	turns = turns or M.parse(lines)
	local turn
	for _, t in ipairs(turns) do
		if t.line <= row and row <= t.last then
			turn = t
		end
	end
	if not turn then
		return nil
	end
	local answer
	for _, a in ipairs(turn.answers) do
		if a.line <= row and row <= a.last then
			answer = a
		end
	end
	local prompt = turn.prompt
	while #prompt > 0 and prompt[#prompt]:match("^%s*$") do
		prompt = vim.list_slice(prompt, 1, #prompt - 1)
	end
	local point = answer and answer.number and M.prompt_point(prompt, answer.number)
	local artifacts
	if answer then
		artifacts = M.mentions(lines, answer.line, answer.last)
	else
		artifacts = M.mentions(lines, turn.reply and turn.reply.from or turn.line, turn.reply and turn.reply.to or turn.last)
		local seen = {}
		for _, a in ipairs(artifacts) do
			seen[a] = true
		end
		for _, a in ipairs(turn.artifacts) do
			local bare = a:gsub("^%a+: ", "")
			if not seen[bare] then
				artifacts[#artifacts + 1] = a
			end
		end
	end
	return {
		number = point and answer.number or nil,
		prompt = point or prompt,
		artifacts = artifacts,
	}
end

-- Jump <count> stops forward (dir 1) or back (dir -1) from the cursor.
local function jump(dir)
	local win = vim.api.nvim_get_current_win()
	local buf = vim.api.nvim_win_get_buf(win)
	local stops = M.stops(M.parse(vim.api.nvim_buf_get_lines(buf, 0, -1, false)))
	local row = vim.api.nvim_win_get_cursor(win)[1]
	local target
	for _ = 1, vim.v.count1 do
		local found
		for k = (dir > 0 and 1 or #stops), (dir > 0 and #stops or 1), dir do
			if (dir > 0 and stops[k] > row) or (dir < 0 and stops[k] < row) then
				found = stops[k]
				break
			end
		end
		if not found then
			break
		end
		row, target = found, found
	end
	if target then
		vim.cmd("normal! m'")
		vim.api.nvim_win_set_cursor(win, { target, 0 })
		vim.cmd("normal! zt")
	end
end

-- The context float, pinned top-right of the view and redrawn as the cursor
-- moves while it is open.
local function float_lines(ctx)
	if not ctx then
		return { "*Not on a turn.*" }
	end
	local out = { ctx.number and ("**You asked · point " .. ctx.number .. "**") or "**You asked**" }
	vim.list_extend(out, #ctx.prompt > 0 and ctx.prompt or { "*(no prompt text)*" })
	out[#out + 1] = ""
	out[#out + 1] = "**Artifacts**"
	if #ctx.artifacts == 0 then
		out[#out + 1] = "*none mentioned*"
	end
	for _, a in ipairs(ctx.artifacts) do
		out[#out + 1] = "- " .. a
	end
	return out
end

local function attach_float(buf)
	local state = { win = nil, fbuf = nil }
	local function close()
		if state.win and vim.api.nvim_win_is_valid(state.win) then
			vim.api.nvim_win_close(state.win, true)
		end
		state.win = nil
	end
	local function draw()
		local win = vim.fn.bufwinid(buf)
		if win == -1 then
			return close()
		end
		local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
		local text = float_lines(M.context(lines, vim.api.nvim_win_get_cursor(win)[1]))
		if not (state.fbuf and vim.api.nvim_buf_is_valid(state.fbuf)) then
			state.fbuf = vim.api.nvim_create_buf(false, true)
			vim.bo[state.fbuf].filetype = "markdown"
			vim.bo[state.fbuf].bufhidden = "hide"
		end
		vim.bo[state.fbuf].modifiable = true
		vim.api.nvim_buf_set_lines(state.fbuf, 0, -1, false, text)
		vim.bo[state.fbuf].modifiable = false
		local ww, wh = vim.api.nvim_win_get_width(win), vim.api.nvim_win_get_height(win)
		local width = math.max(20, math.min(72, ww - 4))
		local rows = 0
		for _, l in ipairs(text) do
			rows = rows + math.max(1, math.ceil(vim.fn.strdisplaywidth(l) / width))
		end
		local cfg = {
			relative = "win",
			win = win,
			anchor = "NE",
			row = 0,
			col = ww,
			width = width,
			height = math.max(1, math.min(rows, math.floor(wh / 2))),
			border = "rounded",
			title = " answer context ",
			focusable = false,
			style = "minimal",
		}
		if state.win and vim.api.nvim_win_is_valid(state.win) then
			vim.api.nvim_win_set_config(state.win, cfg)
		else
			state.win = vim.api.nvim_open_win(state.fbuf, false, cfg)
			vim.wo[state.win].wrap = true
			vim.wo[state.win].linebreak = true
		end
	end
	local function is_open()
		return state.win ~= nil and vim.api.nvim_win_is_valid(state.win)
	end
	vim.keymap.set("n", "K", function()
		if is_open() then
			close()
		else
			draw()
		end
	end, { buffer = buf, desc = "Toggle the answer's prompt and artifacts" })
	vim.api.nvim_create_autocmd({ "CursorMoved", "WinResized", "TextChanged" }, {
		buffer = buf,
		callback = function()
			if is_open() then
				draw()
			end
		end,
	})
	vim.api.nvim_create_autocmd("BufWipeout", { buffer = buf, once = true, callback = close })
	return { draw = draw, is_open = is_open, close = close }
end

-- Keymaps on the view: ]] / [[ between answers, K for the context float.
function M.navigation(buf)
	vim.keymap.set("n", "]]", function()
		jump(1)
	end, { buffer = buf, desc = "Next answer" })
	vim.keymap.set("n", "[[", function()
		jump(-1)
	end, { buffer = buf, desc = "Previous answer" })
	return attach_float(buf)
end

-- Returns the line number of the divider drawn, or nil.
local function render(buf, paths, unseen)
	local lines = {}
	for _, p in ipairs(paths) do
		vim.list_extend(lines, body(p))
	end
	local divider
	if unseen and unseen.ids and unseen.ids[1] then
		lines, divider = M.with_divider(lines, unseen.ids[1], unseen.count)
	end
	if #lines == 0 then
		lines = { "*Waiting for this session's first reply…*" }
	end
	-- Stay pinned to the bottom only if the cursor was already there.
	local wins = vim.fn.win_findbuf(buf)
	local was_bottom = {}
	for _, w in ipairs(wins) do
		was_bottom[w] = vim.api.nvim_win_get_cursor(w)[1] >= vim.api.nvim_buf_line_count(buf)
	end
	vim.bo[buf].modifiable = true
	vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
	vim.bo[buf].modifiable = false
	vim.bo[buf].modified = false
	for _, w in ipairs(wins) do
		if was_bottom[w] then
			pin_bottom(w, buf)
		end
	end
	return divider
end

-- opts.pane   — the Claude pane's tmux id (%N)
-- opts.script — path to claude-reply-log.sh
-- opts.unseen — { ids = { <prompt id>, … }, count = N }: the turns a `wb continue`
--               restart took from Jet's sight; the first id gets a divider and
--               the view opens there instead of at the bottom
function M.follow(opts)
	local buf = vim.api.nvim_get_current_buf()
	vim.bo[buf].buftype = "nofile"
	-- `nvim -R` marks the buffer readonly; it's rewritten in place, so only
	-- `modifiable` (toggled around each rewrite) guards it.
	vim.bo[buf].readonly = false
	vim.bo[buf].bufhidden = "wipe"
	vim.bo[buf].swapfile = false
	vim.bo[buf].filetype = "markdown"
	vim.api.nvim_buf_set_name(buf, "claude://replies/" .. opts.pane)
	vim.wo.wrap = true
	vim.wo.linebreak = true
	vim.keymap.set("n", "q", "<cmd>qa!<cr>", { buffer = buf, desc = "Close the reply log view" })
	local float = M.navigation(buf)

	local last_sig
	local rendered = false
	local landed = false
	local busy = false
	local timer = uv.new_timer()
	local function tick()
		if busy then
			return
		end
		busy = true
		-- pcall + timeout: a missing script or a hung chain must not leave busy set
		local started = pcall(vim.system, { opts.script, "chain", "--pane", opts.pane }, { text = true, timeout = 5000 }, function(res)
			vim.schedule(function()
				busy = false
				if not vim.api.nvim_buf_is_valid(buf) then
					return
				end
				local paths = vim.tbl_filter(function(l)
					return l ~= ""
				end, vim.split(res.stdout or "", "\n", { plain = true }))
				-- /clear: the pane's new session has no file yet; keep what is shown
				if #paths == 0 and rendered then
					return
				end
				local sig = signature(paths)
				if sig ~= last_sig then
					local first = last_sig == nil
					last_sig = sig
					rendered = #paths > 0
					local divider = render(buf, paths, opts.unseen)
					if float.is_open() then
						float.draw()
					end
					if first and not divider then
						pin_bottom(vim.api.nvim_get_current_win(), buf)
					end
					-- Open at the divider once; after that the view follows new turns
					-- only while the cursor is on the last line, as it always has.
					if divider and not landed then
						landed = true
						local win = vim.api.nvim_get_current_win()
						vim.api.nvim_win_set_cursor(win, { divider, 0 })
						vim.api.nvim_win_call(win, function()
							vim.cmd("normal! zt")
						end)
					end
				end
			end)
		end)
		if not started then
			busy = false
		end
	end
	timer:start(0, 1000, vim.schedule_wrap(tick))
	vim.api.nvim_create_autocmd("BufWipeout", {
		buffer = buf,
		once = true,
		callback = function()
			timer:stop()
			timer:close()
		end,
	})
end

return M
