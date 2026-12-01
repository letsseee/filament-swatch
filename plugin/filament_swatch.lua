-- Filament swatch card.
-- Adds a small printable card to the bed for the filament that is selected. The card shows the
-- filament's name and its nozzle and bed temperatures in raised text, has a stepped strip that
-- shows how see-through the filament is at 0.2 to 1.0 mm, and a hole for a keyring.
--
-- Plugins can't show error messages, so bad input is turned into sensible values, and if
-- something still goes wrong the message is put on the bed as a plate with raised text.

info = {
    id = "filament_swatch",
    type = "project.plugin",
    title = "Filament swatch card",
    menu = "Filament/Swatch card",
    params = {
        {name = "name", label = "Name on the card (blank = brand + material, e.g. Prusament PLA)", type = "string", default = ""},
        {name = "note", label = "Second line, e.g. the colour (optional)", type = "string", default = ""},
        {name = "width_mm", label = "Card width (mm)", type = "float", default = 75},
        {name = "height_mm", label = "Card height (mm)", type = "float", default = 40},
        {name = "text_mm", label = "Name text height (mm)", type = "float", default = 6},
        {name = "hole", label = "Keyring hole", type = "bool", default = true}
    }
}

local CARD_THICKNESS = 2.0               -- the main part of the card
local TEXT_DEPTH = 0.6                   -- how far the text stands up from the card
local STEPS = {0.2, 0.4, 0.6, 0.8, 1.0}  -- the see-through strip, thinnest on the left
local MARGIN = 3                         -- space between the text and the card's edge
local HOLE_RADIUS = 2.5                  -- a 5 mm keyring hole
local HOLE_WALL = 2.0                    -- card left around the hole
local MAX_CORNER_RADIUS = 3

-- Sizes of the other lines, compared with the name.
local NOTE_SCALE = 0.7
local TEMPS_SCALE = 0.75
local LINE_GAP = 0.35                    -- space above a line, as a share of its text height

local function log(msg)
    print("[Filament swatch] " .. msg)
end

local function clamp(value, low, high, fallback)
    value = tonumber(value)
    if value == nil or value ~= value then return fallback end -- value ~= value: NaN
    return math.max(low, math.min(high, value))
end

local function trim(text)
    if type(text) ~= "string" then return "" end
    return (text:gsub("^%s+", ""):gsub("%s+$", ""):gsub("%s+", " "))
end

---------------------------------------------------------------------------------------------
-- Reading the selected filament
---------------------------------------------------------------------------------------------

-- Reads a setting, or returns nil. A setting can come back as a single value or as a table
-- with one value per extruder.
local function read(box, key)
    if box == nil then return nil end
    local ok, value = pcall(function() return box:value(key) end)
    if not ok then
        log("cannot read " .. key .. ": " .. tostring(value))
        return nil
    end
    if type(value) == "table" then
        local _, first = next(value)
        value = first
    end
    return value
end

local function read_text(box, key)
    local value = read(box, key)
    if type(value) == "string" then return trim(value) end
    return ""
end

local function read_number(box, key)
    local value = read(box, key)
    if type(value) == "number" then return value end
    if type(value) == "string" then return tonumber(value) end
    if value ~= nil then
        local ok, abs = pcall(function() return value:get_abs_value(1) end)
        if ok and type(abs) == "number" then return abs end
    end
    return nil
end

-- "Prusament PLA @COREONE 0.4" -> "Prusament PLA". The part after "@" names the printer and
-- nozzle the preset is for, which doesn't belong on the card.
local function clean_preset_name(name)
    name = trim(name)
    name = name:gsub("%s*@.*$", "")
    return trim(name)
end

local function filament_name(box)
    -- The preset's own name ("Prusament PC Blend"), if PrusaSlicer ever lets plugins read it.
    -- In 3.0.0-alpha15 it doesn't: plugins see only the filament settings, so this fails and
    -- the card uses brand + material ("Prusament PC").
    local preset = clean_preset_name(read_text(box, "filament_settings_id"))
    if preset ~= "" then
        log("name from the preset: " .. preset)
        return preset
    end
    local vendor = read_text(box, "filament_vendor")
    local material = read_text(box, "filament_type")
    if vendor == "(Unknown)" then vendor = "" end
    if vendor == "Prusa Polymers" then vendor = "Prusament" end -- the brand Prusa Polymers sells under
    local name = trim(vendor .. " " .. material)
    log("name from brand and material: " .. name)
    return name
end

