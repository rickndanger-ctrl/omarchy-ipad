-- Omarchy iPad Edition (v3) — Hyprland 0.57+ pure-Lua configuration
-- Tuned for UTM v5.0.9+ Apple Metal (virtio-gpu-gl-pci) + Magic Keyboard

hl.env("XCURSOR_SIZE", "24")
hl.env("HYPRCURSOR_SIZE", "24")
hl.env("GDK_BACKEND", "wayland,x11,*")
hl.env("QT_QPA_PLATFORM", "wayland;xcb")
hl.env("QT_QPA_PLATFORMTHEME", "qtengine")
hl.env("MOZ_ENABLE_WAYLAND", "1")
hl.env("ELECTRON_OZONE_PLATFORM_HINT", "wayland")
hl.env("OZONE_PLATFORM", "wayland")
hl.env("XDG_SESSION_TYPE", "wayland")
hl.env("XDG_CURRENT_DESKTOP", "Hyprland")
hl.env("XDG_SESSION_DESKTOP", "Hyprland")
hl.env("OMARCHY_PATH", "/usr/share/omarchy")
hl.env("PATH", "/usr/share/omarchy/bin:/usr/local/bin:/usr/bin:/bin")
hl.env("GDK_SCALE", "1")

-- DynamicResolution edge-to-edge sizing for iPad UTM viewport
hl.monitor({ output = "Virtual-1", mode = "preferred", position = "auto", scale = "1" })
hl.monitor({ output = "", mode = "preferred", position = "auto", scale = "1" })

hl.config({
  general = { gaps_in = 5, gaps_out = 10, border_size = 2, allow_tearing = false, layout = "dwindle" },
  decoration = { rounding = 0, shadow = { enabled = false }, blur = { enabled = false } },
  animations = { enabled = false },
  misc = { vrr = 0, disable_hyprland_logo = true, disable_splash_rendering = true, force_default_wallpaper = 0 },
  debug = { vfr = true },
  render = { direct_scanout = 1 },
  cursor = { hide_on_touch = true, no_hardware_cursors = true },
  xwayland = { enabled = false },
  ecosystem = { no_update_news = true, no_donation_nag = true },
  input = {
    kb_options = "caps:escape",
    follow_mouse = 1,
    touchpad = {
      natural_scroll = true,
    },
  },
})

hl.window_rule({
  name   = "omarchy-ipad-float",
  match  = { class = "^omarchy-ipad-float$" },
  float  = true,
  center = true,
  size   = "640 420",
})

local agents_cmd = "foot --app-id=omarchy-ipad-float -e /usr/local/bin/omarchy-ipad-agents"

-- Primary Apple Magic Keyboard (Option = ALT) bindings
hl.bind("ALT + RETURN", hl.dsp.exec_cmd("omarchy-launch-terminal"), { description = "Terminal" })
hl.bind("ALT + SPACE",  hl.dsp.exec_cmd("omarchy-menu toggle root"), { description = "Omarchy menu" })
hl.bind("ALT + A",      hl.dsp.exec_cmd(agents_cmd), { description = "AI Agents picker" })
hl.bind("ALT + B",      hl.dsp.exec_cmd("omarchy-launch-browser"), { description = "Browser" })
hl.bind("ALT + R",      hl.dsp.exec_cmd("/usr/local/bin/omarchy-ipad-record"), { description = "Screen record" })
hl.bind("ALT + S",      hl.dsp.exec_cmd("omarchy-capture-screenshot"), { description = "Screenshot" })
hl.bind("ALT + W",      hl.dsp.window.close(), { description = "Close window" })
hl.bind("ALT + F",      hl.dsp.window.fullscreen({ mode = "fullscreen", action = "toggle" }), { description = "Fullscreen" })
hl.bind("ALT + K",      hl.dsp.exec_cmd("omarchy-menu toggle learn.keybindings"), { description = "Keybindings" })

hl.bind("ALT + left",   hl.dsp.focus({ direction = "left" }),  { description = "Focus left" })
hl.bind("ALT + right",  hl.dsp.focus({ direction = "right" }), { description = "Focus right" })
hl.bind("ALT + up",     hl.dsp.focus({ direction = "up" }),    { description = "Focus up" })
hl.bind("ALT + down",   hl.dsp.focus({ direction = "down" }),  { description = "Focus down" })

