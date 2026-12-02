{ spawnSync } = require 'node:child_process'
path = require 'node:path'

toWslPath = (value) ->
  normalized = value.replace /\\/g, '/'
  match = normalized.match /^([A-Za-z]):(.*)$/
  throw new Error "Cannot map path to WSL: #{value}" unless match
  "/mnt/#{match[1].toLowerCase()}#{match[2]}"

runDelphiCore = (request) ->
  executable = path.join process.cwd(), 'dist', 'ChatCore'
  if process.platform is 'win32'
    command = 'wsl.exe'
    args = ['--exec', toWslPath(executable)]
  else
    command = executable
    args = []

  response = spawnSync command, args,
    input: JSON.stringify request
    encoding: 'utf8'
    maxBuffer: 100 * 1024 * 1024

  if response.error
    throw response.error
  if response.status isnt 0
    throw new Error response.stderr.trim() or "Delphi helper exited with status #{response.status}"

  JSON.parse(response.stdout)

module.exports = { runDelphiCore }
