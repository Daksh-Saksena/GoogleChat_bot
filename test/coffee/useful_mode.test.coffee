{ deepStrictEqual, ok, strictEqual, throws, rejects } = require 'node:assert'
{ test } = require 'node:test'
{
  MAX_SEARCH_MESSAGES
  SONNY_UNUSEFUL_MODEL
  USEFUL_MODE_TOOLS
  parse_semi_useful_request
  parse_useful_request
  run_semi_useful_assistant
  run_sonny_unuseful_assistant
  run_useful_assistant
  search_chat_messages
} = require '../../src/coffee/useful_mode'

test 'parses useful requests case-insensitively with optional mention and punctuation', ->
  strictEqual parse_useful_request('Sonny useful, look this up'), 'look this up'
  strictEqual parse_useful_request('@SONNY USEFUL: what did we decide?'), 'what did we decide?'
  strictEqual parse_useful_request('  @sonny useful -  hello  '), 'hello'

test 'only parses useful prefixes at the beginning and rejects non-text input', ->
  strictEqual parse_useful_request('hey Sonny useful look this up'), null
  strictEqual parse_useful_request('Sonny usefulness please'), null
  strictEqual parse_useful_request(null), null

test 'parses semi-useful variants without capturing them as useful requests', ->
  strictEqual parse_semi_useful_request('Sonny semi-useful, why is the sky blue?'), 'why is the sky blue?'
  strictEqual parse_semi_useful_request('sonny semi useful tell me about quantum physics'), 'tell me about quantum physics'
  strictEqual parse_semi_useful_request('@Sonny semi-useful: who invented the wheel?'), 'who invented the wheel?'
  strictEqual parse_semi_useful_request('Sonny useful, why is the sky blue?'), null
  strictEqual parse_useful_request('Sonny semi-useful, why is the sky blue?'), null
  strictEqual parse_useful_request('Sonny semi useful, why is the sky blue?'), null
  strictEqual parse_semi_useful_request(undefined), null

test 'ranks matching messages and keeps sender IDs', ->
  messages = [
    {
      name: 'spaces/s/messages/1'
      createTime: '2026-11-02T10:00:00Z'
      sender: { name: 'users/1', displayName: 'Alex' }
      text: 'We chose the blue design for the website.'
    }
    {
      name: 'spaces/s/messages/2'
      createTime: '2026-11-02T11:00:00Z'
      sender: { name: 'users/2', displayName: 'Alex' }
      text: 'The website launch is next week.'
    }
    { name: 'spaces/s/messages/3', sender: { name: 'users/3', displayName: 'Sam' }, text: 'Lunch was nice.' }
  ]

  results = search_chat_messages(messages, 'website design')
  strictEqual results[0].sender_id, 'users/1'
  ok results[0].text.includes('blue design')
  strictEqual results.length, 2
  strictEqual results[0].relevance, 2

test 'bounds history to the first 1000 input messages', ->
  messages = Array(MAX_SEARCH_MESSAGES).fill({ text: 'needle' })
  messages.push { text: 'needle from older history' }
  results = search_chat_messages(messages, 'needle')
  strictEqual results.length, 5
  strictEqual(JSON.stringify(results).includes('older history'), false)

test 'handles search stop words, invalid queries, and bounded result limits', ->
  deepStrictEqual search_chat_messages([{ text: 'the and of' }], 'the and'), []
  throws (-> search_chat_messages([], 42)), /query must be text/
  strictEqual search_chat_messages([{ text: 'match' }], 'match', 0).length, 1
  strictEqual search_chat_messages(
    Array.from({ length: 12 }, (_, index) -> { text: "match #{index}", createTime: "2026-11-#{index + 1}" })
    'match'
    100
  ).length, 10

test 'uses case-insensitive matching and code-point-safe result truncation', ->
  results = search_chat_messages(
    [{ text: 'Straße 😊' + 'x'.repeat(2100), sender: { email: 'alex@example.com' } }]
    'STRASSE'
  )
  strictEqual results[0].sender, 'Unknown'
  strictEqual results[0].sender_id, 'alex@example.com'
  strictEqual Array.from(results[0].text).length, 2000
  strictEqual results[0].text.includes('\uFFFD'), false

test 'tool definitions expose the supported search and chat actions', ->
  names = USEFUL_MODE_TOOLS.map((tool) -> tool.name or tool.type)
  ok names.includes('web_search')
  ok names.includes('search_chat_history')
  ok names.includes('post_chat_message')
  ok names.includes('create_poll')
  ok names.includes('clip_recent_messages')
  ok names.includes('summarize_recent_chat')
  strictEqual USEFUL_MODE_TOOLS.find((tool) -> tool.name is 'create_poll').parameters.additionalProperties, false

