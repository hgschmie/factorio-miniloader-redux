------------------------------------------------------------------------
-- Loader templates
------------------------------------------------------------------------

local util = require('util')
local const = require('lib.constants')

local SUPPORTED_MODS = {
    ['base'] = 'base',
    ['space-age'] = 'space_age',
    ['matts-logistics'] = 'matt',
    ['UltimateBeltsSpaceAgePlus'] = 'ultimate_belts',
    ['Krastorio2'] = 'krastorio',
    ['bobelectronics'] = 'bob_electronics',
    ['boblogistics'] = 'bob',
    ['Load-Furn-2-SpaceAgeFix'] = 'adv_furnace_2',
    ['advanced-furnaces-2-updated'] = 'adv_furnace_2',
    ['space-exploration'] = 'space_exploration',
    ['TurboBelt'] = 'turbo_belt',
}

---@type table<string, miniloader.SpeedConfig>
local SPEED_SETTINGS = {
    speed_3_75 = {
        items_per_second = 3.75,
        rotation_speed = 0.01875,
        inserter_pairs = 1,
        stack_size_bonus = 0,
        power_correction = 1,
    },
    speed_7_5 = {
        items_per_second = 7.5,
        rotation_speed = 0.046875,
        inserter_pairs = 1,
        stack_size_bonus = 0,
        power_correction = 1,
    },
    speed_15 = {
        items_per_second = 15,
        rotation_speed = 0.075,
        inserter_pairs = 1,
        stack_size_bonus = 0,
        power_correction = 90 / 181,
    },
    speed_30 = {
        items_per_second = 30,
        rotation_speed = 0.125,
        inserter_pairs = 1,
        stack_size_bonus = 0,
        power_correction = 226 / 228, -- Fast
    },
    speed_45 = {
        items_per_second = 45,
        rotation_speed = 0.125,
        inserter_pairs = 1,
        stack_size_bonus = 1,
        power_correction = 380 / 256,
    },
    speed_60 = {
        items_per_second = 60,
        rotation_speed = 0.25,
        inserter_pairs = 1,
        stack_size_bonus = 0,
        power_correction = 544 / 276, -- Turbo
    },
    speed_75 = {
        items_per_second = 75,
        rotation_speed = 0.1875,
        inserter_pairs = 1,
        stack_size_bonus = 3,
        power_correction = 717 / 292, -- PRO-1
    },
    speed_90 = {
        items_per_second = 90,
        rotation_speed = 0.25,
        inserter_pairs = 1,
        stack_size_bonus = 3,
        power_correction = 897 / 305, -- Ultra fast
    },
    speed_105 = {
        items_per_second = 105,
        rotation_speed = 0.25,
        inserter_pairs = 1,
        stack_size_bonus = 5,
        power_correction = 1080 / 317, -- PRO-2
    },
    speed_135 = {
        items_per_second = 135,
        rotation_speed = 0.5,
        inserter_pairs = 2,
        stack_size_bonus = 2,
        power_correction = 1467 / 662, -- Ultimate Belts Extreme Fast
    },
    speed_180 = {
        items_per_second = 180,
        rotation_speed = 0.5,
        inserter_pairs = 2,
        stack_size_bonus = 2,
        power_correction = 2070 / 703, -- Extreme fast
    },
    speed_225 = {
        items_per_second = 225,
        rotation_speed = 0.5,
        inserter_pairs = 4,
        stack_size_bonus = 1,
        power_correction = 2700 / 735, -- Ultimate Belts Extreme Express
    },
    speed_270 = {
        items_per_second = 270,
        rotation_speed = 0.5,
        inserter_pairs = 3,
        stack_size_bonus = 2,
        power_correction = 3350 / 1130, -- Ultra express
    },
    speed_360 = {
        items_per_second = 360,
        rotation_speed = 0.5,
        inserter_pairs = 4,
        stack_size_bonus = 2,
        power_correction = 4700 / 1200, -- Extreme express
    },
    speed_450 = {
        items_per_second = 450,
        rotation_speed = 0.5,
        inserter_pairs = 4,
        stack_size_bonus = 7,
        power_correction = 6090 / 1650, -- Ultimate
    },
}

-- contains switches for all enabled game modes. The keys are the canonical
-- values stores in the supported_mods table above.
---@type table<string, boolean>
local game_mode = {}
for mod_name, name in pairs(SUPPORTED_MODS) do
    if mods[mod_name] then
        game_mode[name] = true
    else
        game_mode[name] = false
    end
end

-- prototype processing functions for each game mode. These will be called before any
-- per-loader prototype processing functions, e.g. to set defaults.
---@type table<string, miniloader.PrototypeProcessor>)
local prototype_processors = {
    space_exploration = function(prototype)
        ---@diagnostic disable-next-line: inject-field
        prototype.se_allow_in_space = false
    end,
}

