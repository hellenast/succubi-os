-- Windows that lie over each other, as on Windows: every one floats, has a
-- title bar (the hyprbars plugin) with minimise, maximise and close, and
-- Alt+Tab goes between them. Loaded by Hyprland's config at every
-- (re)load (home/hyprland.nix), with `floating` as `succubi-windows` has
-- it saved; with tiles, all it does is put back what this once floated.
--
-- Hyprland starts this over at every reload, and a reload comes with every
-- change of wallpaper. So nothing that has to last is kept in here: it's
-- on the windows.
--   tag succubi-floated       a window that would be a tile, floated here
--   tag succubi-was_X_Y_W_H   where a maximised or snapped window was
--   workspace special:minimised-N    minimised, and from workspace N
-- The bar's list of minimised windows reads that last one
-- (home/caelestia-windows/SuccubiWindows.qml).
return function(options)
  local floated = "succubi-floated"
  local was = "succubi-was"
  local minimised = "special:minimised-"
  local bar_height = 32
  local dsp = hl.dsp
  local self = {}

  local function run(action) hl.dispatch(action) end

  -- --- What a window says of itself ---

  local function tags(w)
    local found = {}
    local all = w.tags
    if type(all) == "string" then all = { all } end
    -- (A tag a rule gave ends in an asterisk.)
    for _, tag in pairs(all or {}) do found[#found + 1] = (tostring(tag):gsub("%*$", "")) end
    return found
  end
  local function tagged(w, name)
    for _, tag in ipairs(tags(w)) do if tag == name then return true end end
    return false
  end
  local function tag(w, change) run(dsp.window.tag({ tag = change, window = w })) end

  local function place(w)
    return { x = w.at.x, y = w.at.y, w = w.size.x, h = w.size.y }
  end
  -- Where it was before it was maximised or snapped, and the tag that says
  -- so.
  local function old_place(w)
    for _, name in ipairs(tags(w)) do
      local x, y, width, height = name:match("^" .. was:gsub("%-", "%%-") .. "_(%-?%d+)_(%-?%d+)_(%d+)_(%d+)$")
      if x then return { x = tonumber(x), y = tonumber(y), w = tonumber(width), h = tonumber(height) }, name end
    end
  end

  local function home_of(w)
    return w.workspace and w.workspace.name:match("^" .. minimised:gsub("%-", "%%-") .. "(.+)$")
  end
  local function name_of(workspace)
    return workspace.name
  end
  -- A workspace by its name, as Hyprland takes it.
  local function selector(name)
    return name:match("^%d+$") and name or (name:match("^special:") and name or "name:" .. name)
  end

  -- A click on a button of the title bar, or a key, is for the window in
  -- use.
  local function in_use(w)
    return w or hl.get_active_window()
  end

  -- --- Where a window can go ---

  local function whole(n) return math.floor(n + 0.5) end

  -- The part of the screen that's for windows: without the bar and the
  -- shell's frame. A side is "full", "left" or "right"; what comes back is
  -- the window's own box, under its title bar.
  local function area(w, side, m)
    m = m or w.monitor or hl.get_active_monitor()
    local reserved = m.reserved
    local border = tonumber(hl.get_config("general.border_size")) or 1
    local gap = 4 + border
    local x = m.x + (reserved.left or 0) + gap
    local y = m.y + (reserved.top or 0) + gap
    local width = m.width / m.scale - (reserved.left or 0) - (reserved.right or 0) - 2 * gap
    local height = m.height / m.scale - (reserved.top or 0) - (reserved.bottom or 0) - 2 * gap
    if m.transform % 2 == 1 then
      width = m.height / m.scale - (reserved.left or 0) - (reserved.right or 0) - 2 * gap
      height = m.width / m.scale - (reserved.top or 0) - (reserved.bottom or 0) - 2 * gap
    end
    local bar = self.has_bar(w) and bar_height or 0
    local half = (width - gap) / 2
    if side == "right" then x = x + half + gap end
    if side ~= "full" then width = half end
    return { x = whole(x), y = whole(y + bar), w = whole(width), h = whole(height - bar) }
  end

  local function same(a, b)
    return math.abs(a.x - b.x) < 3 and math.abs(a.y - b.y) < 3 and math.abs(a.w - b.w) < 3 and math.abs(a.h - b.h) < 3
  end

  local function put(w, box)
    run(dsp.window.resize({ x = box.w, y = box.h, relative = false, window = w }))
    run(dsp.window.move({ x = box.x, y = box.y, relative = false, window = w }))
  end

  -- The side a window was put on, if it's still there: one that has been
  -- dragged away or resized since isn't, and its old place is no longer
  -- worth going back to.
  local function side_of(w)
    local old, name = old_place(w)
    if not old then return nil end
    for _, side in ipairs({ "full", "left", "right" }) do
      if same(place(w), area(w, side)) then return side end
    end
    tag(w, "-" .. name)
    return nil
  end

  local function go_back(w)
    local old, name = old_place(w)
    if not old then return end
    tag(w, "-" .. name)
    put(w, old)
  end

  -- `from` is where it goes back to, if that isn't where it is now, and `m`
  -- the monitor, if it isn't the one it's on.
  local function send_to(w, side, from, m)
    if from or not side_of(w) then
      local p = from or place(w)
      tag(w, ("+%s_%d_%d_%d_%d"):format(was, whole(p.x), whole(p.y), whole(p.w), whole(p.h)))
    end
    put(w, area(w, side, m))
    run(dsp.window.alter_zorder({ mode = "top", window = w }))
  end

  -- --- What the buttons and the keys do ---

  function self.close(w)
    w = in_use(w)
    if w then run(dsp.window.close({ window = w })) end
  end

  function self.maximise(w)
    w = in_use(w)
    if not w or not w.floating then return end
    if side_of(w) == "full" then go_back(w) else send_to(w, "full") end
  end

  function self.snap(side)
    local w = in_use()
    if w and w.floating then send_to(w, side) end
  end

  -- Super and the down arrow, as on Windows: back from maximised or half
  -- the screen, and minimised from there.
  function self.lower()
    local w = in_use()
    if not w then return end
    if side_of(w) then go_back(w) else self.minimise(w) end
  end

  -- The windows of a workspace, the one used last first.
  local function by_use(workspace)
    local found = {}
    for _, w in ipairs(hl.get_windows()) do
      if w.mapped and w.workspace and (w.workspace.name == workspace or home_of(w) == workspace) then found[#found + 1] = w end
    end
    table.sort(found, function(a, b) return a.focus_history_id < b.focus_history_id end)
    return found
  end

  local function use(w)
    run(dsp.focus({ window = w }))
    run(dsp.window.alter_zorder({ mode = "top", window = w }))
  end

  function self.minimise(w)
    w = in_use(w)
    if not w or not w.workspace or home_of(w) then return end
    local workspace = name_of(w.workspace)
    if w.pinned then run(dsp.window.pin({ action = "off", window = w })) end
    run(dsp.window.move({ workspace = minimised .. workspace, follow = false, window = w }))
    -- The one under it is next, unless all of them are minimised.
    for _, other in ipairs(by_use(workspace)) do
      if other.address ~= w.address and not home_of(other) then return use(other) end
    end
  end

  -- Back where it was. `address` as the shell and hyprctl have it, or a
  -- window.
  function self.restore(address)
    local w = type(address) == "string" and hl.get_window("address:" .. address) or address
    if not w then return end
    local home = home_of(w)
    if home then run(dsp.window.move({ workspace = selector(home), follow = false, window = w })) end
    use(w)
  end

  -- --- Alt+Tab ---
  --
  -- As on Windows: the windows of this workspace, the last used first,
  -- the minimised ones too; each Tab goes one further, and letting go of
  -- Alt goes to the one it's at. The list is made once, at the first Tab.
  -- The shell shows it (home/caelestia-windows/WindowSwitcher.qml), told
  -- by an event of ours; going to the window doesn't wait for it.
  local list, at, held

  local function tell()
    local addresses = {}
    for _, w in ipairs(list or {}) do addresses[#addresses + 1] = w.address end
    run(dsp.event("succubi-switcher " .. (at or 0) .. " " .. table.concat(addresses, ",")))
  end

  local function let_go()
    held:set_enabled(false)
    local chosen = list and list[at]
    list, at = nil, nil
    tell()
    if chosen and hl.get_window("address:" .. chosen.address) then self.restore(chosen.address) end
  end

  function self.switch(step)
    if not list then
      local workspace = hl.get_active_workspace()
      if not workspace then return end
      local found = by_use(name_of(workspace))
      if #found == 0 then return end
      -- With nothing in use (all minimised), the first is the one to go to.
      local active = hl.get_active_window()
      list, at = found, active and found[1].address == active.address and 1 or (step > 0 and 0 or 1)
      if held then held:set_enabled(true) else
        held = hl.timer(function()
          if list and not hl.is_key_down("Alt_L") and not hl.is_key_down("Alt_R") then let_go() end
        end, { timeout = 30, type = "repeat" })
      end
    end
    at = (at - 1 + step) % #list + 1
    tell()
  end

  -- --- Dragged to the side of the screen ---
  --
  -- As on Windows: let go of at the left or the right, corners included, a
  -- window gets that half; at the top, it's maximised. The shell shows
  -- where it would go meanwhile (home/caelestia-windows/SnapPreview.qml).
  -- The plugin says when a drag starts (on_drag, below); how it goes on is
  -- looked at from here until it's over.
  local dragging, watch

  -- The side the pointer is at, and the monitor. At the top it has to be
  -- pushed all the way: a window may well be put just under it.
  local function side_at_pointer()
    local pointer, m = hl.get_cursor_pos(), hl.get_monitor_at_cursor()
    if not pointer or not m then return end
    local all = area(nil, "full", m)
    if pointer.x < all.x + 20 then return "left", m end
    if pointer.x > all.x + all.w - 20 then return "right", m end
    if pointer.y < all.y + 4 then return "full", m end
    return nil, m
  end

  local function preview(w, side, m)
    if not side then return run(dsp.event("succubi-snap")) end
    local box = area(w, side, m)
    local bar = self.has_bar(w) and bar_height or 0
    run(dsp.event(("succubi-snap %s %d %d %d %d"):format(m.name, box.x - m.x, box.y - bar - m.y, box.w, box.h + bar)))
  end

  local function drop(w, side, m)
    local old, name = old_place(w)
    if name then tag(w, "-" .. name) end
    if side then return send_to(w, side, old or dragging.from, m) end
    -- Away from the side it was on, it has its own size again, still under
    -- the pointer.
    if not old then return end
    local now, pointer = place(w), hl.get_cursor_pos()
    for _, was_on in ipairs({ "full", "left", "right" }) do
      local box = area(w, was_on, dragging.monitor)
      if math.abs(now.w - box.w) < 3 and math.abs(now.h - box.h) < 3 then
        return put(w, { x = whole(pointer.x - old.w * (pointer.x - now.x) / now.w), y = now.y, w = old.w, h = old.h })
      end
    end
  end

  function self.drag()
    if dragging or not (hl.plugin.hyprbars and hl.plugin.hyprbars.dragged) then return end
    local address, right, down = hl.plugin.hyprbars.dragged()
    local w = address and hl.get_window("address:" .. address)
    if not w or not w.floating or (w.fullscreen or 0) > 0 then return end
    -- It has moved by the time this runs.
    local from = place(w)
    from.x, from.y = from.x - right, from.y - down
    dragging = { address = address, from = from, monitor = w.monitor }
    run(dsp.event("succubi-dragging yes"))
    if watch then return watch:set_enabled(true) end
    watch = hl.timer(function()
      if not dragging then return end
      local window = hl.get_window("address:" .. dragging.address)
      local side, m = side_at_pointer()
      if window and hl.plugin.hyprbars.dragged() == dragging.address then
        if side ~= dragging.side or (side and m.name ~= dragging.shown_on) then
          dragging.side, dragging.shown_on = side, m and m.name
          preview(window, side, m)
        end
        return
      end
      watch:set_enabled(false)
      if dragging.side then preview() end
      run(dsp.event("succubi-dragging"))
      if window then drop(window, side, m) end
      dragging = nil
    end, { timeout = 30, type = "repeat" })
  end

  -- --- Windows as they come ---

  -- How big one starts: as it asks, unless that's next to nothing or more
  -- than there is. In the middle, each a little further down and right
  -- than the last, so none hides another.
  local function first_place(w, count)
    local room = area(w, "full")
    local size = place(w)
    if size.w < room.w * 0.3 or size.h < room.h * 0.3 or size.w > room.w or size.h > room.h then
      size.w, size.h = room.w * 0.6, room.h * 0.7
    end
    local step = (count % 6) * 36
    put(w, {
      x = whole(math.min(room.x + (room.w - size.w) / 2 + step, room.x + room.w - size.w)),
      y = whole(math.min(room.y + (room.h - size.h) / 2 + step, room.y + room.h - size.h)),
      w = whole(size.w),
      h = whole(size.h),
    })
  end

  local function float(w, count)
    if w.floating or (w.fullscreen or 0) > 0 then return end
    tag(w, "+" .. floated)
    run(dsp.window.float({ action = "on", window = w }))
    first_place(hl.get_window("address:" .. w.address) or w, count)
  end

  local function float_all()
    for index, w in ipairs(hl.get_windows({ mapped = true })) do float(w, index - 1) end
  end

  -- Tiles again: what was minimised is back, and what was floated here is
  -- a tile. A dialog, or a window floated by hand, was never tagged.
  local function tile_all()
    for _, w in ipairs(hl.get_windows({ mapped = true })) do
      local home = home_of(w)
      if home then run(dsp.window.move({ workspace = selector(home), follow = false, window = w })) end
      local _, name = old_place(w)
      if name then tag(w, "-" .. name) end
      if tagged(w, floated) then
        tag(w, "-" .. floated)
        run(dsp.window.float({ action = "off", window = w }))
      end
    end
  end

  -- Windows with a title bar of their own, buttons and all: ours would be
  -- a second one. (Picture in picture has none to have.)
  local own_bar = {
    { class = "^(zen|zen-.*|firefox|librewolf|helium|chromium|chromium-browser|google-chrome|brave-browser|vivaldi.*)$" },
    { class = "^(org\\.gnome\\..*|com\\.github\\.maoschanz\\.drawing|io\\.github\\..*|steam|vesktop)$" },
    { title = "^Picture(-| )in(-| )[Pp]icture$" },
  }
  function self.has_bar(w)
    return w ~= nil and not tagged(w, "succubi-own-bar")
  end

  -- The title bars' plugin stays in Hyprland once it has been loaded, until
  -- the session ends: with tiles it's only turned off. Taken out, its code
  -- would stay in memory anyway, and what was left of it has crashed
  -- Hyprland, and so has another build put in its place, as an update
  -- brings. So the one that's in memory is the one that's used, and a new
  -- one comes with the next login.
  local function loaded()
    local found
    for line in io.lines("/proc/self/maps") do
      local path = line:match("(/nix/store/%S+/libhyprbars%.so)")
      if path == options.plugin then return path end
      found = path or found
    end
    return found
  end
  local plugin = loaded()

  if not options.floating then
    if plugin then
      hl.plugin.load(plugin)
      if hl.plugin.hyprbars then hl.config({ plugin = { hyprbars = { enabled = false } } }) end
    end
    hl.on("config.reloaded", tile_all)
    return self
  end

  -- --- With floating windows ---

  -- The plugin registers its settings as it loads, and has the config read
  -- again: the first time through there's nothing to set.
  hl.plugin.load(plugin or options.plugin)
  if hl.plugin.hyprbars then
    local scheme = require("scheme.current")
    local function colour(name, alpha) return "rgba(" .. scheme[name] .. (alpha or "ff") .. ")" end
    hl.config({ plugin = { hyprbars = {
      enabled = true,
      bar_height = bar_height,
      bar_color = colour("surfaceContainer"),
      col = { text = colour("onSurface") },
      bar_text_font = "Google Sans Flex",
      bar_text_size = 11,
      bar_text_align = "left",
      bar_part_of_window = true,
      bar_precedence_over_border = true,
      bar_padding = 12,
      bar_button_padding = 8,
      on_double_click = "hyprctl eval 'succubi_windows.maximise()'",
      -- (One from before it could: see loaded(), above.)
      on_drag = hl.plugin.hyprbars.dragged and "hyprctl eval 'succubi_windows.drag()'" or nil,
    } } })
    -- From the right.
    local function button(icon, action, background, foreground)
      hl.plugin.hyprbars.add_button({
        bg_color = colour(background),
        fg_color = colour(foreground),
        size = 20,
        icon = icon,
        action = "hyprctl eval 'succubi_windows." .. action .. "()'",
      })
    end
    button("✕", "close", "error", "onError")
    button("□", "maximise", "surfaceContainerHighest", "onSurface")
    button("–", "minimise", "surfaceContainerHighest", "onSurface")
    for _, match in ipairs(own_bar) do
      hl.window_rule({ match = match, tag = "+succubi-own-bar" })
    end
    hl.window_rule({ match = { tag = "succubi-own-bar" }, ["hyprbars:no_bar"] = true })
  end

  hl.config({
    general = {
      -- Resized from any edge, and next to an edge or another window it
      -- goes flush with it.
      resize_on_border = true,
      extend_border_grab_area = 12,
      snap = { enabled = true },
    },
    -- The window in use is the one clicked last, not the one the pointer
    -- is over: that would be typing into whatever lies under it.
    -- A window that closes gives the one used before it its turn, wherever
    -- the pointer is.
    input = { follow_mouse = 2, focus_on_close = 2 },
  })

  hl.on("config.reloaded", float_all)
  hl.on("window.open", function(w)
    if not w then return end
    float(w, #by_use(w.workspace and w.workspace.name or ""))
  end)
  -- An app's own minimise button, and its maximise button: the same as
  -- ours, so other windows can still lie over a maximised one.
  hl.on("window.minimize", function(w) self.minimise(w) end)
  hl.on("window.fullscreen", function(w)
    if not w then return end
    if w.fullscreen == 1 then
      run(dsp.window.fullscreen({ mode = "maximized", action = "unset", window = w }))
      self.maximise(w)
    else
      -- One that started out filling the screen, such as a game.
      float(w, 0)
    end
  end)
  -- Something else went to a minimised window: a notification that was
  -- clicked, an app that was started twice.
  hl.on("window.active", function(w)
    if w and home_of(w) then self.restore(w) end
  end)

  local function bind(keys, action, flags)
    hl.unbind(keys)
    hl.bind(keys, action, flags)
  end
  -- Not repeating: a key is held a quarter of a second before it repeats,
  -- and a Tab that takes that long would go one too far.
  bind("ALT + TAB", function() self.switch(1) end)
  bind("SHIFT + ALT + TAB", function() self.switch(-1) end)
  bind("SUPER + left", function() self.snap("left") end)
  bind("SUPER + right", function() self.snap("right") end)
  bind("SUPER + up", function() local w = in_use(); if w and w.floating then send_to(w, "full") end end)
  bind("SUPER + down", function() self.lower() end)
  bind("ALT + F4", function() self.close() end)

  return self
end
