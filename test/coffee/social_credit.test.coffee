{ deepStrictEqual, ok, strictEqual } = require 'node:assert'
{ test } = require 'node:test'
fs = require 'node:fs'
os = require 'node:os'
path = require 'node:path'
{ PassThrough } = require 'node:stream'
{
  applySocialCreditChange
  formatSocialCreditReply
  getSocialCreditLeaderboard
  parseSocialCreditCommand
} = require '../../src/coffee/social_credit'
{ handleSocialCreditRequest } = require '../../src/coffee/social_credit_server'
{ routeMessage } = require '../../src/coffee/message_router'

makeTempStateFile = ->
  dir = fs.mkdtempSync path.join(os.tmpdir(), 'social-credit-test-')
  path.join dir, 'social_credit.json'

makeMockResponse = ->
  chunks = []
  res = new PassThrough()
  res.statusCode = null
  res.writeHead = (code) -> res.statusCode = code
  origEnd = res.end.bind(res)
  res.end = (data) ->
    chunks.push(Buffer.from(data)) if data
    origEnd()
  res.bodyText = -> Buffer.concat(chunks).toString('utf8')
  res

test 'everyone starts at 0 social credit on the leaderboard', ->
  stateFile = makeTempStateFile()
  { leaderboard, history } = getSocialCreditLeaderboard stateFile
  ok leaderboard.length >= 9
  for entry in leaderboard
    strictEqual entry.score, 0
  strictEqual history.length, 0

test 'parseSocialCreditCommand detects tagged GOOD BOY and BAD BOY', ->
  bad = parseSocialCreditCommand
    text: '@Eshant IS A BAD BOY'
  deepStrictEqual bad,
    kind: 'bad'
    target:
      userId: 'users/106475513799107614379'
      displayName: 'Eshant Sonhar'
    force: false
    forceExponent: null

  good = parseSocialCreditCommand
    text: '@Someone is a good boy'
    annotations: [
      {
        type: 'USER_MENTION'
        userMention:
          user:
            name: 'users/108674968642475738151'
            displayName: 'Daksh Saksena'
      }
    ]
  deepStrictEqual good,
    kind: 'good'
    target:
      userId: 'users/108674968642475738151'
      displayName: 'Daksh Saksena'
    force: false
    forceExponent: null

  strictEqual parseSocialCreditCommand(text: 'he is a bad boy'), null

test 'parseSocialCreditCommand recognizes force for good and bad boy commands', ->
  forced = parseSocialCreditCommand text: '@Eshant is a bad boy --force 10'
  strictEqual forced.kind, 'bad'
  strictEqual forced.force, true
  strictEqual forced.forceExponent, '10'

  regular = parseSocialCreditCommand text: '@Eshant is a bad boy'
  strictEqual regular.force, false
  strictEqual regular.forceExponent, null

  defaultForce = parseSocialCreditCommand text: '@Eshant is a bad boy --force'
  strictEqual defaultForce.forceExponent, '11'

  good = parseSocialCreditCommand text: '@Eshant is a good boy -- force 100'
  strictEqual good.force, true
  strictEqual good.forceExponent, '100'

  reallyBad = parseSocialCreditCommand text: '@Eshant is a really bad boy -- force'
  strictEqual reallyBad.force, false

test 'parseSocialCreditCommand recognizes nuke commands and standalone force alias', ->
  nuke = parseSocialCreditCommand text: '@Eshant --nuke 10'
  strictEqual nuke.kind, 'nuke'
  strictEqual nuke.forceExponent, '10'
  strictEqual nuke.target.userId, 'users/106475513799107614379'

  forceAlias = parseSocialCreditCommand text: '@Eshant --force 100'
  strictEqual forceAlias.kind, 'nuke'
  strictEqual forceAlias.forceExponent, '100'

test 'applySocialCreditChange updates score by random 0 to 100 and formats reply', ->
  stateFile = makeTempStateFile()
  target = { userId: 'users/106475513799107614379', displayName: 'Eshant Sonhar' }

  badEvent = applySocialCreditChange target, 'bad', 'Daksh', (-> 0.5), stateFile
  strictEqual badEvent.delta, -50
  strictEqual badEvent.newScore, -50
  ok formatSocialCreditReply(badEvent).includes('-50 Social Credit!')

  goodEvent = applySocialCreditChange target, 'good', 'Arpith', (-> 0.999), stateFile
  strictEqual goodEvent.delta, 100
  strictEqual goodEvent.newScore, 50
  ok formatSocialCreditReply(goodEvent).includes('+100 Social Credit!')

  { leaderboard, history } = getSocialCreditLeaderboard stateFile
  eshant = leaderboard.find (e) -> e.userId is target.userId
  strictEqual eshant.score, 50
  strictEqual history.length, 2

