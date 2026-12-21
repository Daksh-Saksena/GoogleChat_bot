test = require 'node:test'
assert = require 'node:assert/strict'
fs = require 'node:fs'
os = require 'node:os'
path = require 'node:path'

{
  parseVersusCommand
  createVersusMatch
  markVersusDmStatus
  getVersusMatchView
  submitVersusAction
} = require '../../src/coffee/versus_games'
{ routeMessage } = require '../../src/coffee/message_router'
{ getSocialCreditLeaderboard, applySocialCreditSteal, getJailRemainingMs, JAIL_DURATION_MS } = require '../../src/coffee/social_credit'

makeTempFiles = ->
  dir = fs.mkdtempSync path.join(os.tmpdir(), 'versus-test-')
  {
    dir
    versusFile: path.join(dir, 'versus.json')
    stateFile: path.join(dir, 'state.json')
  }

test 'parseVersusCommand matches @Friend play <game> <wager> and interactive-only @Friend penalty 100', ->
  msg1 =
    text: '@Arpith Rajeev play plinko 1000'
    annotations: [
      type: 'USER_MENTION'
      userMention: { user: { name: 'users/arpith', displayName: 'Arpith Rajeev' } }
    ]
  res1 = parseVersusCommand msg1
  assert.equal res1.game, 'plinko'
  assert.equal res1.wager, 1000
  assert.equal res1.target.displayName, 'Arpith Rajeev'

  msg2 =
    text: '@Ayush Mehrotra penalty 250'
    annotations: [
      type: 'USER_MENTION'
      userMention: { user: { name: 'users/ayush', displayName: 'Ayush Mehrotra' } }
    ]
  res2 = parseVersusCommand msg2
  assert.equal res2.game, 'penalty'
  assert.equal res2.wager, 250

  routed = routeMessage Object.assign({ sender: { name: 'users/daksh', email: 'daksh@example.com', displayName: 'daksh saksena' } }, msg1), [], { botEmail: 'bot@example.com' }
  assert.equal routed.type, 'play_versus'
  assert.equal routed.game, 'plinko'

test '1v1 Poker hides opponent hand until showdown and settles social credit', ->
  { versusFile, stateFile } = makeTempFiles()
  match = createVersusMatch {
    challengerId: 'users/p1', challengerName: 'Daksh'
    opponentId: 'users/p2', opponentName: 'Arpith'
    game: 'poker', wager: 500
  }, versusFile, -> 0.3

  viewP1 = getVersusMatchView match.id, 'p1', versusFile, stateFile
  assert.equal viewP1.state.p1.hand[0].hidden, undefined
  assert.equal viewP1.state.p2.hand[0].hidden, true

  r1 = submitVersusAction match.id, 'p1', { action: 'draw', holdIndices: [0, 1, 2, 3, 4] }, versusFile, stateFile
  assert.equal r1.settledNow, false
  r2 = submitVersusAction match.id, 'p2', { action: 'draw', holdIndices: [0, 1, 2, 3, 4] }, versusFile, stateFile
  assert.equal r2.settledNow, true
  assert.equal r2.match.status, 'done'
  assert.ok r2.match.result.summary.includes('Daksh')

test '1v1 Plinko drops side-by-side paths and settles winner', ->
  { versusFile, stateFile } = makeTempFiles()
  match = createVersusMatch {
    challengerId: 'users/p1', challengerName: 'Daksh'
    opponentId: 'users/p2', opponentName: 'Arpith'
    game: 'plinko', wager: 200
  }, versusFile

  # P1 always goes right -> bucket 8 (5x)
  r1 = submitVersusAction match.id, 'p1', { action: 'drop' }, versusFile, stateFile, -> 0.9
  assert.equal r1.settledNow, false
  # P2 alternates -> bucket 4 (0.5x)
  alt = 0
  r2 = submitVersusAction match.id, 'p2', { action: 'drop' }, versusFile, stateFile, ->
    alt += 1
    if alt % 2 is 0 then 0.9 else 0.1
  assert.equal r2.settledNow, true
  assert.equal r2.match.result.winnerRole, 'p1'
  lb = getSocialCreditLeaderboard stateFile
  p1Row = lb.leaderboard.find (e) -> e.userId is 'users/p1'
  p2Row = lb.leaderboard.find (e) -> e.userId is 'users/p2'
  assert.equal p1Row.score, 200
  assert.equal p2Row.score, -200

