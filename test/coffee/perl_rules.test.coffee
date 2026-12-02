{ deepStrictEqual } = require 'node:assert'
{ test } = require 'node:test'
{ runBotRules } = require '../../src/coffee/perl_rules'

test 'Perl rules evaluate bot triggers in one request', ->
  response = runBotRules [
    { name: 'isDakshReplyUser', sender: { email: 'DakshSaksena2011@gmail.com' } }
    { name: 'isSamAltmanModeCommand', text: '@sonny ram please' }
    { name: 'isSamAltmanDeactivationCommand', text: 'Sonny no ram' }
    { name: 'mentionsRam', text: 'programming is fun' }
  ]

  deepStrictEqual response.results.map((entry) -> entry.result), [true, true, true, false]
