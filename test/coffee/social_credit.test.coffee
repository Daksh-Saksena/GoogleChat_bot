{ deepStrictEqual, ok, strictEqual } = require 'node:assert'
{ test } = require 'node:test'
fs = require 'node:fs'
os = require 'node:os'
path = require 'node:path'
{ PassThrough } = require 'node:stream'
{
  applySocialCreditChange
  applySocialCreditGamble
  formatGambleReply
  formatSocialCreditReply
  getDailyHatedMember
  getSocialCreditLeaderboard
  parseGambleCommand
  parseSocialCreditCommand
  parseWhoHateCommand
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

test 'no exponents: -- force and -- nuke do not apply exponents', ->
  stateFile = makeTempStateFile()
  target = { userId: 'users/106475513799107614379', displayName: 'Eshant Sonhar' }
  parsed = parseSocialCreditCommand text: '@Eshant is a bad boy -- force ^999999'
  strictEqual parsed.kind, 'bad'
  event = applySocialCreditChange target, parsed.kind, 'Daksh', (-> 0.1), stateFile
  strictEqual event.delta, -10
  strictEqual parseSocialCreditCommand(text: '@Eshant -- nuke 2'), null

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
  cmd = parseSocialCreditCommand text: '@Eshant is a really bad boy'
  strictEqual cmd.kind, 'really_bad'
  event = applySocialCreditChange target, 'really_bad', 'Daksh', (-> 0.5), stateFile
  strictEqual event.delta, -1000
  strictEqual event.newScore, -1000

test 'gamble command supports jackpot, win, lose, and all-in', ->
  stateFile = makeTempStateFile()
  sender = { name: 'users/108231325290639098422', displayName: 'Aarush Rajesh' }

  deepStrictEqual parseGambleCommand(text: 'Sonny gamble 50'), { amount: '50' }
  deepStrictEqual parseGambleCommand(text: 'gamble all'), { amount: 'all' }

  jackpot = applySocialCreditGamble sender, '50', (-> 0.01), stateFile
  strictEqual jackpot.outcome, 'jackpot'
  strictEqual jackpot.delta, 150
  strictEqual jackpot.newScore, 150
  ok formatGambleReply(jackpot).includes('JACKPOT')

  win = applySocialCreditGamble sender, 'all', (-> 0.25), stateFile
  strictEqual win.outcome, 'win'
  strictEqual win.delta, 150
  strictEqual win.newScore, 300

  lose = applySocialCreditGamble sender, '100', (-> 0.8), stateFile
  strictEqual lose.outcome, 'lose'
  strictEqual lose.delta, -100
  strictEqual lose.newScore, 200
  ok formatGambleReply(lose).includes('LOST')

test 'getDailyHatedMember picks one consistent person per IST day', ->
  d1 = new Date '2026-12-21T10:00:00Z'
  d2 = new Date '2026-12-21T15:00:00Z'
  strictEqual getDailyHatedMember(d1).userId, getDailyHatedMember(d2).userId
  ok parseWhoHateCommand(text: 'sonny who do you hate?')
  ok parseWhoHateCommand(text: 'who does sonny hate')

test 'routeMessage routes @Name IS A BAD BOY and gamble without mentioning Sonny', ->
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

  gambleAction = routeMessage(
    text: 'gamble 50'
    sender: email: 'aarush@example.com'
  , [], { botEmail: 'bot@example.com', sleeping: false })
  strictEqual gambleAction.type, 'gamble'
  strictEqual gambleAction.amount, '50'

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
