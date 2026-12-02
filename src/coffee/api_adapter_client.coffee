{ spawn } = require 'node:child_process'
path = require 'node:path'

class ApiAdapterClient
  constructor: (options = {}) ->
    @command = options.command ? process.env.PYTHON_EXECUTABLE ? (if process.platform is 'win32' then 'python' else 'python3')
    @args = options.args ? [path.resolve('api_adapter.py')]
    @spawnProcess = options.spawn ? spawn
    @child = null
    @pending = []
    @buffer = ''

  start: ->
    return this if @child

    @child = @spawnProcess @command, @args, stdio: ['pipe', 'pipe', 'inherit']
    @child.stdout.setEncoding 'utf8'
    @child.stdout.on 'data', (chunk) => @handleData chunk
    @child.stdin.on 'error', (error) => @failPending error
    @child.on 'error', (error) =>
      @child = null
      @failPending error
    @child.on 'exit', (code, signal) =>
      @child = null
      error = new Error "Python API adapter exited (code=#{code}, signal=#{signal})"
      @failPending error
    this

  request: (operation, params = {}) ->
    @start()
    new Promise (resolve, reject) =>
      @pending.push { resolve, reject }
      request = Object.assign {}, params, { operation }
      try
        @child.stdin.write "#{JSON.stringify(request)}\n"
      catch error
        @pending.pop()
        reject error

  handleData: (chunk) ->
    @buffer += chunk
    while (newline = @buffer.indexOf '\n') isnt -1
      line = @buffer.slice 0, newline
      @buffer = @buffer.slice newline + 1
      continue unless line.trim()
      pending = @pending.shift()
      unless pending
        @failPending new Error('Python API adapter returned an unsolicited response.')
        return
      try
        response = JSON.parse line
        if response.ok
          pending.resolve response.result
        else
          pending.reject new Error(response.error ? 'Python API adapter request failed.')
      catch error
        pending.reject error

  failPending: (error) ->
    for pending in @pending.splice 0
      pending.reject error

  close: ->
    return unless @child
    @child.stdin.end()
    @child = null

module.exports = { ApiAdapterClient }
