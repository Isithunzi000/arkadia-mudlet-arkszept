-- Runtime wyłącznie dla roboczego pomiaru; nie jest pakowany do pluginu.
local output_dir = os.getenv("ARKSZEPT_COVERAGE_OUT")
if output_dir and output_dir ~= "" and not _G.__cov_runtime_loaded then
  _G.__cov_runtime_loaded = true
  local counts = {}
  local loop_stacks = {}
  local sequence = 0
  local flushed = false

  local function cell(id, size)
    local value = counts[id]
    if not value then
      value = {}
      for index = 1, size do value[index] = 0 end
      counts[id] = value
    end
    return value
  end

  function _G.__cov_line(id)
    local value = counts[id]
    if value then
      value[1] = value[1] + 1
    else
      counts[id] = {1}
    end
  end

  _G.__cov_function = _G.__cov_line

  function _G.__cov_cond(id, value)
    local counter = cell(id, 2)
    local index = value and 1 or 2
    counter[index] = counter[index] + 1
    return value
  end

  function _G.__cov_cond_false(id, value)
    if value then error('dowod falszywosci warunku zostal naruszony: ' .. tostring(id)) end
    __cov_line(id)
    return value
  end

  function _G.__cov_cond_true(id, value)
    if not value then error('dowod prawdziwosci warunku zostal naruszony: ' .. tostring(id)) end
    __cov_line(id)
    return value
  end

  function _G.__cov_logic_short_circuit(id, value)
    if not value then error('dowod skrocenia operatora or zostal naruszony: ' .. tostring(id)) end
    __cov_line(id)
    return value
  end

  function _G.__cov_logic_left(id, is_and, value)
    local truthy = not not value
    local short_circuit = (is_and and not truthy) or ((not is_and) and truthy)
    if short_circuit then
      local counter = cell(id, 2)
      counter[1] = counter[1] + 1
    end
    return value
  end

  function _G.__cov_logic_right(id, value)
    local counter = cell(id, 2)
    counter[2] = counter[2] + 1
    return value
  end

  function _G.__cov_logic_evaluated(id, value)
    __cov_line(id)
    return value
  end

  function _G.__cov_for_enter(id)
    local counter = cell(id, 2)
    local stack = loop_stacks[id]
    if not stack then stack = {} loop_stacks[id] = stack end
    stack[#stack + 1] = counter[1]
  end

  function _G.__cov_for_taken(id)
    local counter = cell(id, 2)
    counter[1] = counter[1] + 1
  end

  function _G.__cov_for_exit(id)
    local counter = cell(id, 2)
    local stack = loop_stacks[id]
    local before = stack and stack[#stack]
    if before == nil then error('nieparzysty koniec pętli pokrycia: ' .. tostring(id)) end
    stack[#stack] = nil
    if counter[1] == before then counter[2] = counter[2] + 1 end
  end

  local function quote(value)
    return '"' .. value:gsub('[%z\1-\31\\"]', function(char)
      local escapes = {['"'] = '\\"', ['\\'] = '\\\\', ['\b'] = '\\b',
        ['\f'] = '\\f', ['\n'] = '\\n', ['\r'] = '\\r', ['\t'] = '\\t'}
      return escapes[char] or string.format('\\u%04x', string.byte(char))
    end) .. '"'
  end

  local function encode_hits()
    local keys = {}
    for key in pairs(counts) do keys[#keys + 1] = key end
    table.sort(keys)
    local parts = {}
    for _, numeric_key in ipairs(keys) do
      local key = tostring(numeric_key)
      local values = counts[numeric_key]
      local numbers = {}
      for index = 1, #values do numbers[index] = tostring(values[index]) end
      parts[#parts + 1] = quote(key) .. ':[' .. table.concat(numbers, ',') .. ']'
    end
    return '{"hits":{' .. table.concat(parts, ',') .. '},"schemaVersion":1}'
  end

  function _G.__cov_flush()
    if flushed then return true end
    flushed = true
    sequence = sequence + 1
    local identity = tostring({}):match('0x(%x+)') or tostring(os.time())
    local path = output_dir .. '/lua-' .. tostring(os.time()) .. '-' .. identity .. '-' .. sequence .. '.json'
    local temporary = path .. '.tmp'
    local handle, message
    for _ = 1, 4 do
      handle, message = io.open(temporary, 'w')
      if handle or tostring(message) ~= 'Resource temporarily unavailable' then break end
    end
    if not handle then error('nie można zapisać pokrycia: ' .. tostring(message)) end
    handle:write(encode_hits(), '\n')
    handle:close()
    local renamed, rename_message = os.rename(temporary, path)
    if not renamed then error('nie można opublikować pokrycia: ' .. tostring(rename_message)) end
    return true
  end

  local original_exit = os.exit
  os.exit = function(...)
    _G.__cov_flush()
    return original_exit(...)
  end

  local original_loadfile = loadfile
  local original_dofile = dofile
  local root = os.getenv('ARKSZEPT_COVERAGE_ROOT')
  local instrumented = os.getenv('ARKSZEPT_COVERAGE_INSTRUMENTED') or os.getenv('ARKSZEPT_COVERAGE_INSTR')

  local function redirected(path)
    if type(path) ~= 'string' or not root or not instrumented then return path end
    local absolute = path
    if not absolute:match('^/') then absolute = root .. '/' .. absolute end
    absolute = absolute:gsub('/%./', '/')
    local prefix = root:gsub('/$', '') .. '/'
    if absolute:sub(1, #prefix) ~= prefix then return path end
    local candidate = instrumented .. '/' .. absolute:sub(#prefix + 1)
    local handle = io.open(candidate, 'r')
    if handle then handle:close(); return candidate end
    return path
  end

  -- Wbudowany loader require nie korzysta z globalnego loadfile. Zastąp
  -- standardowy searcher Lua, aby także moduły znalezione przez package.path
  -- były wykonywane z instrumentowanego drzewa.
  if type(package) == 'table' and type(package.loaders) == 'table'
      and type(package.loaders[2]) == 'function' then
    local original_package_loader = package.loaders[2]
    package.loaders[2] = function(name)
      local module_path = name:gsub('%.', '/')
      for template in package.path:gmatch('[^;]+') do
        local path = template:gsub('%?', module_path)
        local candidate = redirected(path)
        local handle = io.open(candidate, 'r')
        if handle then
          handle:close()
          return original_loadfile(candidate)
        end
      end
      return original_package_loader(name)
    end
  end

  loadfile = function(path, ...)
    if path == nil then return original_loadfile(path, ...) end
    return original_loadfile(redirected(path), ...)
  end

  dofile = function(path)
    return original_dofile(redirected(path))
  end
end
