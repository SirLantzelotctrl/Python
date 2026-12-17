-- Robux products. Put your Creator Hub IDs here (Creator Hub > your experience > Monetization).
-- An Id of 0 means "not set up yet": the shop shows the item but the server refuses to prompt it.
-- Prices are the suggested Robux prices; set the same price on Creator Hub (Roblox uses that one).

return {
	GamePasses = {
		TwoXTickets = { Id = 0, Price = 199, Name = "2x Tickets", Description = "Every Ticket your museum earns is doubled. Forever." },
		AutoDig = { Id = 0, Price = 149, Name = "Auto-Dig", Description = "Your shovel swings on its own at the nearest block." },
		VipWing = { Id = 0, Price = 299, Name = "VIP Museum Wing", Description = "4 extra golden pedestals and a VIP sign." },
	},
	Products = {
		TicketsSmall = { Id = 0, Price = 49, Name = "Ticket Pouch", Kind = "Tickets", Minutes = 10 },
		TicketsMedium = { Id = 0, Price = 129, Name = "Ticket Crate", Kind = "Tickets", Minutes = 35 },
		TicketsLarge = { Id = 0, Price = 349, Name = "Ticket Vault", Kind = "Tickets", Minutes = 120 },
		FossilFinder = { Id = 0, Price = 79, Name = "Fossil Finder (15 min)", Kind = "Finder", Minutes = 15 },
		InstantCaveIn = { Id = 0, Price = 99, Name = "Instant Cave-In", Kind = "CaveIn" },
	},
	-- Ticket packs pay "Minutes" of your current income, with a floor so new players still get value.
	TicketPackFloor = { TicketsSmall = 500, TicketsMedium = 2500, TicketsLarge = 12000 },
	FossilFinderDropMultiplier = 2,
	-- Studio only: pretend the player owns every pass (for testing). Never affects live servers.
	StudioOwnsAllPasses = false,
}