hl.bind("ALT + SHIFT + left",  hl.dsp.exec_cmd("hyprctl dispatch movewindow l"), { description = "Move window left" })
hl.bind("ALT + SHIFT + right", hl.dsp.exec_cmd("hyprctl dispatch movewindow r"), { description = "Move window right" })
hl.bind("ALT + SHIFT + up",    hl.dsp.exec_cmd("hyprctl dispatch movewindow u"), { description = "Move window up" })
hl.bind("ALT + SHIFT + down",  hl.dsp.exec_cmd("hyprctl dispatch movewindow d"), { description = "Move window down" })

-- SUPER mirrors
hl.bind("SUPER + RETURN", hl.dsp.exec_cmd("omarchy-launch-terminal"), { description = "Terminal" })
hl.bind("SUPER + SPACE",  hl.dsp.exec_cmd("omarchy-menu toggle root"), { description = "Omarchy menu" })
hl.bind("SUPER + A",      hl.dsp.exec_cmd(agents_cmd), { description = "AI Agents picker" })
hl.bind("SUPER + B",      hl.dsp.exec_cmd("omarchy-launch-browser"), { description = "Browser" })
hl.bind("SUPER + R",      hl.dsp.exec_cmd("/usr/local/bin/omarchy-ipad-record"), { description = "Screen record" })
hl.bind("SUPER + S",      hl.dsp.exec_cmd("omarchy-capture-screenshot"), { description = "Screenshot" })
hl.bind("SUPER + W",      hl.dsp.window.close(), { description = "Close window" })
hl.bind("SUPER + F",      hl.dsp.window.fullscreen({ mode = "fullscreen", action = "toggle" }), { description = "Fullscreen" })
hl.bind("SUPER + K",      hl.dsp.exec_cmd("omarchy-menu toggle learn.keybindings"), { description = "Keybindings" })

hl.bind("SUPER + left",   hl.dsp.focus({ direction = "left" }),  { description = "Focus left" })
hl.bind("SUPER + right",  hl.dsp.focus({ direction = "right" }), { description = "Focus right" })
hl.bind("SUPER + up",     hl.dsp.focus({ direction = "up" }),    { description = "Focus up" })
hl.bind("SUPER + down",   hl.dsp.focus({ direction = "down" }),  { description = "Focus down" })

hl.bind("SUPER + SHIFT + left",  hl.dsp.exec_cmd("hyprctl dispatch movewindow l"), { description = "Move window left" })
hl.bind("SUPER + SHIFT + right", hl.dsp.exec_cmd("hyprctl dispatch movewindow r"), { description = "Move window right" })
hl.bind("SUPER + SHIFT + up",    hl.dsp.exec_cmd("hyprctl dispatch movewindow u"), { description = "Move window up" })
hl.bind("SUPER + SHIFT + down",  hl.dsp.exec_cmd("hyprctl dispatch movewindow d"), { description = "Move window down" })

for i = 1, 5 do
  hl.bind("ALT + " .. i,         hl.dsp.focus({ workspace = tostring(i) }),       { description = "Workspace " .. i })
  hl.bind("ALT + SHIFT + " .. i, hl.dsp.window.move({ workspace = tostring(i) }), { description = "Move to workspace " .. i })
  hl.bind("SUPER + " .. i,         hl.dsp.focus({ workspace = tostring(i) }),       { description = "Workspace " .. i })
  hl.bind("SUPER + SHIFT + " .. i, hl.dsp.window.move({ workspace = tostring(i) }), { description = "Move to workspace " .. i })
end

hl.on("hyprland.start", function()
  hl.exec_cmd("dbus-update-activation-environment --systemd --all; uwsm finalize WAYLAND_DISPLAY HYPRLAND_INSTANCE_SIGNATURE XDG_CURRENT_DESKTOP >/dev/null 2>&1 || true")
  hl.exec_cmd("spice-vdagent >/dev/null 2>&1 || true")
  hl.exec_cmd("omarchy-launch-shell")
end)
