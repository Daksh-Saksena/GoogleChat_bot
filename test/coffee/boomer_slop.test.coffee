{ deepStrictEqual, ok, strictEqual } = require 'node:assert'
{ test } = require 'node:test'
{
  BOOMER_FALLBACK_TEMPLATES
  BOOMER_GIF_QUERIES
  BOOMER_PROMPT
  DEFAULT_GIF_URL
  generateBoomerSlopPost
  isBoomerSlopRequest
} = require '../../src/coffee/boomer_slop'

test 'detects boomer slop requests in message text and strings', ->
  for request in [
    'sonny facebook quote'
    'Sonny boomer quote please'
    '@Tarkin Gupta boomer slop'
    'Sonny shitpost'
    'give me an inspirational quote'
    'ai slop time'
  ]
    ok isBoomerSlopRequest(text: request), request
  ok isBoomerSlopRequest('Facebook meme')
  strictEqual isBoomerSlopRequest(text: 'hello how are you'), false
  strictEqual isBoomerSlopRequest(text: 'summarize the chat'), false
  strictEqual isBoomerSlopRequest(null), false

test 'generates a randomized fallback with a Tenor URL', ->
  gifQueries = []
  post = await generateBoomerSlopPost(null, null, (query) ->
    gifQueries.push query
    'https://tenor.com/view/fallback-gif'
  )
  template = BOOMER_FALLBACK_TEMPLATES.find ([text]) -> post.includes(text)
  ok template
  strictEqual gifQueries[0], template[1]
  ok post.endsWith('https://tenor.com/view/fallback-gif')

test 'invokes the LLM with the prompt and adds the GIF callback result', ->
  calls = []
  client =
    chat:
      completions:
        create: (options) ->
          calls.push options
          choices: [{ message: { content: ' ☕ TEST BOOMER QUOTE AMEN 🙏 ' } }]
  gifCalls = []
  searchGif = (query) ->
    gifCalls.push query
    'https://tenor.com/view/test-minion-gif'

  post = await generateBoomerSlopPost(client, 'gpt-4o-mini', searchGif)
  strictEqual post, '☕ TEST BOOMER QUOTE AMEN 🙏\n\nhttps://tenor.com/view/test-minion-gif'
  strictEqual calls.length, 1
  deepStrictEqual calls[0],
    model: 'gpt-4o-mini'
    messages: [
      { role: 'system', content: BOOMER_PROMPT }
      { role: 'user', content: 'Generate a Facebook boomer inspirational quote / AI slop meme text right now.' }
    ]
    max_tokens: 120
    temperature: 1.0
  strictEqual gifCalls.length, 1
  ok BOOMER_GIF_QUERIES.includes(gifCalls[0])

test 'uses randomized fallback after an empty LLM result and defaults failed GIF lookup', ->
  client =
    chat:
      completions:
        create: -> choices: [{ message: { content: '   ' } }]
  originalLog = console.log
  logs = []
  console.log = (message) -> logs.push message
  try
    post = await generateBoomerSlopPost(client, null, -> throw new Error('lookup failed'))
  finally
    console.log = originalLog
  ok BOOMER_FALLBACK_TEMPLATES.some ([template]) -> post.includes(template)
  ok post.endsWith(DEFAULT_GIF_URL)
  strictEqual logs.length, 1
