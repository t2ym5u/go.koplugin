-- "Suggest a move": against the computer, on the human's turn, the
-- computer's rules of thumb mark a legal point for Black, without playing
-- it. It is never offered when the game is over, against a second human, or
-- on the computer's turn, and a move, a pass or a new game drops it, even
-- one still being worked out.
local DIR = debug.getinfo(1, "S").source:sub(2):match("(.*[/\\])") or "./"
package.path = DIR .. "common/?.lua;" .. DIR .. "?.lua;" .. package.path

describe("Go suggest a move", function()
    local saved = {}
    local Screen, Board

    -- Every other module is a stub: any field is another stub, and calling
    -- one returns its last argument, so Class:extend{} returns its table
    -- and _("x") returns "x".
    local function stub()
        return setmetatable({}, {
            __index = function(t, k) local s = stub(); rawset(t, k, s); return s end,
            __call  = function(_, a, b) if b ~= nil then return b end return a end,
        })
    end
    local function stubSearcher(name)
        return function() return stub() end, name
    end

    setup(function()
        for k, v in pairs(package.loaded) do saved[k] = v end
        for _, name in ipairs{ "screen_base", "menu_helper", "i18n", "grid_widget_base",
                                "ui/uimanager" } do
            package.loaded[name] = stub()
        end
        local searchers = package.searchers or package.loaders
        searchers[#searchers + 1] = stubSearcher
        Screen = dofile(DIR .. "screen.lua")
        Board = package.loaded[DIR .. "board"]
    end)

    teardown(function()
        local searchers = package.searchers or package.loaders
        for i = #searchers, 1, -1 do
            if searchers[i] == stubSearcher then table.remove(searchers, i) end
        end
        for k in pairs(package.loaded) do
            if saved[k] == nil then package.loaded[k] = nil end
        end
        for k, v in pairs(saved) do package.loaded[k] = v end
    end)

    -- A screen on a fresh 9×9 game against the computer (methods it does
    -- not define do nothing); deferred actions queue up in `pending` until
    -- run by hand, and cancelScheduled drops them as ScreenBase does.
    local function newScreen(settings)
        settings = settings or { opponent = "ai" }
        local scr
        scr = setmetatable({
            plugin = {
                getSetting  = function(_, k, d) if settings[k] == nil then return d end return settings[k] end,
                saveSetting = function(_, k, v) settings[k] = v end,
                saveState   = function() end,
            },
            board_widget = { refresh = function() end },
            pending      = {},
            schedule     = function(self, _, fn) self.pending[#self.pending + 1] = fn end,
            cancelScheduled = function(self) self.pending = {} end,
            buildLayout  = function(self) self.board_widget = { refresh = function() end,
                                                                  suggestion = self.suggestion } end,
            updateStatus = function(self, msg)
                if not msg and self.suggestion then msg = "Suggested move highlighted" end
                self.status = msg
            end,
        }, { __index = function(_, k)
            if Screen[k] ~= nil then return Screen[k] end
            -- Plain fields the screen keeps; anything else is a method that does nothing.
            if k == "suggestion" or k == "_suggest_seq" or k == "ai_thinking"
                or k == "status" then return nil end
            return function() end
        end })
        scr.board = Board:new()
        return scr
    end

    local function runPending(scr)
        local list = scr.pending
        scr.pending = {}
        for _, fn in ipairs(list) do fn() end
    end

    local function snapshot(b)
        local rows = {}
        for r = 1, b.n do rows[r] = table.concat(b.grid[r], "") end
        return table.concat(rows, "/") .. "|" .. b.turn
    end

    it("marks a legal point for Black and does not play it", function()
        local scr = newScreen()
        local before = snapshot(scr.board)
        scr:onSuggest()
        assert.equals("Thinking…", scr.status)
        assert.is_nil(scr.suggestion)
        runPending(scr)
        local m = scr.suggestion
        assert.is_table(m)
        assert.is_true(scr.board:isLegalMove(m.r, m.c, Board.BLACK))
        assert.same(m, scr.board_widget.suggestion)
        assert.equals(before, snapshot(scr.board))
        assert.equals("Suggested move highlighted", scr.status)
    end)

    it("points at a capture on offer", function()
        local scr = newScreen()
        local g = scr.board.grid
        g[5][5] = Board.WHITE
        g[4][5], g[6][5], g[5][4] = Board.BLACK, Board.BLACK, Board.BLACK
        scr:onSuggest()
        runPending(scr)
        assert.same({ r = 5, c = 6 }, scr.suggestion)
    end)

    it("is not offered when the game is over, against a human, or on the computer's turn", function()
        local scr = newScreen{ opponent = "human" }
        assert.is_false(scr:canSuggest())
        scr:onSuggest()
        assert.equals(0, #scr.pending)

        scr = newScreen()
        scr.board.turn = "white"
        assert.is_false(scr:canSuggest())

        scr = newScreen()
        scr.board.status = "ended"
        assert.is_false(scr:canSuggest())
        scr:onSuggest()
        assert.equals(0, #scr.pending)
    end)

    it("is dropped by a new game, even while being worked out", function()
        local scr = newScreen()
        scr:onSuggest()
        local stale = scr.pending[1]
        scr:onNewGame()
        assert.equals(0, #scr.pending)
        stale()
        assert.is_nil(scr.suggestion)

        scr:onSuggest()
        runPending(scr)
        assert.is_table(scr.suggestion)
        scr:onNewGame()
        assert.is_nil(scr.suggestion)
        assert.is_nil(scr.board_widget.suggestion)
    end)

    it("is cleared by the move played or a pass", function()
        local scr = newScreen()
        scr:onSuggest()
        runPending(scr)
        local m = scr.suggestion
        scr:onCellAction(m.r, m.c)
        assert.is_nil(scr.suggestion)
        assert.is_nil(scr.board_widget.suggestion)

        scr = newScreen()
        scr:onSuggest()
        runPending(scr)
        scr:onPass()
        assert.is_nil(scr.suggestion)
    end)
end)
