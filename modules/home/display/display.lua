-- The screens as picked on the settings window's Display page: what
-- Hyprland does of it. `command` is succubi-display (default.nix, next to
-- this), which has what's saved and what's being tried, and which calls
-- this back by the name home/hyprland.nix gives it, succubi_display.
return function(command)
  local self = {}
  -- How long there is to say it's fine. The page counts down the same
  -- (SuccubiDisplay.qml).
  local seconds = 15
  local going_back

  local function use(which)
    local lines = io.popen(command .. " " .. which)
    if not lines then return end
    for line in lines:lines() do
      local output, mode, position, scale, transform = line:match("^(%S+) (%S+) (%S+) (%S+) (%d)$")
      if output then
        hl.monitor({
          output = output,
          mode = mode,
          position = position,
          scale = tonumber(scale),
          transform = tonumber(transform),
        })
      end
    end
    lines:close()
  end

  function self.keep()
    if going_back then going_back:set_enabled(false) end
    going_back = nil
  end

  function self.try()
    self.keep()
    -- The way back first, whatever becomes of the rest.
    going_back = hl.timer(function()
      going_back = nil
      hl.exec_cmd(command .. " revert")
    end, { timeout = seconds * 1000, type = "oneshot" })
    use("trying")
  end

  use("load")
  return self
end
