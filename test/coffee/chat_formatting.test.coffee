{ strictEqual } = require 'node:assert'
{ test } = require 'node:test'
{ formatPings } = require '../../src/coffee/chat_formatting'

test 'formatPings maps known names, prefers full names, and preserves unknown mentions', ->
  strictEqual formatPings('@Eshant Sonhar ask @Daksh and @someone'), '<users/106475513799107614379> ask <users/108674968642475738151> and @someone'

test 'formatPings leaves empty input unchanged', ->
  strictEqual formatPings(''), ''
