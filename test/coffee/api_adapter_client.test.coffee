{ EventEmitter } = require 'node:events'
{ PassThrough, Writable } = require 'node:stream'
{ deepStrictEqual, rejects, strictEqual } = require 'node:assert'
{ test } = require 'node:test'
{ ApiAdapterClient } = require '../../src/coffee/api_adapter_client'

makeChild = (handler) ->
  child = new EventEmitter
  child.stdout = new PassThrough
  child.stdin = new Writable
    write: (chunk, encoding, callback) ->
      handler JSON.parse(chunk.toString()), child
      callback()
  child

test 'adapter client serializes requests and resolves JSON-line responses', ->
  calls = []
  child = makeChild (request, child) ->
    calls.push request
    child.stdout.write JSON.stringify(ok: true, result: { count: calls.length }) + '\n'
  client = new ApiAdapterClient spawn: -> child

  first = await client.request 'list_messages', parent: 'spaces/a'
  second = await client.request 'get_message', name: 'spaces/a/messages/1'

  strictEqual first.count, 1
  strictEqual second.count, 2
  deepStrictEqual calls, [
    { operation: 'list_messages', parent: 'spaces/a' }
    { operation: 'get_message', name: 'spaces/a/messages/1' }
  ]

test 'adapter client surfaces API errors and process exits', ->
  child = makeChild (request, child) ->
    child.stdout.write JSON.stringify(ok: false, error: 'API failure') + '\n'
  client = new ApiAdapterClient spawn: -> child
  await rejects client.request('create_message'), /API failure/

  child = makeChild -> null
  client = new ApiAdapterClient spawn: -> child
  pending = client.request 'list_messages'
  child.emit 'exit', 1, null
  await rejects pending, /exited \(code=1/

test 'adapter client rejects pending requests when stdin fails', ->
  child = makeChild -> null
  client = new ApiAdapterClient spawn: -> child
  pending = client.request 'list_messages'
  child.stdin.emit 'error', new Error('broken pipe')
  await rejects pending, /broken pipe/
