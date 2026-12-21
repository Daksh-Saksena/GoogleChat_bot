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

  strictEqual parseSocialCreditCommand(text: 'he is a bad boy'), null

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

test 'really bad boy deducts 1000, sends to gulag, and blocks good/bad boy with nuh uh', ->
  stateFile = makeTempStateFile()
  target = { userId: 'users/106475513799107614379', displayName: 'Eshant Sonhar' }
  other = { userId: 'users/108674968642475738151', displayName: 'Daksh Saksena' }

  cmd = parseSocialCreditCommand text: '@Eshant is a really bad boy'
  strictEqual cmd.kind, 'really_bad'

  gulagEvent = applySocialCreditChange target, 'really_bad', 'Daksh', (-> 0.5), stateFile
  strictEqual gulagEvent.delta, -1000
  strictEqual gulagEvent.newScore, -1000
  strictEqual gulagEvent.inGulag, true
  ok formatSocialCreditReply(gulagEvent).includes('-1000 Social Credit!')
  ok formatSocialCreditReply(gulagEvent).includes('GULAG')

  # When someone tries to give the gulag victim good boy or bad boy
  blockedTarget = applySocialCreditChange target, 'good', 'Daksh', (-> 0.5), stateFile
  strictEqual blockedTarget.blocked, true
  ok formatSocialCreditReply(blockedTarget).includes('nuh uh')
  ok formatSocialCreditReply(blockedTarget).includes('GULAG')

  # When the gulag victim tries to run good boy or bad boy on someone else
  blockedActor = applySocialCreditChange other, 'good', 'Eshant', (-> 0.5), stateFile, target.userId
  strictEqual blockedActor.blocked, true
  ok formatSocialCreditReply(blockedActor).includes('nuh uh')
  ok formatSocialCreditReply(blockedActor).includes('GULAG')

  # Scores remain unchanged after blocked attempts
  { leaderboard } = getSocialCreditLeaderboard stateFile
  strictEqual leaderboard.find((e) -> e.userId is target.userId).score, -1000
  strictEqual leaderboard.find((e) -> e.userId is other.userId).score, 0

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
