-- Hyprland puts up a stand-in monitor named FALLBACK while no real one is
-- connected: every time the screen turns off, on a display that drops its link
-- when it sleeps. Omarchy's default/hypr/monitor-workspaces.lua takes it for a
-- real monitor and renumbers the workspaces into its block. The display then
-- comes back on a new workspace 1, so the old 1 returns as 2, 2 as 3 and so on.
-- Without FALLBACK in the monitor list, workspaces keep their numbers.
-- Load this before Omarchy's defaults.
if _G.fallback_monitor_hidden then
  return
end
_G.fallback_monitor_hidden = true

local get_monitors = hl.get_monitors
hl.get_monitors = function(...)
  local monitors = {}
  for _, monitor in ipairs(get_monitors(...)) do
    if monitor.name ~= "FALLBACK" then
      monitors[#monitors + 1] = monitor
    end
  end
  return monitors
end