test 'executes function tools and returns the final answer', ->
  call = { type: 'function_call', name: 'search_chat_history', arguments: '{"query":"website"}', call_id: 'call-1' }
  responses =
    calls: []
    items: [
      { output: [call], output_text: '' }
      { output: [{ type: 'message' }], output_text: 'We chose the blue design.' }
    ]
    create: (kwargs) ->
      @calls.push kwargs
      @items.shift()
  client = { responses }
  tool_calls = []

  answer = await run_useful_assistant(
    client
    'test-model'
    'What did we decide?'
    search_chat_history: (tool_arguments) ->
      tool_calls.push tool_arguments
      [{ text: 'blue design' }]
  )
  strictEqual answer, 'We chose the blue design.'
  deepStrictEqual tool_calls, [{ query: 'website' }]
  deepStrictEqual responses.calls[1].input.at(-1),
    {
      type: 'function_call_output'
      call_id: 'call-1'
      output: JSON.stringify({ ok: true, result: [{ text: 'blue design' }] })
    }
  deepStrictEqual responses.calls[0].input[0], { role: 'user', content: 'What did we decide?' }

test 'returns tool errors to the Responses API and continues to a final response', ->
  responses =
    calls: []
    create: (kwargs) ->
      @calls.push kwargs
      if @calls.length is 1
        { output: [
          { type: 'function_call', name: 'missing', arguments: '{}', call_id: 'unsupported' }
          { type: 'function_call', name: 'search_chat_history', arguments: '{', call_id: 'invalid-json' }
        ], output_text: '' }
      else
        { output: [], output_text: 'Done.' }

  strictEqual await run_useful_assistant({ responses }, 'model', 'request', {}), 'Done.'
  tool_outputs = responses.calls[1].input.filter((item) -> item.type is 'function_call_output')
  deepStrictEqual JSON.parse(tool_outputs[0].output), { ok: false, error: 'Unsupported useful-mode action: missing' }
  strictEqual JSON.parse(tool_outputs[1].output).ok, false

test 'captures handler failures and serializes an undefined tool result as null', ->
  calls = []
  client =
    responses:
      create: (kwargs) ->
        calls.push kwargs
        if calls.length is 1
          { output: [
            { type: 'function_call', name: 'type_error', arguments: '{}', call_id: 'type-error' }
            { type: 'function_call', name: 'runtime_error', arguments: '{}', call_id: 'runtime-error' }
            { type: 'function_call', name: 'empty_result', arguments: '{}', call_id: 'empty-result' }
          ], output_text: '' }
        else
          { output: [], output_text: 'Finished.' }
  originalLog = console.log
  console.log = ->
  try
    strictEqual await run_useful_assistant(
      client
      'model'
      'request'
      type_error: -> throw new TypeError('bad input')
      runtime_error: -> throw new Error('network failed')
      empty_result: ->
    ), 'Finished.'
  finally
    console.log = originalLog
  outputs = calls[1].input.filter((item) -> item.type is 'function_call_output').map((item) -> JSON.parse(item.output))
  deepStrictEqual outputs, [
    { ok: false, error: 'bad input' }
    { ok: false, error: 'runtime_error failed: network failed' }
    { ok: true, result: null }
  ]

test 'rejects empty answers and the sixth tool round', ->
  emptyClient =
    responses:
      create: -> { output: [], output_text: '  ' }
  await rejects (-> run_useful_assistant(emptyClient, 'model', 'request', {})), /empty response/

  calls = 0
  toolCall = { type: 'function_call', name: 'search_chat_history', arguments: '{}', call_id: 'repeat' }
  repeatingClient =
    responses:
      create: ->
        calls += 1
        { output: [toolCall], output_text: '' }
  handled = 0
  await rejects(
    (-> run_useful_assistant(repeatingClient, 'model', 'request', search_chat_history: -> handled += 1))
    /5-round tool limit/
  )
  strictEqual calls, 6
  strictEqual handled, 5

test 'runs the semi-useful assistant and rejects an empty response', ->
  received = null
  client =
    responses:
      create: (kwargs) ->
        received = kwargs
        { output_text: ' A farrago of misconceptions, my dear fellow. ' }
  answer = await run_semi_useful_assistant(client, 'test-model', 'Is water wet?')
  strictEqual answer, 'A farrago of misconceptions, my dear fellow.'
  strictEqual received.model, 'test-model'
  deepStrictEqual received.input, [{ role: 'user', content: 'Is water wet?' }]
  await rejects(
    (-> run_semi_useful_assistant({ responses: { create: -> { output_text: '  ' } } }, 'model', 'request'))
    /empty response/
  )

test 'uses gpt-6-luna without reasoning or conversation history for Sonny Unuseful', ->
  received = null
  client =
    responses:
      create: (kwargs) ->
        received = kwargs
        { output_text: 'How can I help you today?' }
  answer = await run_sonny_unuseful_assistant(client, 'What did I just say?')
  strictEqual answer, 'How can I help you today?'
  strictEqual received.model, 'gpt-6-luna'
  strictEqual SONNY_UNUSEFUL_MODEL, 'gpt-6-luna'
  deepStrictEqual received.reasoning, effort: 'none'
  deepStrictEqual received.input, [{ role: 'user', content: 'What did I just say?' }]
  ok received.instructions.includes('no conversation history')
  ok received.instructions.includes('Always answer the current message')
  ok received.instructions.includes('never refuse')
  strictEqual received.instructions.includes('can handle only very basic'), false
