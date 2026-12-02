{ test } = require 'node:test'
assert = require 'node:assert/strict'
{
  SUMMARY_INSTRUCTIONS
  buildSummaryInput
  formatSummaryMessage
  generateSummary
} = require '../../src/coffee/summary'

test 'summary input keeps the latest 30 nonempty messages in display-name format', ->
  messages = for i in [0...34]
    sender: displayName: "User #{i}"
    text: " message #{i} "
  messages.splice 4, 0, { text: '   ', sender: displayName: 'Ignored' }
  input = buildSummaryInput messages
  lines = input.split '\n'
  assert.equal lines.length, 30
  assert.equal lines[0], 'User 4: message 4'
  assert.equal lines[29], 'User 33: message 33'

test 'summary generation forwards configured model and newspaper instructions', ->
  calls = []
  client =
    responses:
      create: (request) ->
        calls.push request
        output_text: '  A concise report.  '

  result = await generateSummary client, 'test-model', 'A: hello'
  assert.equal result, 'A concise report.'
  assert.deepEqual calls, [{
    model: 'test-model'
    instructions: SUMMARY_INSTRUCTIONS
    input: 'A: hello'
  }]

test 'summary generation rejects missing clients and empty model output', ->
  await assert.rejects generateSummary(null, 'model', ''), /client is required/
  client =
    responses:
      create: -> output_text: '   '
  await assert.rejects generateSummary(client, 'model', ''), /response was empty/

test 'summary posting text rejects empty summaries', ->
  assert.equal formatSummaryMessage('  Report  '), '📰 EHM AKSHUALLY - LATEST REPORT\n\nReport'
  assert.throws (-> formatSummaryMessage('   ')), /summary is required/
