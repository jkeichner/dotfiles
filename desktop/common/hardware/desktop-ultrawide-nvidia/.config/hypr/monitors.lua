ultrawide_oled = true
-- Personal ultrawide monitor profile.
hl.env("GDK_SCALE", "1")
hl.monitor({ output = "desc:Microstep MAG 341C OLED 0x01010101", mode = "3440x1440@174.96", position = "0x0", scale = 1, bitdepth = 10 })

hl.config({
  general = {
    gaps_in = 2,
    gaps_out = 2,
    border_size = 1,
    layout = "dwindle",
  },
  dwindle = {
    preserve_split = true,
    force_split = 2,
  },
})

hl.workspace_rule({
  workspace = "w[t1]",
  gaps_out = { top = 2, right = 343, bottom = 2, left = 343 },
})

-- Single tiled window on the ultrawide, excluding the 22 px top bar.
hl.workspace_rule({
  workspace = "r[3-3] w[t1]",
  gaps_out = { top = 2, right = 464, bottom = 2, left = 464 },
})
hl.workspace_rule({
  workspace = "r[4-4] w[t1]",
  gaps_out = { top = 2, right = 687, bottom = 2, left = 687 },
})
