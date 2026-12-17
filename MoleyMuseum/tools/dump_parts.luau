-- Appended after a build script by check.sh: prints every BasePart for the layout renderer.
do
	local root = workspace:FindFirstChild("MoleyMuseum")
	assert(root, "Workspace.MoleyMuseum was not created")
	local count = 0
	for _, d in root:GetDescendants() do
		if d:IsA("BasePart") then
			count += 1
			local x, y, z, r00, r01, r02, r10, r11, r12, r20, r21, r22 = d.CFrame:GetComponents()
			local c = d.Color
			local shape = d:IsA("Part") and d.Shape and d.Shape.Name or d.ClassName
			print(string.format("PART|%s|%s|%s|%g|%g|%g|%g|%g|%g|%g|%g|%g|%g|%g|%g|%g|%g|%g|%g|%g|%g|%g|%s",
				d:GetFullName(), d.ClassName, shape, d.Size.X, d.Size.Y, d.Size.Z, x, y, z,
				r00, r01, r02, r10, r11, r12, r20, r21, r22, c.R, c.G, c.B, d.Transparency or 0, d.Material.Name))
		end
	end
	for _, name in { "Baseplate", "SpawnLocation" } do
		assert(workspace:FindFirstChild(name) == nil, "template " .. name .. " should have been removed")
	end
	print("CHECK|parts=" .. count)
end
