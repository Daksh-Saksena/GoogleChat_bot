{ deepStrictEqual, ok } = require 'node:assert'
{ test } = require 'node:test'
{ routeMessage } = require '../../src/coffee/message_router'

test 'Eshant uses the normal active persona route', ->
  action = routeMessage(
    text: 'Sonny what do you think?'
    sender: email: 'eshant.sonhar@gmail.com', displayName: 'Eshant'
  , [],
    mode: 'eshant'
    botEmail: 'bot@example.com'
    botName: 'Tarkin Gupta'
  )

  deepStrictEqual action,
    type: 'persona'
    mode: 'eshant'
    request: 'what do you think?'

test 'Daksh receives one of the fixed replies before sleep and mode routing', ->
  action = routeMessage(
    text: 'Sonny useful tell me a joke'
    sender: email: 'dakshsaksena2011@gmail.com'
  , [],
    mode: 'sam_altman'
    sleeping: true
    botEmail: 'bot@example.com'
    random: -> 0.75
  )

  deepStrictEqual action,
    type: 'reply'
    text: 'ill get back to you tomorrow'
    fixed: true

test 'Daksh receives no fixed reply unless the bot was addressed', ->
  action = routeMessage(
    text: 'hello group'
    sender: email: 'dakshsaksena2011@gmail.com'
  , [],
    botEmail: 'bot@example.com'
  )

  deepStrictEqual action, null

test 'persona and control commands are routed in their original order', ->
  action = routeMessage(
    text: 'Sonny bye bye'
    sender: email: 'someone@example.com'
  , [],
    mode: 'eshant'
    botEmail: 'bot@example.com'
  )

  ok action.type is 'sleep'
