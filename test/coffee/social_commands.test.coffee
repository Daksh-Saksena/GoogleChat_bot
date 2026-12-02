{ deepStrictEqual, ok, strictEqual, rejects, throws } = require 'node:assert'
{ test } = require 'node:test'
{
  create_social_commands
  is_close_poll_request
  is_emote_request
  is_fact_check_request
  is_poll_request
  is_vote_request
} = require '../../src/coffee/social_commands'

makeFs = ->
  files = new Map()
  {
    files
    existsSync: (path) -> files.has(path)
    readFileSync: (path) -> files.get(path)
    writeFileSync: (path, data) -> files.set(path, data)
    unlinkSync: (path) -> files.delete(path)
  }

makeHarness = (responses = [], extra = {}) ->
  posts = []
  calls = []
  fs = extra.fs or makeFs()
  client =
    responses:
      create: (args) ->
        calls.push args
        response = responses.shift()
        if response instanceof Error then throw response
        response
  commands = create_social_commands
    client: client
    model: 'test-model'
    get_latest_messages: extra.get_latest_messages or (-> [])
    post_reply_to_source: (text, source) ->
      posts.push { text, source }
      "messages/#{posts.length}"
    search_tenor_gif: extra.search_tenor_gif or (-> null)
    poll_storage_path: 'poll.json'
    fs: fs
    bot_email: 'bot@example.com'
    bot_name: 'Sonny'
    now: -> new Date('2026-12-01T10:00:00.000Z')
  { commands, calls, posts, fs }

test 'detects social commands using the existing text matching behavior', ->
  strictEqual is_fact_check_request({ text: 'Can you FACT CHECK this?' }), true
  strictEqual is_emote_request({ text: 'emote this' }), true
  strictEqual is_poll_request({ text: 'make a poll' }), true
  strictEqual is_poll_request({ text: 'close poll' }), false
  strictEqual is_vote_request({ text: 'please cast 2' }), true
  strictEqual is_close_poll_request({ text: 'end poll please' }), true

test 'fact checks recent non-bot messages and posts the established response', ->
  messages = [
    { name: 'msg-1', text: 'The moon is made of cheese.', sender: { displayName: 'Alex' } }
    { name: 'msg-2', text: 'sonny fact check', sender: { displayName: 'Sam' } }
    { name: 'msg-3', text: 'ignored bot message', sender: { email: 'BOT@example.com' } }
    { name: 'trigger', text: 'fact check', sender: { displayName: 'Pat' } }
  ]
  { commands, calls, posts } = makeHarness(
    [{ output_text: '{"is_true":false,"liar_name":"Alex","gif_query":"caught in 4k"}' }]
    {
      get_latest_messages: (limit) ->
        strictEqual limit, 15
        messages
      search_tenor_gif: (query) ->
        strictEqual query, 'caught in 4k'
        'https://tenor.test/liar'
    }
  )
  source = { name: 'trigger', text: 'fact check' }
  await commands.handle_fact_check_request(source)
  strictEqual calls[0].model, 'test-model'
  strictEqual calls[0].input, 'Alex: The moon is made of cheese.'
  deepStrictEqual posts, [{ text: 'NO ALEX IS A LIAR\nhttps://tenor.test/liar', source }]

test 'rejects malformed or incomplete fact-check JSON without posting a fallback', ->
  for output in [
    'not json'
    '{"is_true":"false","liar_name":"Alex","gif_query":"caught in 4k"}'
    '{"is_true":false,"liar_name":"Alex"}'
  ]
    { commands, posts } = makeHarness([{ output_text: output }], {
      get_latest_messages: -> [{ name: 'prior', text: 'Claim', sender: { displayName: 'Alex' } }]
    })
    await rejects(
      (-> commands.handle_fact_check_request({ name: 'trigger' }))
      /Fact check response/
    )
    strictEqual posts.length, 0

test 'posts the established affirmative fact-check response and empty-context fallback', ->
  { commands, posts } = makeHarness(
    [{ output_text: '```json\n{"is_true":true,"liar_name":"","gif_query":"facts nodding"}\n```' }]
    {
      get_latest_messages: -> [{ name: 'prior', text: 'All good', sender: { displayName: 'Alex' } }]
      search_tenor_gif: -> null
    }
  )
  await commands.handle_fact_check_request({ name: 'trigger' })
  strictEqual posts[0].text, 'YES\nhttps://tenor.com/view/nod-yes-agree-thumbs-up-gif-20597148'

  { commands, posts } = makeHarness([], { get_latest_messages: -> [] })
  await commands.handle_fact_check_request({ name: 'trigger' })
  strictEqual posts[0].text, 'YES\nhttps://tenor.com/view/nod-yes-agree-thumbs-up-gif-20597148'

