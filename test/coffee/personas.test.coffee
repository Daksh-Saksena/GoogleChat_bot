{ deepStrictEqual, ok, rejects, strictEqual } = require 'node:assert'
{ test } = require 'node:test'
{
  PERSONA_SYSTEM_PROMPTS
  build_reply_prompt
  generate_eshant_reply
  generate_arpith_reply
  generate_lucy_reply
  generate_sam_altman_reply
  generate_trump_reply
} = require '../../src/coffee/personas'
{ REPLY_OUTPUT_FORMAT } = require '../../src/coffee/reply_formatting'

makeClient = (outputText) ->
  calls = []
  client =
    responses:
      create: (request) ->
        calls.push request
        Promise.resolve(output_text: outputText)
  client.calls = calls
  client

personaCases = [
  ['Eshant', 'eshant', generate_eshant_reply, 'DIDDY OBSESSION']
  ['Arpith', 'arpith', generate_arpith_reply, 'crazyy']
  ['Lucy', 'lucy', generate_lucy_reply, '80-year-old devout Indian Christian aunty']
  ['Sam Altman', 'sam_altman', generate_sam_altman_reply, 'COMIC ENGINE']
  ['Trump', 'trump', generate_trump_reply, 'TRUMPGLAZER CORE BEHAVIOR']
]

addPersonaTest = (label, persona, generate, distinctiveText) ->
  test "#{label} generates a schema-validated response with its persona prompt", ->
    client = makeClient('{"messages":["  hello there  "]}')
    replies = await generate(client, 'test-model', 'question', 'Alex', 'recent chat')
    deepStrictEqual replies, ['hello there']
    strictEqual client.calls.length, 1
    request = client.calls[0]
    strictEqual request.model, 'test-model'
    strictEqual request.instructions, PERSONA_SYSTEM_PROMPTS[persona]
    ok request.instructions.includes(distinctiveText)
    strictEqual request.text, REPLY_OUTPUT_FORMAT
    strictEqual request.input, build_reply_prompt('recent chat', 'Alex', 'question')

for [label, persona, generate, distinctiveText] in personaCases
  addPersonaTest label, persona, generate, distinctiveText

test 'assembles the reply prompt with empty context and keeps the full question', ->
  prompt = build_reply_prompt('', 'Aarush', '  Is this a continuation?  ')
  ok prompt.startsWith('RECENT GROUP CHAT CONTEXT:\n\n')
  ok prompt.includes('participant labels to keep different people distinct')
  ok prompt.includes("PINGING / MENTIONING PEOPLE: You can ping/mention people in chat by writing @Name")
  ok prompt.endsWith('LATEST MESSAGE from Aarush:\n  Is this a continuation?  ')

test 'rejects empty and malformed generated output', ->
  for outputText in ['', 'not json', '{"messages":[]}']
    client = makeClient(outputText)
    await rejects(
      generate_eshant_reply(client, 'test-model', 'question', 'Alex'),
      /valid JSON|1 to 3/
    )

