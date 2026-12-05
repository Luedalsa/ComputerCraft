-- role.lua
-- Cambia el rol de esta computadora: actualiza su label y ejecuta update.lua,
-- que descarga common/ y la carpeta correspondiente al nuevo rol.
--
-- Uso:
--   role                      muestra el rol (label) actual
--   role <label> [destino]    cambia el rol, p. ej.: role miau.stock_manager
--
-- Los puntos del label son separadores de carpeta: "miau.stock_manager" -> miau/stock_manager/

local args = { ... }
local newLabel, dest = args[1], args[2]

-- Misma validacion que update.lua
local function validate(label)
    if label == "" then
        return false, "el label esta vacio"
    end
    if label:find("[^%w_%.%-]") then
        return false, "solo se permiten letras, numeros, '_', '-' y '.'"
    end
    if label:find("%.%.") or label:sub(1, 1) == "." or label:sub(-1) == "." then
        return false, "los puntos solo pueden separar carpetas (sin '..' ni al inicio o final)"
    end
    return true
end

local current = os.getComputerLabel()

if not newLabel then
    print("Rol actual: " .. (current or "(sin label)"))
    print("Uso: role <label> [destino]")
    print("Ejemplo: role miau.stock_manager")
    return
end

local ok, reason = validate(newLabel)
if not ok then
    printError("Label invalido: " .. reason)
    return
end

if not shell.resolveProgram("update") then
    printError("No se encontro update.lua en esta computadora")
    return
end

if current == newLabel then
    print("Ya tiene el rol '" .. newLabel .. "', se actualiza igualmente")
else
    os.setComputerLabel(newLabel)
    print("Rol: " .. (current or "(sin label)") .. " -> " .. newLabel)
end

-- update.lua reinicia la computadora al terminar
if dest then
    shell.run("update", dest)
else
    shell.run("update")
end
