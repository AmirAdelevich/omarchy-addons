-- Копирование, вставка, вырезание и «выделить всё» при любой раскладке.
--
-- Omarchy шлёт в активное окно CTRL+C и CTRL+SHIFT+V по ИМЕНИ клавиши. Hyprland
-- ищет это имя в текущей раскладке: при русской там нет ни C, ни V, поэтому
-- dispatch падает с "send_key_state: key not found" — вставка не происходит,
-- и в консоли вылезает ошибка.
--
-- Код клавиши раскладке не подчиняется: code:38 = A, code:53 = X, code:54 = C,
-- code:55 = V (код XKB = код evdev + 8). Поэтому коды и отправляем.

local function send_code_once(mods, code)
  return function()
    hl.dispatch(hl.dsp.send_key_state({ mods = mods, key = code, state = "down" }))

    hl.timer(function()
      hl.dispatch(hl.dsp.send_key_state({ mods = mods, key = code, state = "up" }))
    end, { timeout = 50, type = "oneshot" })
  end
end

-- Та же проверка терминала, что у Omarchy: тег static/dynamic с хвостом "*".
local function in_terminal()
  local window = hl.get_active_window()
  if not window then
    return false
  end

  for _, tag in ipairs(window.tags or {}) do
    if tag:gsub("%*$", "") == "terminal" then
      return true
    end
  end

  return false
end

local function universal(default_mods, default_code, terminal_mods, terminal_code)
  return function()
    if in_terminal() then
      send_code_once(terminal_mods, terminal_code)()
    else
      send_code_once(default_mods, default_code)()
    end
  end
end

local copy = universal("CTRL", "code:54", "CTRL SHIFT", "code:54")
local paste = universal("CTRL", "code:55", "CTRL SHIFT", "code:55")

o.rebind("SUPER + C", "Universal copy", copy)
o.rebind("SUPER + V", "Universal paste", paste)
o.rebind("SUPER + X", "Universal cut", send_code_once("CTRL", "code:53"))
o.rebind("SUPER + A", "Select all", send_code_once("CTRL", "code:38"))

-- Скрипты вставляют так же: hyprctl dispatch 'o.universal_paste'.
o.universal_paste = paste
