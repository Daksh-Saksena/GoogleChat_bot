{ strictEqual } = require 'node:assert'
{ test } = require 'node:test'
{ ApiAdapterClient } = require '../../src/coffee/api_adapter_client'

test 'API adapter client forwards operations to the in-process adapter', ->
  calls = []
  adapter =
    dispatch: (request) ->
      calls.push request
      Promise.resolve { messages: [] }

  client = new ApiAdapterClient { adapter }
  result = await client.request 'list_messages', parent: 'spaces/a'

  strictEqual result.messages.length, 0
  strictEqual calls.length, 1
  strictEqual calls[0].operation, 'list_messages'
  strictEqual calls[0].parent, 'spaces/a'

test 'API adapter client defers constructing the Google client until first use', ->
  initialized = false
  adapter =
    dispatch: -> Promise.resolve { ready: true }
  client = new ApiAdapterClient
    adapterFactory: ->
      initialized = true
      adapter

  strictEqual initialized, false
  result = await client.request 'list_messages', parent: 'spaces/a'

  strictEqual result.ready, true
  strictEqual initialized, true
