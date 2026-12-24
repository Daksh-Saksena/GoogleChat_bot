{ deepStrictEqual, ok, strictEqual } = require 'node:assert'
{ test } = require 'node:test'
fs = require 'node:fs'
{ BotRuntime } = require '../../src/coffee/bot_runtime'

makeRuntime = (options = {}) ->
  calls = []
  api =
    request: (operation, params = {}) ->
      calls.push { operation, params }
      if options.apiRequest then options.apiRequest(operation, params) else { name: 'messages/result' }
  client =
    responses:
      create: -> output_text: '{"messages":["reply"]}'
  runtime = new BotRuntime
    api: api
    client: client
    sourceSpace: 'spaces/source'
    destinationSpace: 'spaces/highlights'
    botEmail: 'bot@example.com'
    botName: 'Sonny'
    modeFile: options.modeFile ? 'unused-mode-state.txt'
    sleepFile: options.sleepFile ? 'unused-sleep-state.txt'
    pollFile: options.pollFile ? 'unused-poll-state.json'
    activationImage: options.activationImage ? 'activation.jpg'
    random: -> 0.9
    logger: error: -> null
    router: options.router
  { runtime, calls, api }

test 'replies use quoted metadata and convert known people to real mentions', ->
  { runtime, calls } = makeRuntime()
  await runtime.postReply 'ask @Daksh', {
    name: 'spaces/source/messages/input'
    createTime: '2026-12-01T10:00:00Z'
  }
  deepStrictEqual calls[0],
    operation: 'create_message'
    params:
      parent: 'spaces/source'
      body:
        text: 'ask <users/108674968642475738151>'
        quotedMessageMetadata:
          name: 'spaces/source/messages/input'
          lastUpdateTime: '2026-12-01T10:00:00Z'

test 'pollOnce routes only messages newer than the startup cursor', ->
  message =
    name: 'spaces/source/messages/new'
    createTime: '2026-12-01T10:00:05Z'
    sender: email: 'person@example.com'
  { runtime, calls } = makeRuntime
    apiRequest: (operation) ->
      if operation is 'list_messages' then messages: [message] else { name: 'messages/reply' }
    router: -> type: 'reply', text: 'hello'
  runtime.lastSeenTime = Date.parse '2026-12-01T10:00:00Z'
  await runtime.pollOnce()
  strictEqual calls.length, 2
  strictEqual calls[0].operation, 'list_messages'
  strictEqual calls[1].operation, 'create_message'
  strictEqual runtime.lastSeenTime, Date.parse(message.createTime)

test 'mode changes persist before the source-space response', ->
  files = new Map()
  mockFs =
    readFileSync: (filename) ->
      throw Object.assign(new Error('missing'), { code: 'ENOENT' }) unless files.has(filename)
      files.get(filename)
    writeFileSync: (filename, value) -> files.set(filename, value)
  { runtime, calls } = makeRuntime()
  runtime.fs = mockFs
  runtime.modeFile = 'mode.txt'
  await runtime.executeAction(
    { type: 'mode_change', mode: 'eshant', text: 'switched' }
    { name: 'spaces/source/messages/input', createTime: '2026-12-01T10:00:00Z' }
    []
  )
  strictEqual files.get('mode.txt'), 'eshant'
  strictEqual calls[0].operation, 'create_message'
  strictEqual calls[0].params.body.text, 'switched'

test 'clip image transfer downloads to a temp path, uploads it, and removes it', ->
  uploadedPath = null
  { runtime, calls } = makeRuntime
    apiRequest: (operation, params) ->
      if operation is 'download_media'
        fs.writeFileSync params.file_path, Buffer.from('image bytes')
        return { content_type: 'image/png' }
      if operation is 'upload_media'
        uploadedPath = params.file_path
        ok fs.existsSync uploadedPath
        return attachmentDataRef: resourceName: 'upload/ref'
  result = await runtime.uploadClipImage
    contentName: 'photo.png'
    contentType: 'image/png'
    attachmentDataRef: resourceName: 'spaces/source/attachments/photo'
    driveDataRef: driveFileId: 'drive-id'
  deepStrictEqual result, attachmentDataRef: resourceName: 'upload/ref'
  strictEqual calls[0].operation, 'download_media'
  strictEqual calls[0].params.resource_name, 'spaces/source/attachments/photo'
  strictEqual calls[0].params.drive_file_id, undefined
  strictEqual calls[1].operation, 'upload_media'
  strictEqual calls[1].params.content_type, 'image/png'
  strictEqual fs.existsSync(uploadedPath), false

