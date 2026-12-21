fs = require 'node:fs'
path = require 'node:path'
{
  loadSocialCreditState
  saveSocialCreditState
  CANONICAL_MEMBERS
  assertNotJailed
  parseWagerToken
  resolveWagerAmount
} = require './social_credit'

DEFAULT_SESSIONS_FILE = path.resolve 'arcade_sessions.json'
MAX_SESSIONS = 100

ARCADE_GAMES =
  blackjack: { name: 'Blackjack', emoji: '🃏', maxMult: 1.5, desc: 'Hit or Stand against Sonny (21 = +1.5x)' }
  poker: { name: '5-Card Draw Poker', emoji: '♠️', maxMult: 2, desc: 'Hold & draw cards vs Sonny (Flush+ = +2x)' }
  roulette: { name: 'Animated Roulette', emoji: '🎡', maxMult: 1000, desc: 'Spin the wheel on Red/Black/Even/Odd/0 Green & Let It Ride!' }
  mines: { name: '5x5 Mines', emoji: '💣', maxMult: 6, desc: 'Pick gems on a 5x5 grid & cash out before hitting a bomb' }
  crash: { name: 'Live Rocket Crash', emoji: '🚀', maxMult: 10, desc: 'Watch the multiplier climb & cash out before explosion' }
  plinko: { name: 'Plinko Drop', emoji: '🔴', maxMult: 5, desc: 'Drop a ball through pegs into 0x to 5x buckets' }
  higherlower: { name: 'Higher / Lower Streak', emoji: '🃏', maxMult: 5, desc: 'Chain up to 4 card guesses & cash out anytime' }
  penalty: { name: 'Penalty Shootout', emoji: '⚽', maxMult: 2, desc: '3 kicks vs Sonny the keeper (2+ goals wins, 3 = +2x)' }
  reaction: { name: 'Reaction Time Duel', emoji: '⚡', maxMult: 1.5, desc: 'Click when green (<260ms = +1.5x, <340ms = +1x)' }
  memory: { name: 'Memory Flash', emoji: '🧠', maxMult: 5, desc: '30% Easy (5 tiles) / 30% Medium (7 tiles) / 40% REALLY HARD (10 tiles on 5x5!)' }
  wordscramble: { name: 'Word Scramble', emoji: '🔤', maxMult: 1.5, desc: 'Unscramble the word in 12s (<5s = +1.5x)' }
  mathblitz: { name: 'Mental Math Blitz', emoji: '🧮', maxMult: 1.5, desc: 'Solve 3 quick math problems in 15s (+1.5x)' }
  dash: { name: 'Neon Platformer Dash', emoji: '🏃', maxMult: 4, is2d: true, desc: '2D side-scrolling platformer: jump & double-jump over spikes and gaps!' }
  flappy: { name: 'Cyber Flappy', emoji: '🐦', maxMult: 5, is2d: true, desc: '2D physics skill game: flap through neon laser pipes!' }
  snake: { name: 'Turbo Neon Snake', emoji: '🐍', maxMult: 5, is2d: true, desc: '2D classic arcade: eat glowing apples & golden combos without crashing!' }
  breakout: { name: 'Laser Breakout', emoji: '🧱', maxMult: 4, is2d: true, desc: '2D paddle & ball physics: smash all 4 rows of neon bricks!' }
  invaders: { name: 'Space Invaders', emoji: '👾', maxMult: 4, is2d: true, desc: '2D arcade shooter: blast descending alien waves & dodge lasers!' }
  stacker: { name: 'Precision Tower Stacker', emoji: '🏗️', maxMult: 5, is2d: true, desc: '2D timing skill: drop sliding blocks with pixel precision!' }
  aim: { name: 'Flick Aim Trainer', emoji: '🎯', maxMult: 4, is2d: true, desc: '2D FPS reflex trainer: click shrinking targets & chain streaks in 20s!' }
  pong: { name: 'Hyper Rally Pong', emoji: '🏓', maxMult: 3, is2d: true, desc: '2D neon Pong: beat the accelerating bot first to 5!' }
  asteroids: { name: 'Gravity Dodge', emoji: '☄️', maxMult: 5, is2d: true, desc: '2D bullet-hell survival: weave past homing meteors & laser waves!' }
  frogger: { name: 'Neon Crossy Dash', emoji: '🐸', maxMult: 5, is2d: true, desc: '2D lane-crossing platformer: dodge cyber-traffic & reach the goal!' }

