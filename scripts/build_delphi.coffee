{ spawnSync } = require 'node:child_process'
path = require 'node:path'

run = (command, args) ->
  result = spawnSync command, args, stdio: 'inherit'
  throw result.error if result.error
  process.exit result.status if result.status isnt 0

if process.platform is 'win32'
  root = process.cwd().replace /\\/g, '/'
  match = root.match /^([A-Za-z]):(.*)$/
  throw new Error "Cannot map path to WSL: #{process.cwd()}" unless match
  linuxRoot = "/mnt/#{match[1].toLowerCase()}#{match[2]}"
  buildCommand = "cd \"#{linuxRoot}\" && mkdir -p dist && fpc -Mdelphi -FEdist -FUdist src/delphi/ChatCore.pas"
  run 'wsl.exe', ['--exec', 'bash', '-lc', buildCommand]
else
  run 'fpc', ['-Mdelphi', '-FEdist', '-FUdist', 'src/delphi/ChatCore.pas']
