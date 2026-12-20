-- Mapped ONLY by tests.project.json; never runs in the production project.
local RunService = game:GetService("RunService")
local TestService = game:GetService("TestService")
if not RunService:IsStudio() then
	return
end
assert(TestService.Enabled, "Run this disposable place in Studio test mode")

local catalog = require(game:GetService("ReplicatedStorage").Eldoria.ItemData)
local cases = require(script.Parent.CatalogCases)
local suite = TestService:RegisterSuite("Eldoria catalog")
for _, case in ipairs(cases) do
	suite:RegisterTest(case.name, function()
		case.run(catalog)
	end)
end
local result = TestService:RunTestsAsync()
print(result.Summary)
assert(result.Failed == 0 and result.Passed == #cases, "Catalog test suite failed or did not run")