test 'really bad boy deducts 1000 without restricting future social-credit changes', ->
  stateFile = makeTempStateFile()
  target = { userId: 'users/106475513799107614379', displayName: 'Eshant Sonhar' }
  other = { userId: 'users/108674968642475738151', displayName: 'Daksh Saksena' }

  cmd = parseSocialCreditCommand text: '@Eshant is a really bad boy'
  strictEqual cmd.kind, 'really_bad'

  gulagEvent = applySocialCreditChange target, 'really_bad', 'Daksh', (-> 0.5), stateFile
  strictEqual gulagEvent.delta, -1000
  strictEqual gulagEvent.newScore, -1000
  ok formatSocialCreditReply(gulagEvent).includes('-1000 Social Credit!')
  ok not formatSocialCreditReply(gulagEvent).includes('GULAG')

  # A low score does not block the target from receiving future changes.
  targetChange = applySocialCreditChange target, 'good', 'Daksh', (-> 0.5), stateFile
  strictEqual targetChange.blocked, false
  strictEqual targetChange.newScore, -950

  # A low-scoring actor can still change someone else's score.
  actorChange = applySocialCreditChange other, 'good', 'Eshant', (-> 0.5), stateFile, target.userId
  strictEqual actorChange.blocked, false
  strictEqual actorChange.newScore, 50

  { leaderboard } = getSocialCreditLeaderboard stateFile
  strictEqual leaderboard.find((e) -> e.userId is target.userId).score, -950
  strictEqual leaderboard.find((e) -> e.userId is other.userId).score, 50

test 'forced bad boy uses the selected power and stays negative for even exponents', ->
  stateFile = makeTempStateFile()
  target = { userId: 'users/106475513799107614379', displayName: 'Eshant Sonhar' }

  forcedEvent = applySocialCreditChange target, 'bad', 'Daksh', (-> 0.1), stateFile, null, '10'
  strictEqual forcedEvent.delta, '-1.0000000000e+10'
  strictEqual forcedEvent.newScore, '-1.0000000000e+10'

  regularEvent = applySocialCreditChange target, 'bad', 'Daksh', (-> 0.1), stateFile
  strictEqual regularEvent.delta, -10

  evenPowerEvent = applySocialCreditChange target, 'bad', 'Daksh', (-> 0.2), stateFile, null, '2'
  strictEqual evenPowerEvent.delta, '-4.0000000000e+2'

test 'forced good boy uses the selected power', ->
  stateFile = makeTempStateFile()
  target = { userId: 'users/106475513799107614379', displayName: 'Eshant Sonhar' }

  event = applySocialCreditChange target, 'good', 'Daksh', (-> 0.1), stateFile, null, '100'
  strictEqual event.delta, '1.0000000000e+100'
  strictEqual event.newScore, '1.0000000000e+100'

test 'large non-power-of-ten bases retain ten scientific decimal places', ->
  stateFile = makeTempStateFile()
  target = { userId: 'users/106475513799107614379', displayName: 'Eshant Sonhar' }

  event = applySocialCreditChange target, 'good', 'Daksh', (-> 0.2), stateFile, null, '1000'
  strictEqual event.delta, '1.0715086072e+1301'

test 'arbitrarily large force exponents use scientific notation and persist', ->
  stateFile = makeTempStateFile()
  target = { userId: 'users/106475513799107614379', displayName: 'Eshant Sonhar' }
  other = { userId: 'users/108674968642475738151', displayName: 'Daksh Saksena' }
  exponent = '10000000000000000000000000000000000000000000000000'

  badEvent = applySocialCreditChange target, 'bad', 'Daksh', (-> 0.1), stateFile, null, exponent
  strictEqual badEvent.delta, "-1.0000000000e+#{exponent}"
  strictEqual badEvent.newScore, "-1.0000000000e+#{exponent}"

  goodEvent = applySocialCreditChange other, 'good', 'Arpith', (-> 0.1), stateFile, null, exponent
  strictEqual goodEvent.delta, "1.0000000000e+#{exponent}"

  { leaderboard, history } = getSocialCreditLeaderboard stateFile
  strictEqual leaderboard[0].userId, other.userId
  strictEqual leaderboard.find((entry) -> entry.userId is target.userId).score, "-1.0000000000e+#{exponent}"
  strictEqual history.length, 2

