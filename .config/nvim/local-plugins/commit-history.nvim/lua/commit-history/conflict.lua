local M = {}

local function slice(lines, from, to)
  local out = {}
  for i = from, to do
    out[#out + 1] = lines[i]
  end
  return out
end

local function trim_label(s)
  s = vim.trim(s or "")
  return s ~= "" and s or nil
end

local function is_marker(line, ch, len)
  if #line < len then
    return nil
  end
  for i = 1, len do
    if line:byte(i) ~= ch then
      return nil
    end
  end
  local next_b = line:byte(len + 1)
  if next_b and next_b ~= 32 and next_b ~= 9 then
    return nil
  end
  return line:sub(len + 1)
end

local function parse_jj_block(lines, open_lnum, close_lnum, len, first_sub)
  local sections = {}
  local i = first_sub
  while i < close_lnum do
    local line = lines[i]
    local rest_plus = is_marker(line, 43, len)
    local rest_minus = not rest_plus and is_marker(line, 45, len)
    local rest_pct = not (rest_plus or rest_minus) and is_marker(line, 37, len)
    if rest_plus or rest_minus or rest_pct then
      local kind = rest_plus and "+" or (rest_minus and "-" or "%")
      local label = trim_label(rest_plus or rest_minus or rest_pct)
      local start = i + 1
      if kind == "%" and start < close_lnum then
        local rest_bs = is_marker(lines[start], 92, len)
        if rest_bs then
          local to_label = trim_label(rest_bs)
          if to_label then
            label = to_label:gsub("^to:%s*", "")
          end
          start = start + 1
        end
      end
      local j = start
      while j < close_lnum do
        local l = lines[j]
        if is_marker(l, 43, len) or is_marker(l, 45, len) or is_marker(l, 37, len) then
          break
        end
        j = j + 1
      end
      sections[#sections + 1] = { kind = kind, label = label, header = i, start = start, stop = j - 1 }
      i = j
    else
      i = i + 1
    end
  end

  local sides, side_labels = {}, {}
  local base, base_label
  local has_base = false
  local markers = { open_lnum, close_lnum }

  for _, sec in ipairs(sections) do
    markers[#markers + 1] = sec.header
    if sec.header + 1 == sec.start - 1 then
      markers[#markers + 1] = sec.header + 1
    end
    if sec.kind == "+" then
      sides[#sides + 1] = slice(lines, sec.start, sec.stop)
      side_labels[#sides] = sec.label
    elseif sec.kind == "-" then
      if not has_base then
        base = slice(lines, sec.start, sec.stop)
        base_label = sec.label
        has_base = true
      end
    elseif sec.kind == "%" then
      local d_base, d_side = {}, {}
      for k = sec.start, sec.stop do
        local dl = lines[k]
        local prefix = dl:sub(1, 1)
        local body = dl:sub(2)
        if prefix == "-" then
          d_base[#d_base + 1] = body
        elseif prefix == "+" then
          d_side[#d_side + 1] = body
        elseif prefix == " " then
          d_base[#d_base + 1] = body
          d_side[#d_side + 1] = body
        else
          d_base[#d_base + 1] = dl
          d_side[#d_side + 1] = dl
        end
      end
      sides[#sides + 1] = d_side
      side_labels[#sides] = sec.label
      if not has_base then
        base = d_base
        if sec.header then
          local from_rest = is_marker(lines[sec.header], 37, len)
          local from_lbl = trim_label(from_rest)
          if from_lbl then
            base_label = from_lbl:gsub("^diff from:%s*", "")
          end
        end
        has_base = true
      end
    end
  end

  local extra = {}
  for k = 3, #sides do
    extra[#extra + 1] = sides[k]
  end

  return {
    first = open_lnum,
    last = close_lnum,
    ours = sides[1] or {},
    base = has_base and (base or {}) or nil,
    theirs = sides[2] or {},
    extra_sides = extra,
    has_base = has_base,
    ours_label = side_labels[1],
    base_label = base_label,
    theirs_label = side_labels[2],
    markers = markers,
  }
end

local function parse_git_block(lines, open_lnum, close_lnum, len, open_rest, close_rest)
  local pipe_lnum, eq_lnum, base_rest
  for i = open_lnum + 1, close_lnum - 1 do
    local l = lines[i]
    if not pipe_lnum and not eq_lnum then
      local rp = is_marker(l, 124, len)
      if rp then
        pipe_lnum = i
        base_rest = rp
      end
    end
    if not eq_lnum then
      local re = is_marker(l, 61, len)
      if re then
        eq_lnum = i
      end
    end
  end
  if not eq_lnum then
    return nil
  end
  local ours_end = (pipe_lnum or eq_lnum) - 1
  local ours = slice(lines, open_lnum + 1, ours_end)
  local base, has_base = nil, false
  if pipe_lnum and pipe_lnum < eq_lnum then
    base = slice(lines, pipe_lnum + 1, eq_lnum - 1)
    has_base = true
  end
  local theirs = slice(lines, eq_lnum + 1, close_lnum - 1)
  local markers = { open_lnum, eq_lnum, close_lnum }
  if pipe_lnum then
    markers[#markers + 1] = pipe_lnum
  end
  return {
    first = open_lnum,
    last = close_lnum,
    ours = ours,
    base = base,
    theirs = theirs,
    extra_sides = {},
    has_base = has_base,
    ours_label = trim_label(open_rest),
    base_label = trim_label(base_rest),
    theirs_label = trim_label(close_rest),
    markers = markers,
  }
end

function M.parse(lines, cursor_lnum)
  local conflicts = {}
  local n = #lines
  local i = 1
  while i <= n do
    local lt = lines[i]:match("^(<<<<<<<+)")
    local open_rest = lt and is_marker(lines[i], 60, #lt)
    if lt and open_rest then
      local len = #lt
      local close_lnum, close_rest, jj_sub
      for j = i + 1, n do
        local l = lines[j]
        if is_marker(l, 60, len) then
          break
        end
        if not jj_sub and (is_marker(l, 43, len) or is_marker(l, 45, len) or is_marker(l, 37, len)) then
          jj_sub = j
        end
        local rg = is_marker(l, 62, len)
        if rg then
          close_lnum = j
          close_rest = rg
          break
        end
      end
      if close_lnum then
        local block
        if jj_sub then
          block = parse_jj_block(lines, i, close_lnum, len, jj_sub)
        else
          block = parse_git_block(lines, i, close_lnum, len, open_rest, close_rest)
        end
        if block then
          conflicts[#conflicts + 1] = block
          i = close_lnum + 1
        else
          i = i + 1
        end
      else
        i = i + 1
      end
    else
      i = i + 1
    end
  end

  local cur, cur_idx = nil, 0
  if cursor_lnum then
    for idx, c in ipairs(conflicts) do
      if cursor_lnum >= c.first and cursor_lnum <= c.last then
        cur = c
        cur_idx = idx
        break
      elseif cursor_lnum > c.last then
        cur_idx = idx
      end
    end
  end
  return conflicts, cur, cur_idx
end

function M.next_index(conflicts, cursor_lnum, delta)
  local count = #conflicts
  if count == 0 then
    return nil
  end
  local inside, after = nil, 0
  for idx, c in ipairs(conflicts) do
    if cursor_lnum >= c.first and cursor_lnum <= c.last then
      inside = idx
      break
    elseif cursor_lnum > c.last then
      after = idx
    end
  end
  if inside then
    return (inside - 1 + delta) % count + 1
  end
  if delta > 0 then
    return (after + delta - 1) % count + 1
  end
  return (after + delta) % count + 1
end

local function infer_base_from_full(target_conflict, all_conflicts, local_lines, base_full)
  if #base_full == 0 then
    return {}
  end
  local ours_doc = {}
  local span_start, span_count
  local pos = 1
  for _, c in ipairs(all_conflicts) do
    for k = pos, c.first - 1 do
      ours_doc[#ours_doc + 1] = local_lines[k]
    end
    if c.first == target_conflict.first then
      span_start = #ours_doc + 1
      span_count = #c.ours
    end
    for _, l in ipairs(c.ours) do
      ours_doc[#ours_doc + 1] = l
    end
    pos = c.last + 1
  end
  for k = pos, #local_lines do
    ours_doc[#ours_doc + 1] = local_lines[k]
  end
  if not span_start then
    return nil
  end
  local a_str = #ours_doc > 0 and (table.concat(ours_doc, "\n") .. "\n") or ""
  local b_str = table.concat(base_full, "\n") .. "\n"
  local hunks = vim.diff(a_str, b_str, { result_type = "indices" })
  local span_end = span_start + span_count - 1
  local offset = 0
  local b_from, b_to
  for _, h in ipairs(hunks) do
    local sa, ca, sb, cb = h[1], h[2], h[3], h[4]
    local a_lo = ca == 0 and (sa + 1) or sa
    local a_hi = ca == 0 and sa or (sa + ca - 1)
    if not b_from then
      if span_count == 0 then
        if ca == 0 and sa == span_start - 1 then
          return slice(base_full, sb, sb + cb - 1)
        elseif span_start <= a_lo then
          local line_b = span_start + offset
          return cb > 0 and span_start == a_lo and slice(base_full, sb, sb + cb - 1) or {}
        end
      else
        if span_start < a_lo then
          b_from = span_start + offset
        elseif span_start <= a_hi then
          b_from = cb == 0 and (sb + 1) or sb
        end
      end
    end
    if b_from and not b_to then
      if span_end < a_lo then
        b_to = span_end + offset
        break
      elseif span_end <= a_hi then
        b_to = cb == 0 and sb or (sb + cb - 1)
        break
      end
    end
    offset = offset + (cb - ca)
  end
  if span_count == 0 then
    return {}
  end
  b_from = b_from or (span_start + offset)
  b_to = b_to or (span_end + offset)
  if b_to < b_from then
    return {}
  end
  return slice(base_full, math.max(1, b_from), math.min(#base_full, b_to))
end

function M.choose_lines(cur, target, base_full, all_conflicts, local_lines)
  if target == "ours" then
    return vim.list_slice(cur.ours)
  elseif target == "theirs" then
    return vim.list_slice(cur.theirs)
  elseif target == "none" then
    return {}
  elseif target == "all" then
    local out = vim.list_slice(cur.ours)
    vim.list_extend(out, cur.theirs)
    for _, side in ipairs(cur.extra_sides or {}) do
      vim.list_extend(out, side)
    end
    return out
  elseif target == "base" then
    if cur.has_base then
      return vim.list_slice(cur.base or {})
    end
    if base_full then
      return infer_base_from_full(cur, all_conflicts or { cur }, local_lines or {}, base_full)
    end
    return nil
  end
  return {}
end

function M.split_snapshot(data)
  if data:sub(1, 8000):find("\0", 1, true) then
    return nil, "binary"
  end
  if data:find("\r\n", 1, true) then
    data = data:gsub("\r\n", "\n")
  end
  local lines = vim.split(data, "\n", { plain = true })
  if lines[#lines] == "" then
    lines[#lines] = nil
  end
  local conflicts = M.parse(lines)
  local ours, base, theirs = {}, {}, {}
  local ours_label, base_label, theirs_label
  local pos = 1
  for _, c in ipairs(conflicts) do
    for k = pos, c.first - 1 do
      local l = lines[k]
      ours[#ours + 1] = l
      base[#base + 1] = l
      theirs[#theirs + 1] = l
    end
    vim.list_extend(ours, c.ours)
    vim.list_extend(base, c.base or {})
    vim.list_extend(theirs, c.theirs)
    ours_label = ours_label or c.ours_label
    base_label = base_label or c.base_label
    theirs_label = theirs_label or c.theirs_label
    pos = c.last + 1
  end
  for k = pos, #lines do
    local l = lines[k]
    ours[#ours + 1] = l
    base[#base + 1] = l
    theirs[#theirs + 1] = l
  end
  return {
    ours = ours,
    base = base,
    theirs = theirs,
    ours_label = ours_label,
    base_label = base_label,
    theirs_label = theirs_label,
  }
end

return M
