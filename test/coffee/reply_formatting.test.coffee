{ deepStrictEqual, ok, throws } = require 'node:assert'
{ test } = require 'node:test'
{
  MAX_REPLY_MESSAGES
  MAX_REPLY_WORDS
  REPLY_OUTPUT_FORMAT
  firstReplyMessage
  parseReplyMessages
} = require '../../src/coffee/reply_formatting'

test 'parses trimmed single and multiple messages', ->
  deepStrictEqual parseReplyMessages('{"messages":[" yeah fair "]}'), ['yeah fair']
  deepStrictEqual parseReplyMessages('{"messages":["first thought","also this"]}'),
    ['first thought', 'also this']

test 'rejects malformed, empty, missing, and excessive message arrays', ->
  throws -> parseReplyMessages 'not json'
  throws -> parseReplyMessages '{}'
  throws -> parseReplyMessages JSON.stringify(messages: [])
  throws -> parseReplyMessages JSON.stringify(messages: [''])
  throws(
    -> parseReplyMessages JSON.stringify(messages: Array(MAX_REPLY_MESSAGES + 1).fill('reply'))
    /1 to/
  )

test 'enforces the reply word limit', ->
  exactLimit = Array(MAX_REPLY_WORDS).fill('word').join(' ')
  deepStrictEqual parseReplyMessages(JSON.stringify(messages: [exactLimit])), [exactLimit]
  throws(
    -> parseReplyMessages JSON.stringify(messages: [exactLimit + ' word'])
    /word limit/
  )

test 'selects the first reply and exposes the response schema', ->
  deepStrictEqual firstReplyMessage(['answer', 'second']), 'answer'
  deepStrictEqual firstReplyMessage([]), null
  schema = REPLY_OUTPUT_FORMAT.format.schema
  deepStrictEqual schema.properties.messages.type, 'array'
  deepStrictEqual schema.properties.messages.items.type, 'string'
  ok not schema.additionalProperties