---@param name string
---@return boolean
local function startup_setting(name)
    return (settings.startup[name] and settings.startup[name].value == true) or false
end

---@return boolean
local function check_base()
    return game_mode.base or false
end

---@return boolean
local function check_space_age()
    return game_mode.space_age or false
end

---@return boolean
local function check_chute()
    return Framework.settings:startup_setting(const.settings_names.chute_loader) == true
end

---@return boolean
local function check_matt()
    return game_mode.matt or false
end

---@return boolean
local function check_ultimate_belts()
    return game_mode.ultimate_belts or false
end

---@return boolean
local function check_krastorio()
    return game_mode.krastorio or false
end

---@return boolean
local function check_bob()
    return (game_mode.bob and startup_setting('bobmods-logistics-beltoverhaul')) or false
end

---@return boolean
local function check_adv_furnace_2()
    -- that thing is a hot mess...
    return (game_mode.adv_furnace_2 and startup_setting('logist')) or false
end

---@return boolean
local function check_space_exploration()
    return game_mode.space_exploration or false
end

---@return boolean
local function check_turbo_belt()
    return game_mode.turbo_belt or false
end

---@return data.VoidEnergySource energy_source
---@return number consumption_amount
---@return number drain_amount
local function energy_void()
    return { type = 'void' }, 0, 0
end

---@param prototype data.EntityWithOwnerPrototype
local function allow_in_space(prototype)
    ---@diagnostic disable-next-line: inject-field
    prototype.se_allow_in_space = true
end

-- highest available loader tier in the base / space age game
local max_loader = check_space_age() and 'turbo' or 'express'

---@generic T
---@param data table<string, T[]>
---@return T[]
local function select_data(data)
    for name, present in pairs(game_mode) do
        if present then
            if name ~= 'base' then
                -- mod + space age?
                if game_mode.space_age and name ~= 'space_age' then
                    local sa_name = name .. '_space_age'
                    if data[sa_name] then return data[sa_name] end
                end
                -- just mod?
                if data[name] then return data[name] end
            end
        end
    end

    -- when an inserter tier is under a condition switch, then
    -- the data must exist under that condition (e.g. for mod 'xxx', the
    -- data must have an 'xxx' key). Otherwise, it will fall back to base which
    -- may not exist
    assert(data.base, 'base data does not exist.')
    return data.base
end

---@param previous string
---@param order string
---@param tint string
---@param speed_config miniloader.SpeedConfig?
---@return miniloader.LoaderDefinition
local function ultimate_belts_loader(previous, order, tint, speed_config)
    return {
        condition = check_ultimate_belts,
        data = function(dash_prefix)
            -- Strip the ub- namespace and trailing dash to get the belt mod's tier name.
            local tier = string.sub(dash_prefix, 4, -2)
            local graphics = tier == 'ultimate' and 'original-ultimate' or tier
            local first = previous == max_loader
            local previous_name = const:name_from_prefix(previous)
            -- Preserve Matt's default upgrade from Express or Turbo when both mods are active.
            local auto_upgrade = not first or not check_matt()

            return {
                order = order,
                subgroup = 'belt',
                stack_size = 50,
                tint = util.color(tint) --[[@as data.Color]],
                speed = assert(data.raw['transport-belt'][tier .. '-belt']).speed,
                stacking = const.stacking.none,
                upgrade_from = auto_upgrade and previous_name or nil,
                corpse_gfx = graphics,
                explosion_gfx = max_loader,
                belt_gfx = graphics,
                ingredients = function()
                    return {
                        { type = 'item', name = previous_name,                   amount = first and 1 or 2 },
                        { type = 'item', name = graphics .. '-underground-belt', amount = 1 },
                        { type = 'item', name = 'bulk-inserter',                 amount = first and 4 or 2 },
                    } --[[@as data.IngredientPrototype[] ]]
                end,
                prerequisites = function()
                    return { tier .. '-logistics', previous_name }
                end,
                speed_config = speed_config,
            }
        end,
    }
end

