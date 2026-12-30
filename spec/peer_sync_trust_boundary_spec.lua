local helpers = require("spec.helpers")

-- Security boundary for the peer-sync trust gate (Modules/PeerSync.lua,
-- isOfficerSender). peer_sync_spec.lua already covers accept-officer /
-- reject-member / reject-self / reject-not-guilded. This pins the EXACT
-- rank cutoff: the gate trusts guild rank index <= 2, so rank 3 (the rank
-- just outside the officer band) must be refused. An off-by-one here would
-- silently grant every mid-rank member authority to write arbitrary rows
-- into every officer's saved variables over the addon channel.

local function setup()
    local WGS = helpers.setup()
    helpers.loadLibDeflate()
    WGS:_ResetCompressionCache()
    WGS:_PeerMessageResetBuffer()
    WGS:_PeerSyncResetQueue()
    return WGS
end

local function fakeGuild(ranks)
    _G.IsInGuild = function() return true end
    local list = {}
    for name, rank in pairs(ranks) do list[#list + 1] = { name = name, rank = rank } end
    _G.GetNumGuildMembers = function() return #list end
    _G.GetGuildRosterInfo = function(i)
        local row = list[i]
        if not row then return nil end
        return row.name, "Rank", row.rank
    end
    _G.GetNormalizedRealmName = function() return "TestRealm" end
end

describe("PeerSync trust gate — rank cutoff", function()
    local WGS
    before_each(function()
        WGS = setup()
        fakeGuild({
            ["Gm-TestRealm"]      = 0,  -- GM
            ["Officer-TestRealm"] = 2,  -- highest trusted rank
            ["Nearly-TestRealm"]  = 3,  -- just outside the officer band
            ["Member-TestRealm"]  = 5,
            ["Tester-TestRealm"]  = 0,  -- us
        })
        _G.IsInRaid = function() return true end
    end)

    it("isOfficerSender trusts rank 0..2 and refuses rank 3+", function()
        local gate = WGS._PeerSync_IsOfficerSender
        assert.is_true(gate("Gm-TestRealm"))
        assert.is_true(gate("Officer-TestRealm"))
        assert.is_false(gate("Nearly-TestRealm"))   -- the boundary
        assert.is_false(gate("Member-TestRealm"))
        assert.is_false(gate("Ghost-TestRealm"))     -- not on the roster
    end)

    it("a rank-3 sender's delta is NOT applied end-to-end", function()
        local applied = false
        WGS:PeerSync_RegisterMerge("loot", function() applied = true; return "added" end)
        local chunks = assert(WGS:EncodePeerMessage({ table = "loot", row = { itemID = 1 } }))
        for _, c in ipairs(chunks) do
            WGS:PeerSync_HandleIncoming("Nearly-TestRealm", c, false)
        end
        assert.is_false(applied)
    end)
end)