SKILL_2D_GAMES = ['dash', 'flappy', 'snake', 'breakout', 'invaders', 'stacker', 'aim', 'pong', 'asteroids', 'frogger']

GAME_ALIASES =
  blackjack: 'blackjack'
  bj: 'blackjack'
  poker: 'poker'
  roulette: 'roulette'
  mines: 'mines'
  crash: 'crash'
  plinko: 'plinko'
  higherlower: 'higherlower'
  highlow: 'higherlower'
  hilo: 'higherlower'
  penalty: 'penalty'
  football: 'penalty'
  soccer: 'penalty'
  reaction: 'reaction'
  reflex: 'reaction'
  memory: 'memory'
  wordscramble: 'wordscramble'
  scramble: 'wordscramble'
  mathblitz: 'mathblitz'
  math: 'mathblitz'
  dash: 'dash'
  platformer: 'dash'
  gd: 'dash'
  flappy: 'flappy'
  flappybird: 'flappy'
  snake: 'snake'
  breakout: 'breakout'
  bricks: 'breakout'
  invaders: 'invaders'
  space: 'invaders'
  shooter: 'invaders'
  stacker: 'stacker'
  stack: 'stacker'
  tower: 'stacker'
  aim: 'aim'
  aimtrainer: 'aim'
  pong: 'pong'
  asteroids: 'asteroids'
  dodge: 'asteroids'
  frogger: 'frogger'
  crossy: 'frogger'
  random: 'random'
  rand: 'random'
  rng: 'random'

loadSessions = (sessionsFile = DEFAULT_SESSIONS_FILE) ->
  try
    if fs.existsSync sessionsFile
      parsed = JSON.parse fs.readFileSync(sessionsFile, 'utf8')
      return parsed if parsed and typeof parsed is 'object'
  catch error
    console.error "Could not load arcade sessions: #{error.message}"
  {}

saveSessions = (sessions, sessionsFile = DEFAULT_SESSIONS_FILE) ->
  try
    keys = Object.keys(sessions)
    if keys.length > MAX_SESSIONS
      for key in keys.slice(0, keys.length - MAX_SESSIONS)
        delete sessions[key]
    fs.writeFileSync sessionsFile, JSON.stringify(sessions, null, 2), 'utf8'
  catch error
    console.error "Could not save arcade sessions: #{error.message}"

parsePlayCommand = (message) ->
  text = String(message?.text ? '').trim()
  cleaned = text.replace(/^\s*(?:@?sonny|@?sunny|@?tarkin)\b[\s,:-]*/i, '').trim()
  match = cleaned.match /^play\s+([a-z0-9_]+)\s+(\d+|all(?:-?in)?|random|rand|rng)$/i
  return null unless match
  game = GAME_ALIASES[match[1].toLowerCase()]
  return null unless game
  {
    game
    wager: parseWagerToken(match[2])
  }

pickRandomGameKey = (randomFn = Math.random) ->
  keys = Object.keys(ARCADE_GAMES)
  keys[Math.floor(randomFn() * keys.length)]

createArcadeSession = ({ userId, displayName, game, wager }, sessionsFile = DEFAULT_SESSIONS_FILE, nowMs = Date.now(), stateFile = undefined, randomFn = Math.random) ->
  resolvedGame = if game is 'random' then pickRandomGameKey(randomFn) else game
  meta = ARCADE_GAMES[resolvedGame]
  throw new Error 'Unknown arcade game.' unless meta
  assertNotJailed userId, stateFile, nowMs
  bet = resolveWagerAmount wager, userId, stateFile, randomFn

  sessions = loadSessions sessionsFile
  id = "#{resolvedGame}-#{nowMs}-#{Math.random().toString(36).slice(2, 7)}"
  session =
    id: id
    userId: userId
    displayName: displayName or 'Player'
    game: resolvedGame
    gameName: meta.name
    emoji: meta.emoji
    wager: bet
    maxMult: meta.maxMult
    seed: Math.floor(randomFn() * 1_000_000)
    status: 'open'
    createdAt: new Date(nowMs).toISOString()
    result: null

  sessions[id] = session
  saveSessions sessions, sessionsFile
  session