test '1v1 Roulette supports Let It Ride doubling stakes and then settling', ->
  { versusFile, stateFile } = makeTempFiles()
  match = createVersusMatch {
    challengerId: 'users/p1', challengerName: 'Daksh'
    opponentId: 'users/p2', opponentName: 'Arpith'
    game: 'roulette', wager: 100
  }, versusFile

  submitVersusAction match.id, 'p1', { action: 'bet', choice: 'red' }, versusFile, stateFile
  # Spin lands on 1 (red)
  spin1 = submitVersusAction match.id, 'p2', { action: 'bet', choice: 'black' }, versusFile, stateFile, -> 1 / 37
  assert.equal spin1.settledNow, false
  assert.equal spin1.view.state.phase, 'post_spin'
  assert.equal spin1.view.state.pendingWinner, 'p1'

  # Both click Let It Ride -> doubles wager to 200 and starts Round 2
  submitVersusAction match.id, 'p1', { action: 'ride' }, versusFile, stateFile
  ride2 = submitVersusAction match.id, 'p2', { action: 'ride' }, versusFile, stateFile
  assert.equal ride2.view.wager, 200
  assert.equal ride2.view.state.round, 2
  assert.equal ride2.view.state.phase, 'betting'

  # Round 2 spin lands on 2 (black) -> p2 wins 200
  submitVersusAction match.id, 'p1', { action: 'bet', choice: 'red' }, versusFile, stateFile
  submitVersusAction match.id, 'p2', { action: 'bet', choice: 'black' }, versusFile, stateFile, -> 2 / 37
  settled = submitVersusAction match.id, 'p2', { action: 'settle' }, versusFile, stateFile
  assert.equal settled.settledNow, true
  assert.equal settled.match.result.winnerRole, 'p2'
  assert.equal settled.match.result.wager, 200

test '1v1 Penalty Shootout alternates Striker vs Keeper', ->
  { versusFile, stateFile } = makeTempFiles()
  match = createVersusMatch {
    challengerId: 'users/p1', challengerName: 'Daksh'
    opponentId: 'users/p2', opponentName: 'Arpith'
    game: 'penalty', wager: 150
  }, versusFile

  # 6 kicks: P1 scores all 3, P2 gets saved all 3
  for kick in [0...6]
    if kick % 2 is 0
      # P1 shoots left, P2 dives right -> GOAL
      submitVersusAction match.id, 'p1', { action: 'pick', dir: 'left' }, versusFile, stateFile
      res = submitVersusAction match.id, 'p2', { action: 'pick', dir: 'right' }, versusFile, stateFile
    else
      # P2 shoots center, P1 dives center -> SAVED
      submitVersusAction match.id, 'p2', { action: 'pick', dir: 'center' }, versusFile, stateFile
      res = submitVersusAction match.id, 'p1', { action: 'pick', dir: 'center' }, versusFile, stateFile
    if kick is 5
      assert.equal res.settledNow, true
      assert.equal res.match.result.winnerRole, 'p1'
      assert.equal res.match.state.scores.p1, 3
      assert.equal res.match.state.scores.p2, 0

