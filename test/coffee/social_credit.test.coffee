{ deepStrictEqual, ok, strictEqual } = require 'node:assert'
{ test } = require 'node:test'
fs = require 'node:fs'
os = require 'node:os'
path = require 'node:path'
{ PassThrough } = require 'node:stream'
{
  applySocialCreditChange
  formatSocialCreditReply
  getDailyHatedMember
  getSocialCreditLeaderboard
  parseSocialCreditCommand
  parseWhoHateCommand
  playSocialCreditMinigame
  resetSocialCreditState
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

test 'minigames support coinflip, dice, slots with max wager 50, cooldown, and reset', ->
  stateFile = makeTempStateFile()
  userId = 'users/108231325290639098422'

  coinWin = playSocialCreditMinigame { userId, game: 'coinflip', choice: 'heads', wager: 25 }, (-> 0.1), stateFile, 10_000
  strictEqual coinWin.delta, 25
  strictEqual coinWin.newScore, 25

  diceLose = playSocialCreditMinigame { userId, game: 'dice', choice: 'high', wager: 10 }, (-> 0.1), stateFile, 15_000
  strictEqual diceLose.delta, -10
  strictEqual diceLose.newScore, 15

  slotsJackpot = playSocialCreditMinigame { userId, game: 'slots', wager: 10 }, (-> 0.1), stateFile, 20_000
  strictEqual slotsJackpot.outcome, 'jackpot'
  strictEqual slotsJackpot.delta, 50
  strictEqual slotsJackpot.newScore, 65

  # Cooldown blocks rapid spam within 3s
  { throws } = require 'node:assert'
  throws (-> playSocialCreditMinigame { userId, game: 'coinflip', choice: 'heads', wager: 10 }, (-> 0.1), stateFile, 21_000), /Slow down/

  # Wager over 50 is rejected
  throws (-> playSocialCreditMinigame { userId, game: 'coinflip', choice: 'heads', wager: 100 }, (-> 0.1), stateFile, 25_000), /between 1 and 50/

  # Reset restores everyone to 0
  resetSocialCreditState stateFile
  { leaderboard, history } = getSocialCreditLeaderboard stateFile
  strictEqual leaderboard.find((e) -> e.userId is userId).score, 0
  strictEqual history.length, 0

test 'getDailyHatedMember picks one consistent person per IST day', ->
  d1 = new Date '2026-12-21T10:00:00Z'
  d2 = new Date '2026-12-21T15:00:00Z'
  strictEqual getDailyHatedMember(d1).userId, getDailyHatedMember(d2).userId
  ok parseWhoHateCommand(text: 'sonny who do you hate?')
  ok parseWhoHateCommand(text: 'who does sonny hate')

test 'routeMessage routes @Name IS A BAD BOY without mentioning Sonny and ignores chat gamble', ->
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

  chatGamble = routeMessage(
    text: 'gamble 50'
    sender: email: 'aarush@example.com'
  , [], { botEmail: 'bot@example.com', sleeping: false })
  strictEqual chatGamble, null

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