local function temperatures_line(box)
    local nozzle = read_number(box, "temperature")
    local bed = read_number(box, "bed_temperature")
    local parts = {}
    if nozzle and nozzle > 0 then
        parts[#parts + 1] = string.format("Nozzle %d\194\176C", math.floor(nozzle + 0.5)) -- \194\176 = degree sign
    end
    if bed and bed > 0 then
        parts[#parts + 1] = string.format("Bed %d\194\176C", math.floor(bed + 0.5))
    end
    return table.concat(parts, "   ")
end

---------------------------------------------------------------------------------------------
-- Shapes
---------------------------------------------------------------------------------------------

-- The API docs don't say where a cylinder's origin is, so place it by its bounding box.
local function cylinder_at(radius, height, cx, cy, z, volume_type)
    local mesh = api.make_cylinder(radius, height)
    local b = mesh:bounds()
    return {
        mesh = mesh,
        translate = {x = cx - (b.min_x + b.max_x) / 2, y = cy - (b.min_y + b.max_y) / 2, z = z - b.min_z},
        type = volume_type
    }
end

local function cube_at(w, h, t, x, y, z)
    local mesh = api.make_cube(w, h, t)
    local b = mesh:bounds()
    return {mesh = mesh, translate = {x = x - b.min_x, y = y - b.min_y, z = (z or 0) - b.min_z}}
end

-- A rectangle t thick with its lower left corner at (x, y). Corners listed in `round`
-- ("bl", "br", "tl", "tr") get radius r. Adds its parts to `out`.
local function rounded_rect(out, x, y, w, h, t, r, round)
    local any = false
    for _, c in pairs(round) do any = any or c end
    if not any or r <= 0 then
        out[#out + 1] = cube_at(w, h, t, x, y)
        return
    end
    -- A cross of two boxes, then each corner is either a round post or a small square.
    out[#out + 1] = cube_at(w, h - 2 * r, t, x, y + r)
    out[#out + 1] = cube_at(w - 2 * r, h, t, x + r, y)
    -- For each corner: the centre of its round post, and the lower left of its square.
    local corners = {
        bl = {x + r, y + r, x, y}, br = {x + w - r, y + r, x + w - r, y},
        tl = {x + r, y + h - r, x, y + h - r}, tr = {x + w - r, y + h - r, x + w - r, y + h - r}
    }
    for _, name in ipairs({"bl", "br", "tl", "tr"}) do
        local c = corners[name]
        if round[name] then
            out[#out + 1] = cylinder_at(r, t, c[1], c[2], 0)
        else
            out[#out + 1] = cube_at(r, r, t, c[3], c[4])
        end
    end
end

---------------------------------------------------------------------------------------------
-- Text
---------------------------------------------------------------------------------------------

local FONT = nil

local function emboss(text, height)
    -- Always pass a font: without one, emboss_text can crash PrusaSlicer.
    return api.emboss_text {font = FONT, text = text, depth = TEXT_DEPTH, line_height = height}
end

local function width_of(mesh)
    local b = mesh:bounds()
    return b.max_x - b.min_x
end

-- Splits "Prusament PETG Carbon Fiber" into two lines of about the same length.
local function split_in_two(text)
    local best, best_diff = nil, math.huge
    for i = 2, #text - 1 do
        if text:sub(i, i) == " " then
            local a, b = trim(text:sub(1, i - 1)), trim(text:sub(i + 1))
            local diff = math.abs(#a - #b)
            if a ~= "" and b ~= "" and diff < best_diff then best, best_diff = {a, b}, diff end
        end
    end
    return best
end

-- Works out the text height of every line so that all of them fit in avail_w x avail_h.
-- `lines` = {{text = ..., want = wanted height, w10 = width at 10 mm high}, ...}.
-- `slot` = how tall a line of text is, as a share of its text height.
local function fit(lines, avail_w, avail_h, slot)
    local total = 0
    for i, line in ipairs(lines) do
        local h = line.want
        if line.w10 > 0 then h = math.min(h, avail_w * 10 / line.w10) end
        line.h = h
        total = total + slot * h + (i > 1 and LINE_GAP * h or 0)
    end
    if total > avail_h then
        local s = avail_h / total
        for _, line in ipairs(lines) do line.h = line.h * s end
        total = avail_h
    end
    return total
end

local function smallest_name_height(lines)
    local h = math.huge
    for _, line in ipairs(lines) do
        if line.is_name then h = math.min(h, line.h) end
    end
    return h
end

---------------------------------------------------------------------------------------------
-- The card
---------------------------------------------------------------------------------------------

local function make_card(opts)
    local bed = api.project:current_bed()
    local box = bed:material_presets(0)

    FONT = api.get_default_font()
    if FONT == nil then error("PrusaSlicer has no font for the text.", 0) end

    -- Bad or missing numbers become sensible ones.
    local W = clamp(opts.width_mm, 50, 150, 75)
    local H = clamp(opts.height_mm, 25, 80, 40)
    local text_h = clamp(opts.text_mm, 2, 15, 6)
    local hole = opts.hole ~= false

    local name = trim(opts.name)
    if name == "" then name = filament_name(box) end
    if name == "" then name = "Filament" end
    local note = trim(opts.note)
    local temps = temperatures_line(box)

    local strip_h = clamp(H * 0.25, 6, 12, 10)
    local r = math.min(MAX_CORNER_RADIUS, W / 10, strip_h / 2)

    -- The card: a 2 mm body with the strip of thin steps along the bottom edge.
    local volumes = {}
    rounded_rect(volumes, 0, strip_h, W, H - strip_h, CARD_THICKNESS, r, {tl = true, tr = true})
    local step_w = W / #STEPS
    for i, t in ipairs(STEPS) do
        rounded_rect(volumes, (i - 1) * step_w, 0, step_w, strip_h, t, r,
            {bl = (i == 1), br = (i == #STEPS)})
    end

    -- The keyring hole, in the top left corner, through the whole card.
    local text_x0 = MARGIN + 1
    if hole then
        local c = HOLE_WALL + HOLE_RADIUS + 1
        volumes[#volumes + 1] = cylinder_at(HOLE_RADIUS, CARD_THICKNESS + TEXT_DEPTH + 2, c, H - c, -1,
            VolumeType.Negative)
        text_x0 = 2 * c + 1
    end

    -- The area the text has to stay in.
    local x0, x1 = text_x0, W - MARGIN - 1
    local y0, y1 = strip_h + MARGIN, H - MARGIN
    local avail_w, avail_h = x1 - x0, y1 - y0

    -- How tall a line is, and where its letters sit, measured on letters that reach up and down.
    local ref = emboss("Hgjy", 10):bounds()
    local slot = (ref.max_y - ref.min_y) / 10
    local ref_min = ref.min_y / 10

    local function measure(text) return width_of(emboss(text, 10)) end

    local function build(name_lines)
        local lines = {}
        for _, n in ipairs(name_lines) do
            lines[#lines + 1] = {text = n.text, want = text_h, w10 = n.w10, is_name = true}
        end
        if note ~= "" then lines[#lines + 1] = {text = note, want = text_h * NOTE_SCALE, w10 = measure(note)} end
        if temps ~= "" then lines[#lines + 1] = {text = temps, want = text_h * TEMPS_SCALE, w10 = measure(temps)} end
        local total = fit(lines, avail_w, avail_h, slot)
        return lines, total
    end

    -- A long name goes on two lines when that lets it be noticeably bigger.
    local lines, total = build({{text = name, w10 = measure(name)}})
    local halves = split_in_two(name)
    if halves then
        local lines2, total2 = build({{text = halves[1], w10 = measure(halves[1])},
                                      {text = halves[2], w10 = measure(halves[2])}})
        if smallest_name_height(lines2) > 1.15 * smallest_name_height(lines) then
            lines, total = lines2, total2
        end
    end

    -- Place the lines from the top, with the block centred up and down in the text area.
    local y = y1 - (avail_h - total) / 2
    for i, line in ipairs(lines) do
        if i > 1 then y = y - LINE_GAP * line.h end
        local mesh = emboss(line.text, line.h)
        local w = width_of(mesh)
        if w > avail_w + 0.01 then
            -- Text didn't scale exactly in proportion: shrink this line a little more.
            mesh = emboss(line.text, line.h * avail_w / w)
            w = width_of(mesh)
        end
        local b = mesh:bounds()
        local bottom = y - slot * line.h
        volumes[#volumes + 1] = {
            mesh = mesh,
            translate = {
                x = x0 + (avail_w - w) / 2 - b.min_x,
                y = bottom - ref_min * line.h,
                z = CARD_THICKNESS - b.min_z
            }
        }
        y = bottom
    end

    -- Move every part into place inside its own mesh, so all parts share one frame however
    -- PrusaSlicer positions the object.
    for _, v in ipairs(volumes) do
        local t = v.translate or {}
        v.mesh:translate(t.x or 0, t.y or 0, t.z or 0)
        v.translate = nil
    end
    local first = table.remove(volumes, 1)
    api.project:add_object {
        mesh = first.mesh,
        other_volumes = volumes
    }
    log(string.format("card %.0f x %.0f mm, %d text lines, name '%s'", W, H, #lines, name))
end

---------------------------------------------------------------------------------------------
-- Errors go on the bed, because PrusaSlicer doesn't show them.
---------------------------------------------------------------------------------------------

local function wrap(text, max_chars)
    local lines, line = {}, ""
    for word in text:gmatch("%S+") do
        if line == "" then
            line = word
        elseif #line + 1 + #word <= max_chars then
            line = line .. " " .. word
        else
            lines[#lines + 1] = line
            line = word
        end
    end
    if line ~= "" then lines[#lines + 1] = line end
    while #lines > 8 do table.remove(lines) end
    return lines
end

local function add_error_plate(message)
    local font = api.get_default_font()
    if font == nil then error(message, 0) end
    local lines = {"Swatch card not made:"}
    for _, l in ipairs(wrap(message, 34)) do lines[#lines + 1] = l end
    local volumes, widest = {}, 0
    for i, l in ipairs(lines) do
        local mesh = api.emboss_text {font = font, text = l, depth = 0.6, line_height = 6}
        local b = mesh:bounds()
        widest = math.max(widest, b.max_x - b.min_x)
        volumes[#volumes + 1] = {mesh = mesh, translate = {x = 5 - b.min_x, y = 5 + (#lines - i) * 9 - b.min_y, z = 1 - b.min_z}}
    end
    api.project:add_object {
        mesh = api.make_cube(widest + 10, (#lines - 1) * 9 + 16, 1),
        other_volumes = volumes
    }
end

function execute(opts)
    local ok, err = pcall(make_card, opts or {})
    if ok then return end
    local message = tostring(err)
    log("error: " .. message)
    if not pcall(add_error_plate, message) then error(message, 0) end
end