test 'all-in wager resolves full balance, Memory has 3 difficulty tiers, and Ayush is on default leaderboard', ->
  { versusFile, stateFile } = makeTempFiles()
  lb = getSocialCreditLeaderboard stateFile
  assert.ok lb.leaderboard.some((e) -> e.displayName is 'Ayush Mehrotra')

  # Memory tiers: 0.1 -> EASY (5 tiles, 4x4), 0.45 -> MEDIUM (7 tiles, 4x4), 0.8 -> REALLY HARD (10 tiles, 5x5)
  mEasy = createVersusMatch { challengerId: 'users/p1', challengerName: 'Daksh', opponentId: 'users/p2', opponentName: 'Arpith', game: 'memory', wager: 50 }, versusFile, -> 0.1
  assert.equal mEasy.state.difficulty, 'EASY'
  assert.equal mEasy.state.targetCount, 5
  assert.equal mEasy.state.gridSize, 4

  mMed = createVersusMatch { challengerId: 'users/p1', challengerName: 'Daksh', opponentId: 'users/p2', opponentName: 'Arpith', game: 'memory', wager: 50 }, versusFile, -> 0.45
  assert.equal mMed.state.difficulty, 'MEDIUM'
  assert.equal mMed.state.targetCount, 7

  mHard = createVersusMatch { challengerId: 'users/p1', challengerName: 'Daksh', opponentId: 'users/p2', opponentName: 'Arpith', game: 'memory', wager: 50 }, versusFile, -> 0.8
  assert.equal mHard.state.difficulty, 'REALLY HARD'
  assert.equal mHard.state.targetCount, 10
  assert.equal mHard.state.gridSize, 5

  # All-in fails at 0 balance, succeeds when positive
  assert.throws (-> createVersusMatch { challengerId: 'users/p1', challengerName: 'Daksh', opponentId: 'users/p2', opponentName: 'Arpith', game: 'plinko', wager: 'all' }, versusFile, Math.random, Date.now(), stateFile), /positive Social Credit/
  fs.writeFileSync stateFile, JSON.stringify({ scores: { 'users/p1': { userId: 'users/p1', displayName: 'Daksh', score: 777 } }, history: [], challenges: [], stockBets: [] })
  mAll = createVersusMatch { challengerId: 'users/p1', challengerName: 'Daksh', opponentId: 'users/p2', opponentName: 'Arpith', game: 'plinko', wager: 'all' }, versusFile, Math.random, Date.now(), stateFile
  assert.equal mAll.wager, 777

test 'getting caught stealing 3 times in a row sends user to jail for 5 minutes and blocks actions', ->
  { versusFile, stateFile } = makeTempFiles()
  fs.writeFileSync stateFile, JSON.stringify({
    scores:
      'users/thief': { userId: 'users/thief', displayName: 'Thief', score: 100 }
      'users/victim': { userId: 'users/victim', displayName: 'Victim', score: 1000 }
    history: [], challenges: [], stockBets: []
  })
  sender = { name: 'users/thief', displayName: 'Thief' }
  target = { userId: 'users/victim', displayName: 'Victim' }
  t0 = 1_700_000_000_000

  e1 = applySocialCreditSteal sender, target, (-> 0.9), stateFile, t0
  assert.equal e1.outcome, 'caught'
  assert.equal e1.failStreak, 1
  assert.equal e1.jailed, false

  e2 = applySocialCreditSteal sender, target, (-> 0.9), stateFile, t0 + 1000
  assert.equal e2.failStreak, 2
  assert.equal e2.jailed, false

  e3 = applySocialCreditSteal sender, target, (-> 0.9), stateFile, t0 + 2000
  assert.equal e3.jailed, true
  assert.equal getJailRemainingMs('users/thief', stateFile, t0 + 2000), JAIL_DURATION_MS

  # Blocked while in jail
  blocked = applySocialCreditSteal sender, target, (-> 0.1), stateFile, t0 + 60_000
  assert.equal blocked.invalid, true
  assert.equal blocked.jailed, true
  assert.throws (-> createVersusMatch { challengerId: 'users/thief', challengerName: 'Thief', opponentId: 'users/victim', opponentName: 'Victim', game: 'plinko', wager: 10 }, versusFile, Math.random, t0 + 60_000, stateFile), /JAIL/

  # Free after 5 minutes
  assert.equal getJailRemainingMs('users/thief', stateFile, t0 + 2000 + JAIL_DURATION_MS), 0

