{ strictEqual } = require 'node:assert'
{ test } = require 'node:test'
{ DAKSH_REPLY_TEXTS, chooseDakshReply } = require '../../src/coffee/reply_texts'

test 'chooses the first exact Daksh reply when random is zero', ->
  strictEqual chooseDakshReply(-> 0), 'meet me after 3 over there'

test 'chooses the second exact Daksh reply for the upper half', ->
  strictEqual chooseDakshReply(-> 0.75), 'ill get back to you tomorrow'

test 'reply choices contain exactly the requested alternatives', ->
  strictEqual DAKSH_REPLY_TEXTS.length, 2
  strictEqual new Set(DAKSH_REPLY_TEXTS).size, DAKSH_REPLY_TEXTS.length