test 'Daksh receives the normal generated persona reply', ->
  for mode in ['eshant', 'arpith', 'lucy', 'sam_altman', 'trump']
    files = new Map [['mode.txt', mode], ['sleep.txt', 'awake']]
    mockFs =
      readFileSync: (filename) ->
        throw Object.assign(new Error('missing'), { code: 'ENOENT' }) unless files.has(filename)
        files.get(filename)
    { runtime, calls } = makeRuntime()
    runtime.fs = mockFs
    runtime.modeFile = 'mode.txt'
    runtime.sleepFile = 'sleep.txt'
    runtime.random = -> 0.75
    message =
      name: "spaces/source/messages/#{mode}"
      createTime: '2026-12-01T10:00:00Z'
      text: 'Sonny hello'
      sender: email: 'dakshsaksena2011@gmail.com'
    await runtime.handleMessage message, [message]
    strictEqual calls[0].params.body.text, 'reply'

test 'Eshant receives the normal generated persona reply', ->
  files = new Map [['mode.txt', 'eshant'], ['sleep.txt', 'awake']]
  mockFs =
    readFileSync: (filename) ->
      throw Object.assign(new Error('missing'), { code: 'ENOENT' }) unless files.has(filename)
      files.get(filename)
  { runtime, calls } = makeRuntime()
  runtime.fs = mockFs
  runtime.modeFile = 'mode.txt'
  runtime.sleepFile = 'sleep.txt'
  runtime.random = -> 0.9
  message =
    name: 'spaces/source/messages/eshant'
    createTime: '2026-12-01T10:00:00Z'
    text: 'Sonny what do you think?'
    sender: email: 'eshant.sonhar@gmail.com', displayName: 'Eshant'
  await runtime.handleMessage message, [message]
  strictEqual calls[0].params.body.text, 'reply'

test 'saved Sonny Unuseful mode uses gpt-oss-20b for replies', ->
  files = new Map [['mode.txt', 'sonny_unuseful'], ['sleep.txt', 'awake']]
  mockFs =
    readFileSync: (filename) ->
      throw Object.assign(new Error('missing'), { code: 'ENOENT' }) unless files.has(filename)
      files.get(filename)
  { runtime, calls } = makeRuntime()
  runtime.fs = mockFs
  runtime.modeFile = 'mode.txt'
  runtime.sleepFile = 'sleep.txt'
  received = null
  runtime.client.responses.create = (kwargs) ->
    received = kwargs
    { output_text: 'How can I help you today?' }
  message =
    name: 'spaces/source/messages/unuseful'
    createTime: '2026-12-01T10:00:00Z'
    text: 'Sonny, what was I asking?'
    sender: email: 'someone@example.com'
  await runtime.handleMessage message, [message]
  strictEqual received.model, 'gpt-oss-20b'
  deepStrictEqual received.input, [{ role: 'user', content: 'what was I asking?' }]
  strictEqual calls[0].params.body.text, 'How can I help you today?'

test 'findThreadHistory deduplicates existing messages without throwing', ->
  { runtime } = makeRuntime()
  runtime.api =
    request: (operation, params) ->
      if operation is 'list_messages'
        return {
          messages: [
            { name: 'spaces/source/messages/1', text: 'already seen' }
            { name: 'spaces/source/messages/2', text: 'from thread' }
          ]
        }
      {}
  history = await runtime.findThreadHistory(
    { name: 'spaces/source/messages/1', thread: { name: 'spaces/source/threads/t1' } },
    [{ name: 'spaces/source/messages/1', text: 'already seen' }]
  )
  strictEqual history.length, 2
  strictEqual history[1].name, 'spaces/source/messages/2'
