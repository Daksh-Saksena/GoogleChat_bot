{ spawnSync } = require 'node:child_process'
path = require 'node:path'

toWslPath = (value) ->
  normalized = value.replace /\\/g, '/'
  match = normalized.match /^([A-Za-z]):(.*)$/
  throw new Error "Cannot map path to WSL: #{value}" unless match
  "/mnt/#{match[1].toLowerCase()}#{match[2]}"

runBotRules = (checks) ->
  scriptPath = path.join process.cwd(), 'bin', 'bot_rules.pl'
  if process.platform is 'win32'
    command = 'wsl.exe'
    args = ['--exec', 'perl', toWslPath(scriptPath)]
  else
    command = 'perl'
    args = [scriptPath]

  response = spawnSync command, args,
    input: JSON.stringify { checks }
    encoding: 'utf8'

  if response.error
    throw response.error
  if response.status isnt 0
    throw new Error response.stderr.trim() or "Perl rule process exited with status #{response.status}"

  JSON.parse(response.stdout)

module.exports = { runBotRules }
