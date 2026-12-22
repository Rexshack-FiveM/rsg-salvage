Config = {}

Config.Job = 'salvage'     -- job name in rsg-core Config.Jobs
Config.Grade = 0           -- grade a new diver gets
Config.OpenHiring = true   -- anyone may sign up at a dock; false: only staff or a boss can give the job

Config.CounterDistance = 3.0 -- metres from the dock worker to sign up and start or end a shift
Config.UseTarget = true      -- rsg-target on the dock worker; without it a marker and the E key are used
Config.Npc = { Model = 's_m_y_dockwork_01', Scenario = 'WORLD_HUMAN_CLIPBOARD', Range = 40.0 } -- false for an invisible spot
Config.Command = 'salvageshift'    -- starts a shift at a dock, ends it anywhere (false for none)
Config.SkipCommand = 'salvageskip' -- gives up the current area for another one (false for none)
Config.Blip = { sprite = 356, colour = 3, scale = 0.8 } -- dock blips (false for none)

Config.Boat = { model = 'dinghy', plate = 'DIVE', fuel = 100 } -- plate: up to 4 letters, a number is added. Refuelled with every load sold

-- Diving gear, worn in the water during a shift only.
Config.Gear = {
    air = 240,         -- seconds under water before the tank is empty; it refills at the surface
    lowAir = 60,       -- seconds left at which the panel, a message and a beep warn the diver
    lowAirSound = true, -- the beep, every 5 seconds until the diver is up
    props = true,      -- show the tank and the mask
}

Config.Finds = 5             -- pieces to find in one area (an area has up to 10 places)
Config.AreaRadius = 150.0    -- size of the search area on the map
Config.SonarRange = 90.0     -- metres at which the sonar starts to pick up the nearest piece
Config.SonarSound = true     -- a ping that speeds up as the diver gets closer
Config.MarkerRange = 25.0    -- metres at which the piece is marked
Config.Reach = 4.0           -- metres from the piece to work on it
Config.SalvageSeconds = 5    -- hold E this long to bring a piece up
Config.Prop = 'prop_box_wood01a' -- what lies on the sea bed

-- What a piece can turn out to be. chance is a weight, value is in dollars, scrap is how many scrap items come with it (min, max).
-- name is the locale key find_<name>.
Config.Loot = {
    { name = 'scrap',       chance = 40, value = { 12, 22 }, scrap = { 1, 3 } },
    { name = 'copper',      chance = 25, value = { 18, 30 } },
    { name = 'engine',      chance = 15, value = { 25, 40 }, scrap = { 2, 4 } },
    { name = 'electronics', chance = 12, value = { 30, 50 } },
    { name = 'strongbox',   chance = 8,  value = { 60, 100 } },
}
Config.ScrapItem = 'scrap'   -- item in rsg-inventory (false: no items, only money)
Config.ScrapValue = 2        -- paid for each scrap item the player cannot carry

-- Pay in dollars, on top of the value of the pieces. rsg-economy's fare multiplier is applied on top of all of it.
Config.Pay = {
    perKm = 8,               -- dock to area and back, in straight lines times routeFactor
    routeFactor = 1.2,
    full = 25,               -- extra when every piece of the area was found
}
Config.PayTo = 'cash'        -- 'cash' or 'bank'

-- Reputation for honest work (needs rsg-reputation; its daily limits apply). false for none; 0 switches one part off.
Config.Reputation = {
    track = 'citizen',
    load = 3,                -- every load sold
    full = 1,                -- extra when every piece of the area was found
}

Config.UnloadRadius = 20.0   -- stop the boat this close to the dock marker to sell the load
Config.NextSeconds = 8       -- pause between two areas
Config.SkipCooldown = 60     -- seconds between two skipped areas
Config.AreaTimeout = 2700    -- seconds for one area before it is lost, with everything on board
Config.IdleSeconds = 900     -- this long without being in the boat or finding anything: the shift ends
Config.StartCooldown = 60    -- seconds between the start of two shifts
Config.MaxSpeed = 60.0       -- m/s; getting from one place to the next faster than this is refused and reported to rsg-anticheat

Config.PanelPosition = 'right' -- the on-screen panel: 'right', 'left', 'top-left' or 'top'

-- Discord log (rsg-core webhook channel "salvage").
Config.LogHire = true
Config.LogShift = true   -- one entry when a shift ends: pieces and earnings
Config.LogLoads = false  -- one entry for every load sold
