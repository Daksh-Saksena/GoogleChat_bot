{ deepStrictEqual, ok, strictEqual } = require 'node:assert'
{ test } = require 'node:test'
fs = require 'node:fs'
os = require 'node:os'
path = require 'node:path'
{ PassThrough } = require 'node:stream'
{
  acceptFriendChallenge
  acceptStockBet
  applySocialCreditChange
  applySocialCreditSteal
  cancelFriendChallenge
  cancelStockBet
  createFriendChallenge
  createRpsChallenge
  createStockBet
  formatSocialCreditReply
  formatSocialCreditStealReply
  getDailyHatedMember
  getRpsChallenge
  getSocialCreditLeaderboard
  parseChatDuelCommand
  parseChatMinigameCommand
  parseChatStockBetCommand
  parseGamesHelpCommand
  parseSocialCreditCommand
  parseSocialCreditStealCommand
  parseWhoHateCommand
  playSocialCreditMinigame
  resetSocialCreditState
  settleStockBet
  submitRpsMove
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

test 'steal command parses a tagged target and transfers a random share on success', ->
  stateFile = makeTempStateFile()
  actor = { name: 'users/108674968642475738151', displayName: 'Daksh Saksena' }
  target = { userId: 'users/106475513799107614379', displayName: 'Eshant Sonhar' }
  parse = parseSocialCreditStealCommand
    text: '@Sonny steal @Eshant'
    annotations: [
      {
        type: 'USER_MENTION'
        userMention:
          user:
            name: 'users/bot'
            displayName: 'Sonny'
      }
      {
        type: 'USER_MENTION'
        userMention:
          user:
            name: target.userId
            displayName: target.displayName
      }
    ]
  deepStrictEqual parse.target, target
  strictEqual parseSocialCreditStealCommand(text: 'steal the show'), null

  applySocialCreditChange target, 'good', 'Sonny', (-> 0.5), stateFile
  # Seed the actor with a positive balance, then make the steal succeed at 50%.
  applySocialCreditChange { userId: actor.name, displayName: actor.displayName }, 'good', 'Sonny', (-> 0.5), stateFile
  rolls = [0.2, 0.999]
  event = applySocialCreditSteal actor, target, (-> rolls.shift()), stateFile
  strictEqual event.outcome, 'success'
  strictEqual event.amount, 25
  strictEqual event.newScore, 75
  strictEqual event.targetNewScore, 25
  ok formatSocialCreditStealReply(event).includes('hehe boi <users/108674968642475738151> stole 25 from <users/106475513799107614379>')
  { leaderboard } = getSocialCreditLeaderboard stateFile
  strictEqual leaderboard.find((entry) -> entry.userId is actor.name).score, 75
  strictEqual leaderboard.find((entry) -> entry.userId is target.userId).score, 25

test 'failed steals randomly penalize at most half the maximum steal amount', ->
  stateFile = makeTempStateFile()
  actor = { name: 'users/108674968642475738151', displayName: 'Daksh Saksena' }
  target = { userId: 'users/106475513799107614379', displayName: 'Eshant Sonhar' }
  applySocialCreditChange target, 'good', 'Sonny', (-> 0.5), stateFile
  applySocialCreditChange { userId: actor.name, displayName: actor.displayName }, 'good', 'Sonny', (-> 0.5), stateFile

  rolls = [0.8, 0.99999]
  event = applySocialCreditSteal actor, target, (-> rolls.shift()), stateFile
  strictEqual event.outcome, 'caught'
  # With 50 victim credit, the maximum steal is 25 and the penalty cap is 12.
  strictEqual event.amount, 12
  strictEqual event.newScore, 38
  strictEqual event.targetNewScore, 50
  ok formatSocialCreditStealReply(event).includes('publicly shamed! You lost 12 Social Credit')

  applySocialCreditChange { userId: actor.name, displayName: actor.displayName }, 'bad', 'Sonny', (-> 0.999), stateFile
  rolls = [0.8, 0.5]
  event = applySocialCreditSteal actor, target, (-> rolls.shift()), stateFile
  strictEqual event.amount, 6
  strictEqual event.newScore, -68

test 'stealing rejects self-targets and victims without positive credit', ->
  target = { userId: 'users/106475513799107614379', displayName: 'Eshant Sonhar' }
  self = applySocialCreditSteal(
    { name: target.userId, displayName: target.displayName },
    target,
    (-> throw new Error('random should not run')),
    makeTempStateFile()
  )
  ok self.invalid
  ok self.message.includes('cannot steal from yourself')

  empty = applySocialCreditSteal(
    { name: 'users/108674968642475738151', displayName: 'Daksh Saksena' },
    target,
    (-> throw new Error('random should not run')),
    makeTempStateFile()
  )
  ok empty.invalid
  ok empty.message.includes('no positive social credit')

test 'really bad boy deducts 1000 without restricting future social-credit changes', ->
  stateFile = makeTempStateFile()
  target = { userId: 'users/106475513799107614379', displayName: 'Eshant Sonhar' }
  cmd = parseSocialCreditCommand text: '@Eshant is a really bad boy'
  strictEqual cmd.kind, 'really_bad'
  event = applySocialCreditChange target, 'really_bad', 'Daksh', (-> 0.5), stateFile
  strictEqual event.delta, -1000
  strictEqual event.newScore, -1000

test 'minigames support coinflip, dice, slots with no wager limit, cooldown, and reset', ->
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

  rouletteGreen = playSocialCreditMinigame { userId, game: 'roulette', choice: 'green', wager: 10 }, (-> 0.01), stateFile, 25_000
  strictEqual rouletteGreen.delta, 140

  rpsTie = playSocialCreditMinigame { userId, game: 'rps', choice: 'rock', wager: 10 }, (-> 0.01), stateFile, 30_000
  strictEqual rpsTie.delta, 0

  crashWin = playSocialCreditMinigame { userId, game: 'crash', choice: '2', wager: 10 }, (-> 0.8), stateFile, 35_000
  strictEqual crashWin.delta, 10

  # Cooldown blocks rapid spam within 3s
  { throws } = require 'node:assert'
  throws (-> playSocialCreditMinigame { userId, game: 'coinflip', choice: 'heads', wager: 10 }, (-> 0.1), stateFile, 36_000), /Slow down/

  # Large wagers have no upper limit for minigames
  bigBet = playSocialCreditMinigame { userId, game: 'coinflip', choice: 'heads', wager: 900 }, (-> 0.1), stateFile, 40_000
  strictEqual bigBet.delta, 900

  # Wager below 1 is rejected
  throws (-> playSocialCreditMinigame { userId, game: 'coinflip', choice: 'heads', wager: 0 }, (-> 0.1), stateFile, 45_000), /at least 1/

  # Reset restores everyone to 0
  resetSocialCreditState stateFile
  { leaderboard, history } = getSocialCreditLeaderboard stateFile
  strictEqual leaderboard.find((e) -> e.userId is userId).score, 0
  strictEqual history.length, 0

test 'friend 1v1 duel supports all games including roulette and transfers wager', ->
  stateFile = makeTempStateFile()
  challengerId = 'users/108231325290639098422'
  opponentId = 'users/106475513799107614379'

  routed = routeMessage(
    text: '@Eshant roulette 35'
    sender: email: 'aarush@example.com'
  , [], { botEmail: 'bot@example.com', sleeping: false })
  strictEqual routed.type, 'duel'
  strictEqual routed.action, 'create'
  strictEqual routed.game, 'roulette'
  strictEqual routed.wager, 35

  challenge = createFriendChallenge { challengerId, opponentId, wager: 20, game: 'roulette' }, stateFile, 1000
  strictEqual challenge.wager, 20
  strictEqual challenge.game, 'roulette'

  # randomFn returns 0.9 for challenger (34 BLACK) and 0.1 for opponent (4 BLACK) -> challenger wins
  rolls = [0.9, 0.1]
  result = acceptFriendChallenge challenge.id, (-> rolls.shift()), stateFile, 2000
  strictEqual result.game, 'roulette'
  strictEqual result.winnerId, challengerId
  strictEqual result.loserId, opponentId
  strictEqual result.winnerScore, 20
  strictEqual result.loserScore, -20

  { leaderboard, challenges } = getSocialCreditLeaderboard stateFile
  strictEqual challenges.length, 0
  strictEqual leaderboard.find((e) -> e.userId is challengerId).score, 20
  strictEqual leaderboard.find((e) -> e.userId is opponentId).score, -20

test 'stock polymarket bet locks live price, settles after duration, and pays winner', ->
  stateFile = makeTempStateFile()
  creatorId = 'users/108231325290639098422'
  opponentId = 'users/106475513799107614379'

  prices = [140.0, 140.5, 145.0]
  mockFetch = ->
    price = prices.shift()
    Promise.resolve
      ok: true
      status: 200
      json: -> Promise.resolve(chart: result: [meta: { symbol: 'NVDA', regularMarketPrice: price, currency: 'USD' }])

  bet = await createStockBet { creatorId, opponentId, ticker: 'NVDA', direction: 'up', wager: 25, durationMinutes: 5 }, mockFetch, stateFile, 1000
  strictEqual bet.startPrice, 140.0
  strictEqual bet.status, 'open'

  accepted = await acceptStockBet bet.id, mockFetch, stateFile, 2000
  strictEqual accepted.status, 'active'
  strictEqual accepted.startPrice, 140.5

  settled = await settleStockBet bet.id, mockFetch, stateFile, 2000 + 5 * 60_000
  strictEqual settled.draw, false
  strictEqual settled.winnerId, creatorId
  strictEqual settled.loserId, opponentId
  strictEqual settled.endPrice, 145.0

  { leaderboard } = getSocialCreditLeaderboard stateFile
  strictEqual leaderboard.find((e) -> e.userId is creatorId).score, 25
  strictEqual leaderboard.find((e) -> e.userId is opponentId).score, -25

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

  coinAction = routeMessage(
    text: 'coinflip heads 20'
    sender: email: 'aarush@example.com'
  , [], { botEmail: 'bot@example.com', sleeping: false })
  deepStrictEqual coinAction, { type: 'minigame', game: 'coinflip', choice: 'heads', wager: 20 }

  duelAction = routeMessage(
    text: '@Eshant duel 25'
    sender: email: 'aarush@example.com'
  , [], { botEmail: 'bot@example.com', sleeping: false })
  strictEqual duelAction.type, 'duel'
  strictEqual duelAction.action, 'create'
  strictEqual duelAction.wager, 25

  stockAction = routeMessage(
    text: '@Eshant bet NVDA up 30 5m'
    sender: email: 'aarush@example.com'
  , [], { botEmail: 'bot@example.com', sleeping: false })
  strictEqual stockAction.type, 'stock_bet'
  strictEqual stockAction.action, 'create'
  strictEqual stockAction.ticker, 'NVDA'
  strictEqual stockAction.direction, 'up'
  strictEqual stockAction.wager, 30
  strictEqual stockAction.durationMinutes, 5

  ok parseGamesHelpCommand(text: 'Sonny games')

test 'routeMessage routes Sonny steal commands with their tagged target', ->
  target = { userId: 'users/106475513799107614379', displayName: 'Eshant Sonhar' }
  action = routeMessage(
    text: '@Sonny steal @Eshant'
    annotations: [
      {
        type: 'USER_MENTION'
        userMention:
          user:
            name: 'users/bot'
            displayName: 'Sonny'
      }
      {
        type: 'USER_MENTION'
        userMention:
          user:
            name: target.userId
            displayName: target.displayName
      }
    ]
    sender: name: 'users/108674968642475738151', displayName: 'Daksh Saksena'
  , [], { botEmail: 'bot@example.com', botName: 'Sonny', sleeping: false })
  strictEqual action.type, 'social_credit_steal'
  strictEqual action.target.userId, target.userId

test '1v1 friend RPS challenge hides moves until both lock in and pays winner', ->
  stateFile = makeTempStateFile()
  challengerId = 'users/108231325290639098422'
  opponentId = 'users/106475513799107614379'

  rpsRoute = routeMessage(
    text: '@Eshant rps 20'
    sender: email: 'aarush@example.com'
  , [], { botEmail: 'bot@example.com', sleeping: false })
  strictEqual rpsRoute.type, 'duel'
  strictEqual rpsRoute.action, 'create_rps'
  strictEqual rpsRoute.wager, 20

  challenge = createRpsChallenge { challengerId, opponentId, wager: 20 }, stateFile, 1000
  first = submitRpsMove challenge.id, challengerId, 'rock', stateFile, 1500
  strictEqual first.resolved, false
  strictEqual first.challengerPicked, true
  strictEqual first.opponentPicked, false
  strictEqual getRpsChallenge(challenge.id, stateFile).challengerPicked, true

  result = submitRpsMove challenge.id, opponentId, 'paper', stateFile, 2000
  strictEqual result.resolved, true
  strictEqual result.tie, false
  strictEqual result.winnerId, opponentId
  strictEqual result.loserId, challengerId
  strictEqual result.winnerScore, 20
  strictEqual result.loserScore, -20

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
