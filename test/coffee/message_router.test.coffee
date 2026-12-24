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

test 'Daksh receives normal command and persona routing instead of a fixed reply', ->
  action = routeMessage(
    text: 'Sonny useful tell me a joke'
    sender: email: 'dakshsaksena2011@gmail.com'
  , [],
    mode: 'sam_altman'
    sleeping: false
    botEmail: 'bot@example.com'
  )

  deepStrictEqual action,
    type: 'useful'
    request: 'tell me a joke'

test 'persona and control commands are routed in their original order', ->
  action = routeMessage(
    text: 'Sonny bye bye'
    sender: email: 'someone@example.com'
  , [],
    mode: 'eshant'
    botEmail: 'bot@example.com'
  )

  ok action.type is 'sleep'

test 'activates persistent Sonny Unuseful mode and routes later mentions to it', ->
  activation = routeMessage(
    text: 'Sonny unuseful'
    sender: email: 'someone@example.com'
  , [], { botEmail: 'bot@example.com' })
  deepStrictEqual activation,
    type: 'mode_change'
    mode: 'sonny_unuseful'
    text: "Okay, I'll try to help. How can I help you today?"

  response = routeMessage(
    text: 'Sonny, what was I just asking?'
    sender: email: 'someone@example.com'
  , [], { mode: 'sonny_unuseful', botEmail: 'bot@example.com' })
  deepStrictEqual response,
    type: 'unuseful'
    request: 'what was I just asking?'

test 'switches out of Sonny Unuseful mode when another persona is requested', ->
  action = routeMessage(
    text: 'Sonny set it to agy mode'
    sender: email: 'someone@example.com'
  , [], { mode: 'sonny_unuseful', botEmail: 'bot@example.com' })
  deepStrictEqual action,
    type: 'mode_change'
    mode: 'arpith'
    text: 'bro switched to arpith mode vro'