---@type table<string, miniloader.LoaderDefinition>
local loaders = {
    -- regular miniloader, base game
    [''] = {
        condition = check_base,
        data = function()
            -- bob adds a tier below the regular belts and above the chute
            -- tweak the regular loader to accommodate for that
            local previous = game_mode.bob and 'bob-basic' or 'chute'

            ---@type miniloader.LoaderTemplate
            local template = {
                order = 'd[a]-m',
                subgroup = 'belt',
                stack_size = 50,
                tint = util.color('ffc340d9') --[[@as data.Color]],
                ---@diagnostic disable-next-line: need-check-nil
                speed = data.raw['transport-belt']['transport-belt'].speed,
                stacking = const.stacking.always,
                upgrade_from = const:name_from_prefix(previous),
                ingredients = function()
                    return select_data(
                        {
                            base = {
                                { type = 'item', name = 'underground-belt', amount = 1 },
                                { type = 'item', name = 'steel-plate', amount = 4 },
                                { type = 'item', name = 'inserter', amount = 2 },
                            },
                        } --[[@as table<string, data.IngredientPrototype[]> ]]
                    )
                end,
                prerequisites = function()
                    return select_data(
                        {
                            base = { 'logistics', 'steel-processing', 'electronics' },
                            bob_electronics = { 'logistics', 'steel-processing', 'bob-electronics' },
                        } --[[@as table<string, data.TechnologyID[]> ]]
                    )
                end,
                speed_config = SPEED_SETTINGS.speed_15,
            }

            return template
        end,
    },
    -- fast miniloader, base game
    ['fast'] = {
        condition = check_base,
        data = function(dash_prefix)
            local previous = ''

            return {
                order = 'd[a]-n',
                subgroup = 'belt',
                stack_size = 50,
                tint = util.color('e31717d9') --[[@as data.Color]],
                ---@diagnostic disable-next-line: need-check-nil
                speed = data.raw['transport-belt'][dash_prefix .. 'transport-belt'].speed,
                stacking = const.stacking.always,
                upgrade_from = const:name_from_prefix(previous),
                ingredients = function()
                    return select_data(
                        {
                            base = {
                                { type = 'item', name = const:name_from_prefix(previous), amount = 1 },
                                { type = 'item', name = dash_prefix .. 'underground-belt', amount = 1 },
                                { type = 'item', name = dash_prefix .. 'inserter', amount = 2 },
                            },
                            bob = {
                                { type = 'item', name = const:name_from_prefix(previous), amount = 1 },
                                { type = 'item', name = dash_prefix .. 'underground-belt', amount = 1 },
                                { type = 'item', name = 'long-handed-inserter', amount = 2 },
                            },
                        } --[[@as table<string, data.IngredientPrototype[]> ]]
                    )
                end,
                prerequisites = function()
                    return select_data(
                        {
                            base = { 'logistics-2', const:name_from_prefix('') },
                        } --[[@as table<string, data.TechnologyID[]> ]]
                    )
                end,
                speed_config = SPEED_SETTINGS.speed_30,
            }
        end,
    },
    -- express miniloader, base game
    ['express'] = {
        condition = check_base,
        data = function(dash_prefix)
            local previous = 'fast'

            return {
                order = 'd[a]-o',
                subgroup = 'belt',
                stack_size = 50,
                tint = util.color('43c0fad9') --[[@as data.Color]],
                ---@diagnostic disable-next-line: need-check-nil
                speed = data.raw['transport-belt'][dash_prefix .. 'transport-belt'].speed,
                -- Normal Mode needs a two-item hand to keep up with the Express belt.
                stacking = const.stacking.speed_only,
                upgrade_from = const:name_from_prefix(previous),
                ingredients = function()
                    return select_data(
                        {
                            base = {
                                { type = 'item', name = const:name_from_prefix(previous), amount = 1 },
                                { type = 'item', name = dash_prefix .. 'underground-belt', amount = 1 },
                                { type = 'item', name = 'bulk-inserter', amount = 2 },
                            },
                            bob = {
                                { type = 'item', name = const:name_from_prefix(previous), amount = 1 },
                                { type = 'item', name = dash_prefix .. 'underground-belt', amount = 1 },
                                { type = 'item', name = 'fast-inserter', amount = 2 },
                            },
                        } --[[@as table<string, data.IngredientPrototype[]> ]]
                    )
                end,
                prerequisites = function()
                    return select_data(
                        {
                            base = { 'logistics-3', const:name_from_prefix('fast') },
                        } --[[@as table<string, data.TechnologyID[]> ]]
                    )
                end,
                speed_config = SPEED_SETTINGS.speed_45,
            }
        end,
    },

    -- turbo miniloader, space age game or turbo belt mod loaded
    -- this one is special as the same entity should be enabled if either condition is true
    -- as boblogistics rolled their turbo loader into this, change the color if bob is enabled
    ['turbo'] = {
        condition = function()
            return check_space_age() or check_turbo_belt() or check_bob()
        end,
        data = function(dash_prefix)
            local previous = 'express'

            return {
                order = 'd[a]-p',
                subgroup = 'belt',
                stack_size = 50,
                tint = util.color(check_bob() and 'b700ff' or 'A8D550d9') --[[@as data.Color]],
                ---@diagnostic disable-next-line: need-check-nil
                speed = data.raw['transport-belt'][dash_prefix .. 'transport-belt'].speed,
                stacking = const.stacking.always,
                upgrade_from = const:name_from_prefix(previous),
                corpse_gfx = ((check_space_age() or check_turbo_belt()) and 'turbo') or 'express',
                ingredients = function()
                    ---@type string
                    local inserter = (check_bob() and (startup_setting('bobmods-logistics-inserteroverhaul') and 'bob-turbo-inserter' or 'bob-express-inserter'))
                        or 'bulk-inserter'

                    return select_data(
                        {
                            base = {
                                { type = 'item', name = const:name_from_prefix(previous), amount = 1 },
                                { type = 'item', name = dash_prefix .. 'underground-belt', amount = 1 },
                                { type = 'item', name = inserter, amount = 2 },
                            },
                        } --[[@as table<string, data.IngredientPrototype[]> ]]
                    )
                end,
                prerequisites = function()
                    return select_data(
                        {
                            -- space age and turbo belt are mutually exclusive
                            space_age = { 'turbo-transport-belt', 'metallurgic-science-pack', const:name_from_prefix('express') },
                            turbo_belt = { 'turbo-transport-belt', const:name_from_prefix('express') },
                            bob = { 'logistics-4', const:name_from_prefix(previous) },
                        } --[[@as table<string, data.TechnologyID[]> ]]
                    )
                end,
                speed_config = SPEED_SETTINGS.speed_60,
            }
        end,
    },

    -- gravity assisted chute loader
    ['chute'] = {
        condition = check_chute,
        data = function()
            local gfx = game_mode.bob and 'bob-basic' or ''

            return {
                order = 'd[a]-h',
                subgroup = 'belt',
                stack_size = 50,
                tint = util.color('b7410e') --[[@as data.Color]],
                ---@diagnostic disable-next-line: need-check-nil
                speed = data.raw['transport-belt']['transport-belt'].speed / 4,
                stacking = const.stacking.none,
                energy_source = energy_void,
                research_trigger = {
                    type = 'craft-item',
                    item = 'iron-gear-wheel',
                    count = 100,
                },
                corpse_gfx = '',
                belt_gfx = gfx,
                nerf_mode = true,
                ingredients = function()
                    return select_data(
                        {
                            base = {
                                { type = 'item', name = 'transport-belt', amount = 1 },
                                { type = 'item', name = 'iron-plate', amount = 4 },
                                { type = 'item', name = 'burner-inserter', amount = 2 },
                            },
                        } --[[@as table<string, data.IngredientPrototype[]> ]]
                    )
                end,
                prerequisites = function()
                    local technology = game_mode.bob and 'logistics-0' or 'logistics'
                    return select_data(
                        {
                            base = { technology },
                        } --[[@as table<string, data.TechnologyID[]> ]]
                    )
                end,
                speed_config = SPEED_SETTINGS.speed_3_75,
            }
        end,
    },

    -- =================================================
    -- == Matt's logistics
    -- =================================================

    ['ultra-fast'] = {
        condition = check_matt,
        data = function(dash_prefix)
            local previous = game_mode.space_age and 'turbo' or 'express'

            return {
                order = 'd[b]-a',
                subgroup = 'belt',
                stack_size = 50,
                tint = util.color('2ac217') --[[@as data.Color]],
                ---@diagnostic disable-next-line: need-check-nil
                speed = data.raw['transport-belt'][dash_prefix .. 'transport-belt'].speed,
                stacking = const.stacking.none,
                upgrade_from = const:name_from_prefix(previous),
                corpse_gfx = max_loader,     -- animations, explosion etc.
                entity_gfx = 'matt',
                ingredients = function()
                    return select_data(
                        {
                            matt = {
                                { type = 'item', name = const:name_from_prefix(previous), amount = 1 },
                                { type = 'item', name = dash_prefix .. 'underground-belt', amount = 1 },
                                { type = 'item', name = 'bulk-inserter', amount = 4 },
                            },
                        } --[[@as table<string, data.IngredientPrototype[]> ]]
                    )
                end,
                prerequisites = function()
                    return select_data(
                        {
                            matt = { 'logistics-4', const:name_from_prefix(previous) },
                        } --[[@as table<string, data.TechnologyID[]> ]]
                    )
                end,
                speed_config = SPEED_SETTINGS.speed_90,
            }
        end,
    },
    ['extreme-fast'] = {
        condition = check_matt,
        data = function(dash_prefix)
            local previous = 'ultra-fast'

            return {
                order = 'd[b]-b',
                subgroup = 'belt',
                stack_size = 50,
                tint = util.color('c34722') --[[@as data.Color]],
                ---@diagnostic disable-next-line: need-check-nil
                speed = data.raw['transport-belt'][dash_prefix .. 'transport-belt'].speed,
                stacking = const.stacking.none,
                upgrade_from = const:name_from_prefix(previous),
                corpse_gfx = max_loader,     -- animations, explosion etc.
                entity_gfx = 'matt',
                ingredients = function()
                    return select_data(
                        {
                            matt = {
                                { type = 'item', name = const:name_from_prefix(previous), amount = 2 },
                                { type = 'item', name = dash_prefix .. 'underground-belt', amount = 1 },
                                { type = 'item', name = 'bulk-inserter', amount = 2 },
                            },
                        } --[[@as table<string, data.IngredientPrototype[]> ]]
                    )
                end,
                prerequisites = function()
                    return select_data(
                        {
                            matt = { 'logistics-5', const:name_from_prefix(previous) },
                        } --[[@as table<string, data.TechnologyID[]> ]]
                    )
                end,
                speed_config = SPEED_SETTINGS.speed_180,
            }
        end,
    },
    ['ultra-express'] = {
        condition = check_matt,
        data = function(dash_prefix)
            local previous = 'extreme-fast'

            return {
                order = 'd[b]-c',
                subgroup = 'belt',
                stack_size = 50,
                tint = util.color('5a17c2') --[[@as data.Color]],
                ---@diagnostic disable-next-line: need-check-nil
                speed = data.raw['transport-belt'][dash_prefix .. 'transport-belt'].speed,
                stacking = const.stacking.none,
                upgrade_from = const:name_from_prefix(previous),
                corpse_gfx = max_loader,     -- animations, explosion etc.
                entity_gfx = 'matt',
                ingredients = function()
                    return select_data(
                        {
                            matt = {
                                { type = 'item', name = const:name_from_prefix(previous), amount = 2 },
                                { type = 'item', name = dash_prefix .. 'underground-belt', amount = 1 },
                                { type = 'item', name = 'bulk-inserter', amount = 2 },
                            },
                        } --[[@as table<string, data.IngredientPrototype[]> ]]
                    )
                end,
                prerequisites = function()
                    return select_data(
                        {
                            matt = { 'logistics-6', const:name_from_prefix(previous) },
                        } --[[@as table<string, data.TechnologyID[]> ]]
                    )
                end,
                speed_config = SPEED_SETTINGS.speed_270,
            }
        end,
    },
    ['extreme-express'] = {
        condition = check_matt,
        data = function(dash_prefix)
            local previous = 'ultra-express'

            return {
                order = 'd[b]-d',
                subgroup = 'belt',
                stack_size = 50,
                tint = util.color('1146d4') --[[@as data.Color]],
                ---@diagnostic disable-next-line: need-check-nil
                speed = data.raw['transport-belt'][dash_prefix .. 'transport-belt'].speed,
                stacking = const.stacking.none,
                upgrade_from = const:name_from_prefix(previous),
                corpse_gfx = max_loader,     -- animations, explosion etc.
                entity_gfx = 'matt',
                ingredients = function()
                    return select_data(
                        {
                            matt = {
                                { type = 'item', name = const:name_from_prefix(previous), amount = 2 },
                                { type = 'item', name = dash_prefix .. 'underground-belt', amount = 1 },
                                { type = 'item', name = 'bulk-inserter', amount = 2 },
                            },
                        } --[[@as table<string, data.IngredientPrototype[]> ]]
                    )
                end,
                prerequisites = function()
                    return select_data(
                        {
                            matt = { 'logistics-7', const:name_from_prefix(previous) },
                        } --[[@as table<string, data.TechnologyID[]> ]]
                    )
                end,
                speed_config = SPEED_SETTINGS.speed_360,
            }
        end,
    },
    ['ultimate'] = {
        condition = check_matt,
        data = function(dash_prefix)
            local previous = 'extreme-express'

            return {
                order = 'd[b]-e',
                subgroup = 'belt',
                stack_size = 50,
                tint = util.color('a6a6a6') --[[@as data.Color]],
                ---@diagnostic disable-next-line: need-check-nil
                speed = data.raw['transport-belt'][dash_prefix .. 'transport-belt'].speed,
                stacking = const.stacking.none,
                upgrade_from = const:name_from_prefix(previous),
                corpse_gfx = max_loader,     -- animations, explosion etc.
                entity_gfx = 'matt',
                ingredients = function()
                    return select_data(
                        {
                            matt = {
                                { type = 'item', name = const:name_from_prefix(previous), amount = 2 },
                                { type = 'item', name = dash_prefix .. 'underground-belt', amount = 1 },
                                { type = 'item', name = 'bulk-inserter', amount = 2 },
                            },
                        } --[[@as table<string, data.IngredientPrototype[]> ]]
                    )
                end,
                prerequisites = function()
                    return select_data(
                        {
                            matt = { 'logistics-8', const:name_from_prefix(previous) },
                        } --[[@as table<string, data.TechnologyID[]> ]]
                    )
                end,
                speed_config = SPEED_SETTINGS.speed_450,
            }
        end,
    },

    -- =================================================
    -- == Ultimate Belts Space Age Plus
    -- =================================================

    ['ub-ultra-fast']      = ultimate_belts_loader(max_loader,           'd[b]-f', '00b30cFF', SPEED_SETTINGS.speed_90),
    ['ub-extreme-fast']    = ultimate_belts_loader('ub-ultra-fast',      'd[b]-g', 'e00000FF', SPEED_SETTINGS.speed_135),
    ['ub-ultra-express']   = ultimate_belts_loader('ub-extreme-fast',    'd[b]-h', '3604b5E8', SPEED_SETTINGS.speed_180),
    ['ub-extreme-express'] = ultimate_belts_loader('ub-ultra-express',   'd[b]-i', '002bffFF', SPEED_SETTINGS.speed_225),
    ['ub-ultimate']        = ultimate_belts_loader('ub-extreme-express', 'd[b]-j', '00ffddD1', SPEED_SETTINGS.speed_270),

    -- =================================================
    -- == Krastorio 2
    -- =================================================

    ['kr-advanced'] = {
        condition = check_krastorio,
        data = function(dash_prefix)
            local previous = 'express'

            return {
                order = 'd[c]-a',
                subgroup = 'belt',
                stack_size = 50,
                tint = util.color('22ec17') --[[@as data.Color]],
                ---@diagnostic disable-next-line: need-check-nil
                speed = data.raw['transport-belt'][dash_prefix .. 'transport-belt'].speed,
                stacking = const.stacking.always,
                upgrade_from = const:name_from_prefix(previous),
                explosion_gfx = '',
                ingredients = function()
                    return select_data(
                        {
                            krastorio = {
                                { type = 'item', name = const:name_from_prefix(previous), amount = 1 },
                                { type = 'item', name = dash_prefix .. 'underground-belt', amount = 1 },
                                { type = 'item', name = 'kr-rare-metals', amount = 10 },
                            },
                        } --[[@as table<string, data.IngredientPrototype[]> ]]
                    )
                end,
                prerequisites = function()
                    return select_data(
                        {
                            krastorio = { 'kr-logistic-4', const:name_from_prefix(previous) },
                        } --[[@as table<string, data.TechnologyID[]> ]]
                    )
                end,
                speed_config = SPEED_SETTINGS.speed_60,
            }
        end,
    },
    ['kr-superior'] = {
        condition = check_krastorio,
        data = function(dash_prefix)
            local previous = 'kr-advanced'

            return {
                order = 'd[c]-b',
                subgroup = 'belt',
                stack_size = 50,
                tint = util.color('d201f7') --[[@as data.Color]],
                ---@diagnostic disable-next-line: need-check-nil
                speed = data.raw['transport-belt'][dash_prefix .. 'transport-belt'].speed,
                stacking = const.stacking.none,
                upgrade_from = const:name_from_prefix(previous),
                explosion_gfx = '',
                ingredients = function()
                    return select_data(
                        {
                            krastorio = {
                                { type = 'item', name = const:name_from_prefix(previous), amount = 1 },
                                { type = 'item', name = dash_prefix .. 'underground-belt', amount = 1 },
                                { type = 'item', name = 'kr-imersium-gear-wheel', amount = 10 },
                            },
                        } --[[@as table<string, data.IngredientPrototype[]> ]]
                    )
                end,
                prerequisites = function()
                    return select_data(
                        {
                            krastorio = { 'kr-logistic-5', const:name_from_prefix(previous) },
                        } --[[@as table<string, data.TechnologyID[]> ]]
                    )
                end,
                speed_config = SPEED_SETTINGS.speed_90,
            }
        end,
    },

    -- =================================================
    -- == Bob's Logistics
    -- =================================================

    ['bob-basic'] = {
        condition = check_bob,
        data = function(dash_prefix)
            local previous = 'chute'

            return {
                order = 'd[a]-l',            -- slower than standard, faster than chute
                subgroup = 'belt',
                stack_size = 50,
                tint = util.color('c3c3c3') --[[@as data.Color]],
                ---@diagnostic disable-next-line: need-check-nil
                speed = data.raw['transport-belt'][dash_prefix .. 'transport-belt'].speed,
                stacking = const.stacking.none,
                upgrade_from = const:name_from_prefix(previous),
                corpse_gfx = '',             -- use basic graphics for explosion and remnants
                ingredients = function()
                    local ingredients = {
                        { type = 'item', name = dash_prefix .. 'underground-belt', amount = 1 },
                        { type = 'item', name = 'bob-steam-inserter', amount = 2 },
                    }

                    ingredients[#ingredients + 1] = check_chute() and { type = 'item', name = const:name_from_prefix(previous), amount = 1 }
                        or { type = 'item', name = 'iron-plate', amount = 4 }

                    return ingredients
                end,
                prerequisites = function()
                    local prerequisites = { 'logistics-0' }
                    if check_chute() then
                        prerequisites[#prerequisites + 1] = const:name_from_prefix(previous)
                    end

                    return prerequisites
                end,
                research_trigger = {
                    type = 'craft-item',
                    item = 'iron-gear-wheel',
                    count = 200,
                },
                energy_source = energy_void,
                -- I really would like to make this steam powered just as the steam inserter
                -- but I can't seem to get this to work. So we keep this on electricity for now
                --
                -- energy_source = function()
                --     local inserter = assert(data.raw.inserter['bob-steam-inserter'])
                --     ---@type data.EnergySource
                --     local energy_source = util.copy(inserter.energy_source)
                --     energy_source.scale_fluid_usage = true
                --     energy_source.fluid_box.production_type = 'input'

                --     return energy_source, 25, 0
                -- end
                speed_config = SPEED_SETTINGS.speed_7_5,
            }
        end,
    },
    ['bob-ultimate'] = {
        condition = check_bob,
        data = function(dash_prefix)
            local previous = 'turbo'

            return {
                order = 'd[a]-r',
                subgroup = 'belt',
                stack_size = 50,
                tint = util.color('1aeb2e') --[[@as data.Color]],
                ---@diagnostic disable-next-line: need-check-nil
                speed = data.raw['transport-belt'][dash_prefix .. 'transport-belt'].speed,
                stacking = const.stacking.none,
                upgrade_from = const:name_from_prefix(previous),
                corpse_gfx = '',             -- use basic graphics for explosion and remnants
                ingredients = function()
                    ---@type string
                    local inserter = startup_setting('bobmods-logistics-inserteroverhaul') and 'bob-express-inserter' or 'bob-express-bulk-inserter'
                    return select_data(
                        {
                            bob = {
                                { type = 'item', name = const:name_from_prefix(previous), amount = 1 },
                                { type = 'item', name = dash_prefix .. 'underground-belt', amount = 1 },
                                { type = 'item', name = inserter, amount = 2 },
                            },
                        } --[[@as table<string, data.IngredientPrototype[]> ]]
                    )
                end,
                prerequisites = function()
                    return select_data(
                        {
                            bob = { 'logistics-5', const:name_from_prefix(previous) },
                        } --[[@as table<string, data.TechnologyID[]> ]]
                    )
                end,
                speed_config = SPEED_SETTINGS.speed_75,
            }
        end,
    },
    ['af2-pro-1'] = {
        condition = check_adv_furnace_2,
        data = function()
            local previous = 'express'

            return {
                order = 'd[d]-a',
                subgroup = 'belt',
                stack_size = 50,
                tint = util.color('eea500') --[[@as data.Color]],
                ---@diagnostic disable-next-line: need-check-nil
                speed = data.raw['transport-belt']['transport-belt-pro'].speed,
                stacking = const.stacking.none,
                upgrade_from = const:name_from_prefix(previous),
                corpse_gfx = '',             -- use basic graphics for explosion and remnants
                ingredients = function()
                    return select_data(
                        {
                            adv_furnace_2 = {
                                { type = 'item', name = const:name_from_prefix(previous), amount = 1 },
                                { type = 'item', name = 'underground-belt-pro', amount = 1 },
                                { type = 'item', name = 'loader-pro-02', amount = 2 },
                            },
                        } --[[@as table<string, data.IngredientPrototype[]> ]]
                    )
                end,
                prerequisites = function()
                    return select_data(
                        {
                            adv_furnace_2 = { 'logistics-3', const:name_from_prefix(previous) },
                        } --[[@as table<string, data.TechnologyID[]> ]]
                    )
                end,
                belt_color_selector = function(loader)
                    ---@diagnostic disable-next-line: need-check-nil
                    loader.belt_animation_set = util.copy(assert(data.raw['underground-belt']['underground-belt-pro'].belt_animation_set))
                end,
                speed_config = SPEED_SETTINGS.speed_75,
            }
        end,
    },
    ['af2-pro-2'] = {
        condition = check_adv_furnace_2,
        data = function()
            local previous = 'af2-pro-1'

            return {
                order = 'd[d]-b',
                subgroup = 'belt',
                stack_size = 50,
                tint = util.color('00fd53') --[[@as data.Color]],
                ---@diagnostic disable-next-line: need-check-nil
                speed = data.raw['transport-belt']['transport-belt-pro2'].speed,
                stacking = const.stacking.none,
                upgrade_from = const:name_from_prefix(previous),
                corpse_gfx = '',             -- use basic graphics for explosion and remnants
                ingredients = function()
                    return select_data(
                        {
                            adv_furnace_2 = {
                                { type = 'item', name = const:name_from_prefix(previous), amount = 1 },
                                { type = 'item', name = 'underground-belt-pro2', amount = 1 },
                                { type = 'item', name = 'loader-pro-03', amount = 2 },
                            },
                        } --[[@as table<string, data.IngredientPrototype[]> ]]
                    )
                end,
                prerequisites = function()
                    return select_data(
                        {
                            adv_furnace_2 = { 'logistics-3', const:name_from_prefix(previous) },
                        } --[[@as table<string, data.TechnologyID[]> ]]
                    )
                end,
                belt_color_selector = function(loader)
                    ---@diagnostic disable-next-line: need-check-nil
                    loader.belt_animation_set = util.copy(assert(data.raw['underground-belt']['underground-belt-pro2'].belt_animation_set))
                end,
                speed_config = SPEED_SETTINGS.speed_105,
            }
        end,
    },

    -- =================================================
    -- == Space Exploration
    -- =================================================

    ['se-space'] = {
        condition = check_space_exploration,
        data = function(dash_prefix)
            return {
                order = 'd[e]-a',
                subgroup = 'belt',
                stack_size = 50,
                tint = { r = 240 / 255, g = 240 / 255, b = 240 / 255, a = 125 / 255 },
                ---@diagnostic disable-next-line: need-check-nil
                speed = data.raw['transport-belt'][dash_prefix .. 'transport-belt'].speed,
                stacking = const.stacking.none,
                corpse_gfx = 'express',
                ingredients = function()
                    return select_data(
                        {
                            space_exploration = {
                                { type = 'item', name = dash_prefix .. 'transport-belt', amount = 1 },
                                { type = 'item', name = dash_prefix .. 'underground-belt', amount = 1 },
                                { type = 'item', name = 'bulk-inserter', amount = 2 },
                            },
                        } --[[@as table<string, data.IngredientPrototype[]> ]]
                    )
                end,
                prerequisites = function()
                    return select_data(
                        {
                            space_exploration = { 'se-space-belt' },
                        } --[[@as table<string, data.TechnologyID[]> ]]
                    )
                end,
                prototype_processor = allow_in_space,
                speed_config = SPEED_SETTINGS.speed_45,
            }
        end,
    },

    ['se-deep-space'] = {
        condition = check_space_exploration,
        data = function(dash_prefix)
            local previous = 'se-space'
            local color = '-black'

            return {
                order = 'd[e]-b',
                subgroup = 'belt',
                stack_size = 50,
                tint = { r = 25 / 255, g = 25 / 255, b = 25 / 255, a = 200 / 255 },
                ---@diagnostic disable-next-line: need-check-nil
                speed = data.raw['transport-belt'][dash_prefix .. 'transport-belt' .. color].speed,
                stacking = const.stacking.none,
                upgrade_from = const:name_from_prefix(previous),
                corpse_gfx = 'express',

                ingredients = function()
                    return select_data(
                        {
                            space_exploration = {
                                { type = 'item', name = const:name_from_prefix(previous), amount = 2 },
                                { type = 'item', name = dash_prefix .. 'underground-belt' .. color, amount = 1 },
                                { type = 'item', name = 'se-nanomaterial', amount = 2 },
                            },
                        } --[[@as table<string, data.IngredientPrototype[]> ]]
                    )
                end,
                prerequisites = function()
                    return select_data(
                        {
                            space_exploration = { 'se-deep-space-transport-belt', const:name_from_prefix(previous) },
                        } --[[@as table<string, data.TechnologyID[]> ]]
                    )
                end,
                belt_color_selector = function(loader)
                    ---@diagnostic disable-next-line: need-check-nil
                    loader.belt_animation_set = util.copy(assert(data.raw['underground-belt'][dash_prefix .. 'underground-belt' .. color].belt_animation_set))
                end,
                prototype_processor = allow_in_space,
                speed_config = SPEED_SETTINGS.speed_90,
            }
        end,
    },
}

---@class miniloader.LoaderTemplates
---@field game_mode table<string, boolean>
---@field prototype_processors table<string, miniloader.PrototypeProcessor>
---@field loaders table<string, miniloader.LoaderDefinition>
local templates = {
    game_mode = game_mode,
    prototype_processors = prototype_processors,
    loaders = loaders,
}

return templates
