local trace = CreateConVar("hg_seqtrace", "0", FCVAR_ARCHIVE, "Print the Lua caller when a sequence is set on an entity without a loaded model", 0, 1)

local ENT = FindMetaTable("Entity")
local seen = {}

local function wrap(name)
	local original = ENT[name]

	ENT[name] = function(self, ...)
		if trace:GetBool() and IsValid(self) and self:GetSequenceCount() <= 0 then
			local info = debug.getinfo(2, "Sl")
			local key = string.format("%s %s %s:%s", SERVER and "SV" or "CL", self:GetClass(), info and info.short_src or "?", info and info.currentline or 0)

			if not seen[key] then
				seen[key] = true
				print(string.format("[SeqTrace] %s.%s model=%q", key, name, self:GetModel() or ""))
			end
		end

		return original(self, ...)
	end
end

wrap("ResetSequence")
wrap("SetSequence")