test 'emote command keeps the prompt context, strips generated punctuation, and uses Tenor fallback', ->
  messages = [
    { name: 'latest', text: 'That was wild!', sender: { displayName: 'Alex' } }
    { name: 'trigger', text: 'emote', sender: { displayName: 'Pat' } }
    { name: 'bot', text: 'bot says hi', sender: { email: 'bot@example.com' } }
  ]
  { commands, calls, posts } = makeHarness(
    [{ output_text: '"caseoh rage screaming."' }]
    {
      get_latest_messages: -> messages
      search_tenor_gif: (query) ->
        if query is 'caseoh rage screaming' then null else 'https://tenor.test/fallback'
    }
  )
  source = { name: 'trigger' }
  await commands.handle_emote_request(source)
  strictEqual calls[0].input, 'Alex: That was wild!'
  strictEqual posts[0].text, 'https://tenor.test/fallback'
  strictEqual posts[0].source, source

test 'creates, votes in, and closes a poll using injected storage and callbacks', ->
  { commands, calls, posts, fs } = makeHarness([
    { output_text: '{"question":"Best snack?","options":["Chips","Fruit"]}' }
  ])
  source = {
    name: 'trigger'
    text: '@Sonny make a poll: Best snack?'
    sender: { name: 'users/creator', displayName: 'Pat' }
    annotations: [{ type: 'USER_MENTION', userMention: { user: { displayName: 'Sonny' } } }]
  }
  await commands.handle_poll_request(source)
  strictEqual calls[0].input, 'make a poll: Best snack?'
  poll = JSON.parse(fs.files.get('poll.json'))
  deepStrictEqual poll,
    question: 'Best snack?'
    creator: 'Pat'
    options: ['Chips', 'Fruit']
    votes: {}
    created_at: '2026-12-01T10:00:00.000Z'
  ok posts[0].text.includes('📊 *POLL: Best snack?*')
  ok posts[0].text.includes('`@Tarkin Gupta cast 1`')

  await commands.handle_vote_request({
    name: 'vote-1'
    text: 'vote fruit'
    sender: { name: 'users/voter', displayName: 'Alex' }
  })
  strictEqual JSON.parse(fs.files.get('poll.json')).votes['users/voter'], 1
  ok posts[1].text.includes('🗳️ *Vote recorded from Alex!*')
  ok posts[1].text.includes('2️⃣ Fruit: *1 votes* (100%)')

  await commands.handle_close_poll_request({ name: 'close' })
  ok posts[2].text.includes("🏆 *POLL CLOSED: Winner is 'Fruit'!*")
  ok posts[2].text.includes('❓ *Question:* Best snack?')
  strictEqual fs.files.has('poll.json'), false

test 'validates generated poll data and reports malformed JSON instead of defaulting', ->
  for output in [
    'oops'
    '{"question":"Only one option","options":["A"]}'
    '{"question":"Q","options":["A",""]}'
    '{"question":"","options":["A","B"]}'
  ]
    { commands } = makeHarness([{ output_text: output }])
    await rejects(
      (-> commands.handle_poll_request({ text: 'make a poll' }))
      /Poll response/
    )

test 'creates polls from validated explicit action arguments', ->
  { commands, posts, fs } = makeHarness()
  await commands.create_poll('  Favorite color?  ', [' Red ', 'Blue'], 'Alex', { name: 'trigger' })
  poll = JSON.parse(fs.files.get('poll.json'))
  strictEqual poll.question, 'Favorite color?'
  deepStrictEqual poll.options, ['Red', 'Blue']
  ok posts[0].text.includes('POLL: Favorite color?')
  throws (-> commands.create_poll('Q?', ['Only one'], 'Alex', { name: 'trigger' })), /between 2 and 6/

test 'reports missing polls and rejects invalid votes without corrupting storage', ->
  { commands, posts, fs } = makeHarness()
  await commands.handle_vote_request({ text: 'vote 1' })
  strictEqual posts[0].text, 'There is no active poll right now! Start one with `@Tarkin Gupta make a poll ...`'

  commands.save_poll({ question: 'Q?', options: ['A', 'B'], votes: {} })
  await commands.handle_vote_request({ text: 'vote 3', sender: { displayName: 'Sam' } })
  ok posts[1].text.includes('@Sam Please specify a valid option number or name!')
  deepStrictEqual JSON.parse(fs.files.get('poll.json')).votes, {}