getArcadeSession = (sessionId, sessionsFile = DEFAULT_SESSIONS_FILE) ->
  sessions = loadSessions sessionsFile
  sessions[sessionId] ? null

finishArcadeSession = (sessionId, { outcome, multiplier = 0, summary = '' }, sessionsFile = DEFAULT_SESSIONS_FILE, stateFile = undefined, nowMs = Date.now()) ->
  sessions = loadSessions sessionsFile
  session = sessions[sessionId]
  throw new Error 'Game session not found.' unless session
  throw new Error 'This round was already finished!' if session.status isnt 'open'

  meta = ARCADE_GAMES[session.game]
  bet = session.wager
  mult = Number(multiplier)
  mult = 0 unless Number.isFinite(mult)
  mult = Math.max(-1, Math.min(meta.maxMult, mult))

  delta =
    if outcome is 'push'
      0
    else if outcome is 'lose'
      -bet
    else
      Math.round(bet * mult)

  state = loadSocialCreditState stateFile
  entry = state.scores[session.userId] ? {
    userId: session.userId
    displayName: session.displayName
    score: 0
  }
  entry.displayName = session.displayName if session.displayName
  entry.score = (Number(entry.score) or 0) + delta
  state.scores[session.userId] = entry

  event =
    userId: session.userId
    displayName: entry.displayName
    kind: "arcade_#{session.game}"
    delta: delta
    newScore: entry.score
    actorName: "#{session.gameName}"
    timestamp: new Date(nowMs).toISOString()

  state.history.unshift event
  state.history = state.history.slice 0, 50
  saveSocialCreditState state, stateFile

  session.status = 'done'
  session.result =
    outcome: outcome
    delta: delta
    newScore: entry.score
    summary: String(summary ? '').slice(0, 180)
  sessions[sessionId] = session
  saveSessions sessions, sessionsFile

  {
    session
    delta
    newScore: entry.score
    outcome
    summary: session.result.summary
  }

ARCADE_LIST_TEXT = """🕹️ *INTERACTIVE PLAYABLE GAMES* (Type `play <game> <wager>` to get a live game link!)
• `play blackjack <wager>` — 🃏 Hit/Stand vs Sonny (+1x, 21 = +1.5x)
• `play poker <wager>` — ♠️ 5-Card Draw vs Sonny (+1x, Flush+ = +2x)
• `play roulette <wager>` — 🎡 Animated spinning wheel (+1x, Green 0 = +14x)
• `play mines <wager>` — 💣 5x5 interactive grid (cash out anytime)
• `play crash <wager>` — 🚀 Live rising rocket (cash out before boom)
• `play plinko <wager>` — 🔴 Animated peg-drop board (up to 5x)
• `play higherlower <wager>` — 🃏 4-card streak challenge (up to 5x)
• `play penalty <wager>` — ⚽ 3-kick shootout vs Sonny (+1x / +2x)
• `play reaction <wager>` — ⚡ Click when green (<260ms = +1.5x)
• `play memory <wager>` — 🧠 Memorize 5 flashing tiles (+1.5x)
• `play wordscramble <wager>` — 🔤 Unscramble in 12s (+1x / +1.5x)
• `play mathblitz <wager>` — 🧮 3 math Qs in 15s (+1.5x)"""

module.exports = {
  ARCADE_GAMES
  ARCADE_LIST_TEXT
  GAME_ALIASES
  SKILL_2D_GAMES
  pickRandomGameKey
  createArcadeSession
  finishArcadeSession
  getArcadeSession
  parsePlayCommand
}
