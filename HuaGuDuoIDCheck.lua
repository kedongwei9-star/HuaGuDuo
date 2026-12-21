-- HuaGuDuoIDCheck.lua  (临时ID核验工具, 上架前删除)
-- 多版本自适应 (MoP 5.5.4 / TBC 2.5.6 / 经典60 1.15.9 共用; WLK时光服3.8.0 同逻辑)
-- 版本分支: 无(原样复制; 仅用 GetSpellInfo/GetItemInfo, 无版本敏感API; 占位宏阈值 >=8000000 已覆盖新约定 9000001)
-- 用法: /lyid   遍历全部 APL 的 S/B/Config/ActionList 里的数字ID,
--       用 GetSpellInfo 核验; 非技能且非物品且非占位宏(>=8000000) 的打印 NIL 可疑项。

local function normNum(v)
    if type(v) == "number" then return v end
    if type(v) == "string" then local n = tonumber(v); return n end
    return nil
end

SLASH_LYID1, SLASH_LYID2 = "/lyid", "/ly idcheck"
SlashCmdList.LYID = function()
    local checked = {}
    local function check(id, src)
        if not id or id <= 0 then return end
        if id >= 8000000 then return end -- 占位宏(如 9999998 爆发)
        if checked[id] then return end
        checked[id] = true
        local name = GetSpellInfo(id)
        if name then return end -- 有效技能
        local it = GetItemInfo(id)
        if it then return end -- 物品(正常)
        print(string.format("NIL %d   [%s]", id, src))
    end

    local total = 0
    local ap = HuaGuDuo.APLs or {}
    for cls, st in pairs(ap) do
        if type(st) == "table" then
            for spec, apl in pairs(st) do
                if type(apl) == "table" then
                    local src = cls .. "." .. spec
                    if type(apl.S) == "table" then
                        for k, v in pairs(apl.S) do
                            local id = normNum(v)
                            if id then total = total + 1; check(id, src .. ".S." .. tostring(k)) end
                        end
                    end
                    if type(apl.B) == "table" then
                        for k, v in pairs(apl.B) do
                            local id = normNum(v)
                            if id then total = total + 1; check(id, src .. ".B." .. tostring(k)) end
                        end
                    end
                    if type(apl.Config) == "table" and type(apl.Config.Spells) == "table" then
                        for k, v in pairs(apl.Config.Spells) do
                            if type(v) == "table" then
                                local id = normNum(v.ID)
                                if id then total = total + 1; check(id, src .. ".C." .. tostring(k)) end
                            else
                                local id = normNum(v)
                                if id then total = total + 1; check(id, src .. ".C." .. tostring(k)) end
                            end
                        end
                    end
                    if type(apl.ActionList) == "table" then
                        for i, row in ipairs(apl.ActionList) do
                            if type(row) == "table" then
                                -- 跳过 macro 行: 其ID是偏移编码(CLIP/FOCUS)/占位宏/槽位/物品, 非真实技能
                                local typ = row[2]
                                if typ ~= "macro" then
                                    local id = normNum(row[1])
                                    if id then total = total + 1; check(id, src .. ".AL[" .. i .. "]") end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    print(string.format("ID核验完成: 共检查 %d 个ID, 可疑NIL如上(无输出则全部有效)", total))
end
