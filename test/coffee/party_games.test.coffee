test = require 'node:test'
assert = require 'node:assert/strict'
fs = require 'node:fs'
os = require 'node:os'
path = require 'node:path'

{
  PARTY_GAMES
  parsePartyCommand
  createPartyMatch
  markPartyDmStatus
  getPartyMatchView
  submitPartyAction
} = require '../../src/coffee/party_games'
{ routeMessage } = require '../../src/coffee/message_router'
{ getSocialCreditLeaderboard } = require '../../src/coffee/social_credit'

makeTempFiles = ->
  dir = fs.mkdtempSync path.join(os.tmpdir(), 'party-test-')
  {
    partyFile: path.join(dir, 'party.json')
    stateFile: path.join(dir, 'state.json')
  }

test 'has 10 3-player party games and routes @A @B play <game> <wager> to play_party', ->
  assert.equal Object.keys(PARTY_GAMES).length, 10
  msg =
    text: '@Arpith Rajeev @Ayush Mehrotra play standoff 500'
    sender: { name: 'users/daksh', email: 'daksh@example.com', displayName: 'Daksh Saksena' }
    annotations: [
      { type: 'USER_MENTION', userMention: { user: { name: 'users/arpith', displayName: 'Arpith Rajeev' } } }
      { type: 'USER_MENTION', userMention: { user: { name: 'users/ayush', displayName: 'Ayush Mehrotra' } } }
    ]
  parsed = parsePartyCommand msg, { botEmail: 'bot@example.com' }
  assert.equal parsed.game, 'standoff'
  assert.equal parsed.wager, 500
  assert.equal parsed.targets.length, 2

  routed = routeMessage msg, [], { botEmail: 'bot@example.com' }
  assert.equal routed.type, 'play_party'
  assert.equal routed.game, 'standoff'

test '3-Way Mexican Standoff settles winner-takes-all (+2x wager, -1x each loser) and enforces DM tokens', ->
  { partyFile, stateFile } = makeTempFiles()
  match = createPartyMatch {
    p1: { userId: 'users/p1', displayName: 'Daksh' }
    p2: { userId: 'users/p2', displayName: 'Arpith' }
    p3: { userId: 'users/p3', displayName: 'Ayush' }
    game: 'standoff', wager: 200
  }, partyFile
  markPartyDmStatus match.id, { p1: true, p2: true, p3: true }, partyFile

  # Spectator cannot act
  assert.throws (-> submitPartyAction match.id, 'p1', { action: 'pick', choice: 'p2' }, partyFile, stateFile), /Spectators cannot make moves/

  # P1 shields, P2 shoots P3, P3 shoots P2 -> both P2 and P3 eliminated, P1 wins +400!
  submitPartyAction match.id, 'p1', { action: 'pick', choice: 'shield', token: match.tokens.p1 }, partyFile, stateFile
  submitPartyAction match.id, 'p2', { action: 'pick', choice: 'p3', token: match.tokens.p2 }, partyFile, stateFile
  res = submitPartyAction match.id, 'p3', { action: 'pick', choice: 'p2', token: match.tokens.p3 }, partyFile, stateFile
  assert.equal res.settledNow, true
  assert.deepEqual res.match.result.winnerRoles, ['p1']
  assert.equal res.match.result.payout, 400

  lb = getSocialCreditLeaderboard stateFile
  assert.equal lb.leaderboard.find((e) -> e.userId is 'users/p1').score, 400
  assert.equal lb.leaderboard.find((e) -> e.userId is 'users/p2').score, -200
  assert.equal lb.leaderboard.find((e) -> e.userId is 'users/p3').score, -200

test '3-Way Vault Heist rewards solo stealer and penalizes 2+ stealers', ->
  { partyFile, stateFile } = makeTempFiles()
  match = createPartyMatch {
    p1: { userId: 'users/p1', displayName: 'Daksh' }
    p2: { userId: 'users/p2', displayName: 'Arpith' }
    p3: { userId: 'users/p3', displayName: 'Ayush' }
    game: 'heist', wager: 100
  }, partyFile

  # Round 1: P1 steals solo (+12), P2 & P3 split (0)
  submitPartyAction match.id, 'p1', { action: 'pick', choice: 'steal' }, partyFile, stateFile
  submitPartyAction match.id, 'p2', { action: 'pick', choice: 'split' }, partyFile, stateFile
  r1 = submitPartyAction match.id, 'p3', { action: 'pick', choice: 'split' }, partyFile, stateFile
  assert.equal r1.view.state.gold.p1, 12

  # Round 2: P1 & P2 both steal (0 each), P3 guards (+3)
  submitPartyAction match.id, 'p1', { action: 'pick', choice: 'steal' }, partyFile, stateFile
  submitPartyAction match.id, 'p2', { action: 'pick', choice: 'steal' }, partyFile, stateFile
  r2 = submitPartyAction match.id, 'p3', { action: 'pick', choice: 'guard' }, partyFile, stateFile
  assert.equal r2.view.state.gold.p3, 3

  # Round 3: all guard (+3 each) -> P1 wins 15 vs 3 vs 6
  submitPartyAction match.id, 'p1', { action: 'pick', choice: 'guard' }, partyFile, stateFile
  submitPartyAction match.id, 'p2', { action: 'pick', choice: 'guard' }, partyFile, stateFile
  r3 = submitPartyAction match.id, 'p3', { action: 'pick', choice: 'guard' }, partyFile, stateFile
  assert.equal r3.settledNow, true
  assert.deepEqual r3.match.result.winnerRoles, ['p1']
