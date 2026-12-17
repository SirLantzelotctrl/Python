-- Tiny helpers for building the UI in code: one look for every panel and button.

local TweenService = game:GetService("TweenService")

local Gui = {}

Gui.Font = Enum.Font.FredokaOne
Gui.Colors = {
	Cream = Color3.fromRGB(255, 244, 222),
	Paper = Color3.fromRGB(250, 236, 208),
	Brown = Color3.fromRGB(92, 58, 38),
	DarkBrown = Color3.fromRGB(58, 36, 26),
	Orange = Color3.fromRGB(255, 150, 60),
	Gold = Color3.fromRGB(255, 200, 70),
	Green = Color3.fromRGB(96, 200, 110),
	Red = Color3.fromRGB(230, 80, 80),
	Blue = Color3.fromRGB(80, 160, 255),
	Purple = Color3.fromRGB(150, 100, 240),
	Teal = Color3.fromRGB(60, 180, 170),
	Shadow = Color3.fromRGB(30, 18, 12),
	White = Color3.new(1, 1, 1),
}

function Gui.new(className: string, props: { [string]: any }?, children: { Instance }?): any
	local inst = Instance.new(className)
	if props then
		for k, v in props do
			if k ~= "Parent" then
				(inst :: any)[k] = v
			end
		end
	end
	if children then
		for _, c in children do
			c.Parent = inst
		end
	end
	if props and props.Parent then
		inst.Parent = props.Parent
	end
	return inst
end

function Gui.corner(parent: Instance, radius: number?): UICorner
	return Gui.new("UICorner", { CornerRadius = UDim.new(0, radius or 12), Parent = parent })
end

function Gui.stroke(parent: Instance, color: Color3?, thickness: number?): UIStroke
	return Gui.new("UIStroke", {
		Color = color or Gui.Colors.DarkBrown,
		Thickness = thickness or 3,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		Parent = parent,
	})
end

function Gui.textStroke(label: TextLabel | TextButton, thickness: number?)
	Gui.new("UIStroke", { Color = Gui.Colors.Shadow, Thickness = thickness or 2, ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual, Parent = label })
end

function Gui.label(props: { [string]: any }): TextLabel
	local defaults = {
		BackgroundTransparency = 1,
		Font = Gui.Font,
		TextColor3 = Gui.Colors.White,
		TextScaled = true,
		Text = "",
	}
	for k, v in props do
		if k ~= "MaxTextSize" then
			defaults[k] = v
		end
	end
	local l = Gui.new("TextLabel", defaults)
	local limit = Gui.new("UITextSizeConstraint", { MaxTextSize = props.MaxTextSize or 40, MinTextSize = 8 })
	limit.Parent = l
	return l
end

-- A chunky cartoon button. onClick runs on mouse and touch.
function Gui.button(props: { [string]: any }, onClick: () -> ()): TextButton
	local color = props.Color or Gui.Colors.Orange
	local b = Gui.new("TextButton", {
		Name = props.Name or "Button",
		Size = props.Size or UDim2.fromOffset(120, 44),
		Position = props.Position or UDim2.new(),
		AnchorPoint = props.AnchorPoint or Vector2.zero,
		BackgroundColor3 = color,
		AutoButtonColor = false,
		Font = Gui.Font,
		Text = props.Text or "",
		TextColor3 = Gui.Colors.White,
		TextScaled = true,
		LayoutOrder = props.LayoutOrder or 0,
		ZIndex = props.ZIndex or 1,
		Parent = props.Parent,
	})
	Gui.corner(b, props.Radius or 12)
	Gui.stroke(b, Gui.Colors.DarkBrown, 3)
	Gui.textStroke(b, 1.5)
	Gui.new("UITextSizeConstraint", { MaxTextSize = props.MaxTextSize or 30, MinTextSize = 8, Parent = b })
	Gui.new("UIPadding", {
		PaddingLeft = UDim.new(0, 6), PaddingRight = UDim.new(0, 6),
		PaddingTop = UDim.new(0, 4), PaddingBottom = UDim.new(0, 4),
		Parent = b,
	})
	local scale = Gui.new("UIScale", { Parent = b })
	b.MouseButton1Down:Connect(function()
		TweenService:Create(scale, TweenInfo.new(0.06), { Scale = 0.92 }):Play()
	end)
	local function release()
		TweenService:Create(scale, TweenInfo.new(0.12, Enum.EasingStyle.Back), { Scale = 1 }):Play()
	end
	b.MouseButton1Up:Connect(release)
	b.MouseLeave:Connect(release)
	b.Activated:Connect(function()
		if b:GetAttribute("Disabled") then
			return
		end
		onClick()
	end)
	return b
end

function Gui.setEnabled(b: TextButton, enabled: boolean, color: Color3?)
	b:SetAttribute("Disabled", not enabled)
	b.BackgroundColor3 = if enabled then (color or Gui.Colors.Green) else Color3.fromRGB(150, 140, 130)
end

function Gui.clear(container: Instance)
	for _, c in container:GetChildren() do
		if c:IsA("GuiObject") then
			c:Destroy()
		end
	end
end

function Gui.pop(obj: GuiObject)
	local scale = obj:FindFirstChildOfClass("UIScale") or Gui.new("UIScale", { Parent = obj })
	scale.Scale = 0.6
	TweenService:Create(scale, TweenInfo.new(0.25, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
end

return Gui
