--!strict
-- Purchases with Robux. A product counts as handed out only after the profile with its receipt is saved.

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local Economy = require(ReplicatedStorage.Shared.Economy)
local PlayerData = require(script.Parent.PlayerData)

local RECEIPTS_KEPT = 60

local Shop = {}

-- bought is the name of the item to thank for, or nothing.
local function changed(player: Player, profile: Economy.Profile, bought: string)
	local event = ReplicatedStorage:FindFirstChild("ProfileChanged") :: RemoteEvent
	event:FireClient(player, profile, os.time(), bought)
end

local function itemWithId(kind: string, id: number): Config.ShopItem?
	for _, item in Config.Shop do
		if item.id == id and id > 0 and item.kind == kind then
			return item
		end
	end
	return nil
end

local function processReceipt(receipt: { [string]: any }): Enum.ProductPurchaseDecision
	local later = Enum.ProductPurchaseDecision.NotProcessedYet
	local player = Players:GetPlayerByUserId(receipt.PlayerId)
	local item = itemWithId("product", receipt.ProductId)
	local profile = if player then PlayerData.get(player) else nil
	if not player or not item or not profile then
		return later -- Roblox asks again when the player is back
	end
	local id = tostring(receipt.PurchaseId)
	if not table.find(profile.receipts, id) then
		Economy.grantItem(profile, item)
		table.insert(profile.receipts, id)
		if #profile.receipts > RECEIPTS_KEPT then
			table.remove(profile.receipts, 1)
		end
		changed(player, profile, item.name)
	end
	return if PlayerData.saveNow(player) then Enum.ProductPurchaseDecision.PurchaseGranted else later
end

-- Passes are owned on Roblox, so the profile only remembers the last answer.
function Shop.checkPasses(player: Player, profile: Economy.Profile)
	for _, item in Config.Shop do
		if item.kind == "pass" and item.id > 0 then
			local ok, owns = pcall(function()
				return MarketplaceService:UserOwnsGamePassAsync(player.UserId, item.id)
			end)
			if ok then
				local data = profile :: any
				local owned = if owns then 1 else 0
				if data[item.name] ~= owned then
					data[item.name] = owned
					changed(player, profile, "")
				end
			end
		end
	end
end

-- Lets us try items that do not exist on Roblox yet. Only ever works in Studio.
function Shop.try(profile: Economy.Profile, name: any): boolean
	local item = Economy.shopItem(name)
	if not RunService:IsStudio() or not item or item.id > 0 or Economy.ownsItem(profile, item) then
		return false
	end
	Economy.grantItem(profile, item)
	return true
end

function Shop.start()
	MarketplaceService.ProcessReceipt = processReceipt
	MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(player, passId, bought)
		local item = itemWithId("pass", passId)
		local profile = PlayerData.get(player)
		if bought and item and profile and not Economy.ownsItem(profile, item) then
			Economy.grantItem(profile, item)
			changed(player, profile, item.name)
		end
	end)
end

return Shop