test 'nuke raises the current score while preserving its sign', ->
  stateFile = makeTempStateFile()
  target = { userId: 'users/106475513799107614379', displayName: 'Eshant Sonhar' }

  applySocialCreditChange target, 'good', 'Daksh', (-> 0.5), stateFile
  positiveNuke = applySocialCreditChange target, 'nuke', 'Daksh', Math.random, stateFile, null, '10'
  strictEqual positiveNuke.newScore, '9.7656250000e+16'
  ok formatSocialCreditReply(positiveNuke).includes('raised to the power of 10')

  negativeTarget = { userId: 'users/108674968642475738151', displayName: 'Daksh Saksena' }
  applySocialCreditChange negativeTarget, 'bad', 'Arpith', (-> 0.5), stateFile
  negativeNuke = applySocialCreditChange negativeTarget, 'nuke', 'Arpith', Math.random, stateFile, null, '2'
  strictEqual negativeNuke.newScore, '-2.5000000000e+3'
  strictEqual negativeNuke.delta, '-2.4500000000e+3'

test 'nuke supports very large powers of an existing scientific score', ->
  stateFile = makeTempStateFile()
  target = { userId: 'users/106475513799107614379', displayName: 'Eshant Sonhar' }

  applySocialCreditChange target, 'good', 'Daksh', (-> 0.1), stateFile, null, '1000000'
  event = applySocialCreditChange target, 'nuke', 'Daksh', Math.random, stateFile, null, '1000'
  strictEqual event.newScore, '1.0000000000e+1000000000'

test 'routeMessage routes @Name IS A BAD BOY without mentioning Sonny', ->
  action = routeMessage(
    text: '@Eshant IS A BAD BOY'
    sender: email: 'dakshsaksena2011@gmail.com'
  , [],
    botEmail: 'bot@example.com'
    sleeping: false
  )
  strictEqual action.type, 'social_credit'
  strictEqual action.kind, 'bad'
  strictEqual action.target.userId, 'users/106475513799107614379'

test 'routeMessage parses the selected force exponent for bad boy commands', ->
  action = routeMessage(
    text: '@Eshant is a bad boy --force 10'
    sender: email: 'dakshsaksena2011@gmail.com'
  , [], { botEmail: 'bot@example.com', sleeping: false })
  strictEqual action.type, 'social_credit'
  strictEqual action.force, true
  strictEqual action.forceExponent, '10'

test 'routeMessage parses the selected force exponent for good boy commands', ->
  action = routeMessage(
    text: '@Eshant is a good boy --force 100'
    sender: email: 'dakshsaksena2011@gmail.com'
  , [], { botEmail: 'bot@example.com', sleeping: false })
  strictEqual action.type, 'social_credit'
  strictEqual action.force, true
  strictEqual action.forceExponent, '100'

test 'routeMessage routes target-only nuke commands', ->
  action = routeMessage(
    text: '@Eshant --nuke 1000'
    sender: email: 'dakshsaksena2011@gmail.com'
  , [], { botEmail: 'bot@example.com', sleeping: false })
  strictEqual action.type, 'social_credit'
  strictEqual action.kind, 'nuke'
  strictEqual action.forceExponent, '1000'

test 'handleSocialCreditRequest serves /social-credit and /api/social-credit', ->
  stateFile = makeTempStateFile()
  resHtml = makeMockResponse()
  handledHtml = await handleSocialCreditRequest { method: 'GET', url: '/social-credit' }, resHtml, stateFile
  strictEqual handledHtml, true
  strictEqual resHtml.statusCode, 200
  ok resHtml.bodyText().includes('Social Credit Leaderboard')

  resApi = makeMockResponse()
  handledApi = await handleSocialCreditRequest { method: 'GET', url: '/api/social-credit' }, resApi, stateFile
  strictEqual handledApi, true
  strictEqual resApi.statusCode, 200
  parsed = JSON.parse resApi.bodyText()
  ok Array.isArray parsed.leaderboard
