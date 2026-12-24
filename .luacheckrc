-- luacheck-Konfiguration für VendorFloor (WoW Forever, Lua 5.1)
std = "lua51"
max_line_length = false
codes = true

-- WoW-API-Funktionen und -Tabellen sind zu viele zum Auflisten: Lesezugriffe auf
-- unbekannte globale Namen (113) werden nicht gemeldet. Schreibzugriffe schon,
-- damit ein Tippfehler nicht still eine neue globale Variable anlegt.
ignore = { "113", "212/self" }

globals = {
	"VendorFloorDB",
	"VendorFloorCharDB",
	"VendorFloorAPI",
	"VendorFloor_ToggleSide",
	"VendorFloor_SideBuy",
	"VendorFloor_SideProfit",
	"VendorFloor_SideSell",
	"VendorFloor_BuyNext",
	"VendorFloor_Ledger",
	"VendorFloor_OnCompartmentClick",
	"VendorFloor_Cheapest",
	"SLASH_VENDORFLOOR1",
	"SLASH_VENDORFLOOR2",
	"SLASH_VENDORFLOOR3",
	"SlashCmdList",
	"BINDING_HEADER_VENDORFLOOR",
	"BINDING_NAME_VENDORFLOOR_BUYNEXT",
	"BINDING_NAME_VENDORFLOOR_SIDE",
	"BINDING_NAME_VENDORFLOOR_CHEAPEST",
	"BINDING_NAME_VENDORFLOOR_SIDE_BUY",
	"BINDING_NAME_VENDORFLOOR_SIDE_PROFIT",
	"BINDING_NAME_VENDORFLOOR_SIDE_SELL",
}

-- Blizzard tables that addon code must not write to (#115: writes taint the game's own code).
-- Setting a field of one is a warning (122).
read_globals = { "StaticPopupDialogs", "UIPanelWindows" }

exclude_files = { ".release/**", "Libs/**" }
