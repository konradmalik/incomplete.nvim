local inc = require("incomplete")
local utils = require("test.utils")
local original_rtp = vim.o.rtp
local original_ve = vim.o.virtualedit

---@return integer
local function get_window(bufnr)
    local winid = vim.api.nvim_open_win(bufnr, true, { split = "right" })
    finally(function() vim.api.nvim_win_close(winid, true) end)
    return winid
end

describe("in incomplete module", function()
    local bufnr
    before_each(function()
        vim.o.rtp = "./test," .. vim.o.rtp
        -- allow the cursor after the last char, like in insert mode
        vim.o.virtualedit = "onemore"

        bufnr = vim.api.nvim_create_buf(true, false)
        vim.bo[bufnr].filetype = "go"
        vim.api.nvim_set_current_buf(bufnr)
    end)
    after_each(function()
        vim.o.rtp = original_rtp
        vim.o.virtualedit = original_ve
        vim.api.nvim_buf_delete(bufnr, { force = true })
    end)

    it("compfunc returns proper start", function()
        -- act
        local actual_column = inc.completefunc(1, "")

        -- assert
        assert.are.same(0, actual_column)
    end)

    it("compfunc start includes typed prefix", function()
        -- arrange
        utils.set_line_before_cursor(bufnr, "  foo shr")

        -- act
        local actual_column = inc.completefunc(1, "")

        -- assert
        assert.are.same(6, actual_column)
    end)

    it("compfunc start falls back to keyword when no snippet matches non-blank text", function()
        -- arrange
        utils.set_line_before_cursor(bufnr, "foo(shr")

        -- act
        local actual_column = inc.completefunc(1, "")

        -- assert
        assert.are.same(4, actual_column)
    end)

    it("compfunc filters by base", function()
        -- act
        local actual_snippets = inc.completefunc(0, "shr")

        -- assert
        assert.are.same(
            { "shrug" },
            vim.tbl_map(function(i) return i.word end, actual_snippets.words)
        )
    end)

    it("compfunc filters by base fuzzily when completeopt has fuzzy", function()
        -- arrange
        local original_cot = vim.o.completeopt
        finally(function() vim.o.completeopt = original_cot end)
        vim.o.completeopt = "menuone,fuzzy"

        -- act
        local actual_snippets = inc.completefunc(0, "shg")

        -- assert
        assert.are.same(
            { "shrug" },
            vim.tbl_map(function(i) return i.word end, actual_snippets.words)
        )
    end)

    it("compfunc supports compound filetypes", function()
        -- arrange
        vim.bo[bufnr].filetype = "go.org"

        -- act
        local actual_snippets = inc.completefunc(0, "")

        -- assert
        assert.are.same(9, #actual_snippets.words)
    end)

    it("compfunc returns proper items for unknown type", function()
        -- arrange
        vim.bo[bufnr].filetype = "something"

        -- act
        local actual_snippets = inc.completefunc(0, "")

        -- assert
        assert.are.same(3, #actual_snippets.words)
    end)

    it("compfunc returns proper items for known type", function()
        -- act
        local actual_snippets = inc.completefunc(0, "")

        -- assert
        assert.are.same(7, #actual_snippets.words)
    end)

    it("compfunc has caching", function()
        -- arrange
        vim.o.rtp = original_rtp

        -- act
        local actual_snippets = inc.completefunc(0, "")

        -- assert
        assert.are.same(7, #actual_snippets.words)
    end)

    it("reload clears the cache", function()
        -- arrange
        inc.completefunc(0, "")
        vim.o.rtp = original_rtp

        -- act
        inc.reload()
        local actual_snippets = inc.completefunc(0, "")

        -- assert
        assert.are.same(0, #actual_snippets.words)
        inc.reload()
    end)

    it("extend_filetype adds snippets", function()
        -- arrange
        inc.extend_filetype(vim.bo[bufnr].filetype, { "org" })

        -- act
        local actual_snippets = inc.completefunc(0, "")

        -- assert
        assert.are.same(9, #actual_snippets.words)
    end)

    it("extend_filetype does not duplicate snippets", function()
        -- arrange
        inc.extend_filetype(vim.bo[bufnr].filetype, { "go", "all" })

        -- act
        local actual_snippets = inc.completefunc(0, "")

        -- assert
        assert.are.same(7, #actual_snippets.words)
    end)

    it("extend_filetype calls are not stateful", function()
        -- arrange
        inc.extend_filetype(vim.bo[bufnr].filetype, {})

        -- act
        local actual_snippets = inc.completefunc(0, "")

        -- assert
        assert.are.same(7, #actual_snippets.words)
    end)

    it("_handle_autocmd works for 'accepted'", function()
        -- arrange
        local winid = get_window(bufnr)
        local completed_item = utils.simulate_complete_done(winid, bufnr, "body")

        -- act
        inc._handle_autocmd(completed_item, "accept")

        -- assert
        local expected_lines = { "body" }
        local actual_lines = utils.get_buf_lines(bufnr)
        assert.are.same(expected_lines, actual_lines)
    end)

    it("_handle_autocmd does nothing for other reasons", function()
        -- arrange
        local winid = get_window(bufnr)
        local completed_item = utils.simulate_complete_done(winid, bufnr, "body")

        -- act
        inc._handle_autocmd(completed_item, "other")

        -- assert
        local expected_lines = { "word" }
        local actual_lines = utils.get_buf_lines(bufnr)
        assert.are.same(expected_lines, actual_lines)
    end)

    it("_handle_autocmd works for multi-line bodies", function()
        -- arrange
        local winid = get_window(bufnr)
        local completed_item =
            utils.simulate_complete_done(winid, bufnr, "body line 1\nbody line 2\nbody line 3")

        -- act
        inc._handle_autocmd(completed_item, "accept")

        -- assert
        local expected_lines = { "body line 1", "body line 2", "body line 3" }
        local actual_lines = utils.get_buf_lines(bufnr)
        assert.are.same(expected_lines, actual_lines)
    end)

    it("_handle_autocmd does not delete text that is not the inserted word", function()
        -- arrange
        local winid = get_window(bufnr)
        local completed_item = utils.simulate_complete_done(winid, bufnr, "body")
        vim.api.nvim_buf_set_lines(bufnr, 0, 1, true, { "wo" })
        vim.api.nvim_win_set_cursor(winid, { 1, 2 })
        local notify = vim.notify
        finally(function() vim.notify = notify end)
        vim.notify = function() end

        -- act
        inc._handle_autocmd(completed_item, "accept")

        -- assert
        assert.are.same({ "wo" }, utils.get_buf_lines(bufnr))
    end)

    it("_handle_autocmd keeps the word when the snippet cannot be parsed", function()
        -- arrange
        local winid = get_window(bufnr)
        local completed_item = utils.simulate_complete_done(winid, bufnr, "${1:unclosed")
        local message
        local notify = vim.notify
        vim.notify = function(msg) message = msg end
        finally(function() vim.notify = notify end)

        -- act
        inc._handle_autocmd(completed_item, "accept")

        -- assert
        assert.are.same({ "word" }, utils.get_buf_lines(bufnr))
        assert.are.same({ 1, 4 }, vim.api.nvim_win_get_cursor(winid))
        assert.are.same("incomplete: cannot parse snippet 'word'", message)
    end)
end)
