{ deepStrictEqual, ok, strictEqual, throws } = require 'node:assert'
{ test } = require 'node:test'
fs = require 'node:fs'
os = require 'node:os'
path = require 'node:path'
{
  ARCADE_GAMES
  createArcadeSession
  finishArcadeSession
  getArcadeSession
  parsePlayCommand
} = require '../../src/coffee/arcade_games'
{ getSocialCreditLeaderboard } = require '../../src/coffee/social_credit'
{ routeMessage } = require '../../src/coffee/message_router'

makeTempFiles = ->
  dir = fs.mkdtempSync path.join(os.tmpdir(), 'arcade-test-')
  {
    sessionsFile: path.join dir, 'arcade_sessions.json'
    stateFile: path.join dir, 'social_credit.json'
  }

test 'has 22 interactive playable arcade games and parses play commands including random random', ->
  strictEqual Object.keys(ARCADE_GAMES).length, 22
  deepStrictEqual parsePlayCommand(text: 'play blackjack 50'), { game: 'blackjack', wager: 50 }
  deepStrictEqual parsePlayCommand(text: 'Sonny play roulette 100'), { game: 'roulette', wager: 100 }
  deepStrictEqual parsePlayCommand(text: 'play dash 25'), { game: 'dash', wager: 25 }
  deepStrictEqual parsePlayCommand(text: 'play random random'), { game: 'random', wager: 'random' }
  strictEqual parsePlayCommand(text: 'play unknown 50'), null

test 'routeMessage routes play commands to play_arcade', ->
  action = routeMessage(
    text: 'play plinko 40'
    sender: email: 'daksh@example.com'
  , [], { botEmail: 'bot@example.com', sleeping: false })
  deepStrictEqual action, { type: 'play_arcade', game: 'plinko', wager: 40 }

test 'arcade session settles once, clamps multiplier, and updates social credit', ->
  { sessionsFile, stateFile } = makeTempFiles()
  session = createArcadeSession
    userId: 'users/999999'
    displayName: 'Ayush Mehrotra'
    game: 'blackjack'
    wager: 100
  , sessionsFile, 1000

  strictEqual getArcadeSession(session.id, sessionsFile).status, 'open'

  # Multiplier clamped to blackjack maxMult (1.5)
  res = finishArcadeSession session.id, { outcome: 'win', multiplier: 99, summary: 'Blackjack 21!' }, sessionsFile, stateFile, 2000
  strictEqual res.delta, 150
  strictEqual res.newScore, 150

  # Cannot finish the same session twice
  throws (-> finishArcadeSession session.id, { outcome: 'win', multiplier: 1, summary: 'Replay' }, sessionsFile, stateFile, 3000), /already finished/

  { leaderboard } = getSocialCreditLeaderboard stateFile
  ayush = leaderboard.find (e) -> e.userId is 'users/999999'
  strictEqual ayush.score, 150