test 'DM-locked 1v1 matches enforce private tokens and keep group link spectate-only', ->
  { versusFile, stateFile } = makeTempFiles()
  match = createVersusMatch {
    challengerId: 'users/p1', challengerName: 'Daksh'
    opponentId: 'users/p2', opponentName: 'Arpith'
    game: 'poker', wager: 100
  }, versusFile
  markVersusDmStatus match.id, { p1: true, p2: true }, versusFile

  # Spectator trying to pass role='p1' without token gets forced to spectator and sees hidden cards
  specView = getVersusMatchView match.id, 'p1', versusFile, stateFile, Date.now(), null
  assert.equal specView.viewerRole, 'spectator'
  assert.equal specView.state.p1.hand[0].hidden, true
  assert.equal specView.state.p2.hand[0].hidden, true
  assert.throws (-> submitVersusAction match.id, 'p1', { action: 'draw', holdIndices: [] }, versusFile, stateFile), /Spectators cannot make moves/

  # Valid p1Token sees own cards and can act
  p1View = getVersusMatchView match.id, 'spectator', versusFile, stateFile, Date.now(), match.p1Token
  assert.equal p1View.viewerRole, 'p1'
  assert.equal p1View.state.p1.hand[0].hidden, undefined
  assert.equal p1View.state.p2.hand[0].hidden, true
  r1 = submitVersusAction match.id, 'spectator', { action: 'draw', holdIndices: [0, 1, 2, 3, 4], token: match.p1Token }, versusFile, stateFile
  assert.equal r1.view.viewerRole, 'p1'

test 'play random random picks a random game and wager between 1 and 1 billion, and 1v1 2D skill games settle by live score', ->
  { versusFile, stateFile } = makeTempFiles()
  mRand = createVersusMatch {
    challengerId: 'users/p1', challengerName: 'Daksh'
    opponentId: 'users/p2', opponentName: 'Arpith'
    game: 'random', wager: 'random'
  }, versusFile, (-> 0.5), Date.now(), stateFile
  assert.ok mRand.game isnt 'random'
  assert.ok mRand.wager >= 1 and mRand.wager <= 1_000_000_000

  mDash = createVersusMatch {
    challengerId: 'users/p1', challengerName: 'Daksh'
    opponentId: 'users/p2', opponentName: 'Arpith'
    game: 'dash', wager: 300
  }, versusFile, Math.random, Date.now(), stateFile
  assert.equal mDash.state.is2d, true
  submitVersusAction mDash.id, 'p1', { action: 'score_update', score: 650, label: '650m', done: true }, versusFile, stateFile
  fin = submitVersusAction mDash.id, 'p2', { action: 'score_update', score: 420, label: '420m', done: true }, versusFile, stateFile
  assert.equal fin.settledNow, true
  assert.equal fin.match.result.winnerRole, 'p1'
  assert.equal fin.match.result.wager, 300

  # Tie (e.g. 0 vs 0 crossings in Frogger) triggers Sudden Death Redo instead of draw
  mFrog = createVersusMatch {
    challengerId: 'users/p1', challengerName: 'Daksh'
    opponentId: 'users/p2', opponentName: 'Arpith'
    game: 'frogger', wager: 250
  }, versusFile, Math.random, Date.now(), stateFile
  submitVersusAction mFrog.id, 'p1', { action: 'score_update', round: 1, score: 0, label: '0 crossings', done: true }, versusFile, stateFile
  tieRes = submitVersusAction mFrog.id, 'p2', { action: 'score_update', round: 1, score: 0, label: '0 crossings', done: true }, versusFile, stateFile
  assert.equal tieRes.settledNow, false
  assert.equal tieRes.match.status, 'playing'
  assert.equal tieRes.view.state.round, 2
  assert.equal tieRes.view.state.p1.done, false
  assert.equal tieRes.view.state.p2.done, false

  # Round 2 resolves winner
  submitVersusAction mFrog.id, 'p1', { action: 'score_update', round: 2, score: 2, label: '2 crossings', done: true }, versusFile, stateFile
  win2 = submitVersusAction mFrog.id, 'p2', { action: 'score_update', round: 2, score: 1, label: '1 crossings', done: true }, versusFile, stateFile
  assert.equal win2.settledNow, true
  assert.equal win2.match.result.winnerRole, 'p1'
