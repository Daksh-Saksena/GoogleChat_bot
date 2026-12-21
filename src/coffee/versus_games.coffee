fs = require 'node:fs'
path = require 'node:path'
{
  loadSocialCreditState
  saveSocialCreditState
  assertNotJailed
  extractTaggedTarget
  parseWagerToken
  resolveWagerAmount
} = require './social_credit'
{ ARCADE_GAMES, GAME_ALIASES, SKILL_2D_GAMES, pickRandomGameKey } = require './arcade_games'

DEFAULT_VERSUS_FILE = path.resolve 'versus_sessions.json'
MAX_VERSUS = 100

SUITS = ['♠', '♥', '♦', '♣']
RANKS = ['2', '3', '4', '5', '6', '7', '8', '9', '10', 'J', 'Q', 'K', 'A']
RED_NUMS = new Set([1, 3, 5, 7, 9, 12, 14, 16, 18, 19, 21, 23, 25, 27, 30, 32, 34, 36])
PLINKO_BUCKETS = [5, 2, 1.5, 1, 0.5, 1, 1.5, 2, 5]
SCRAMBLE_WORDS = [
  'SOCIAL', 'CREDIT', 'GAMBLE', 'POKER', 'ROULETTE', 'CASINO', 'TARKIN'
  'SONNY', 'JACKPOT', 'PLINKO', 'ROCKET', 'DIAMOND', 'BLITZ', 'MEMORY'
  'PENALTY', 'STREAK', 'GULAG', 'WINNER', 'SHUFFLE', 'DEALER'
]

loadVersusMatches = (file = DEFAULT_VERSUS_FILE) ->
  try
    if fs.existsSync file
      parsed = JSON.parse fs.readFileSync(file, 'utf8')
      return parsed if parsed and typeof parsed is 'object'
  catch error
    console.error "Could not load versus matches: #{error.message}"
  {}

saveVersusMatches = (matches, file = DEFAULT_VERSUS_FILE) ->
  try
    keys = Object.keys(matches)
    if keys.length > MAX_VERSUS
      for key in keys.slice(0, keys.length - MAX_VERSUS)
        delete matches[key]
    fs.writeFileSync file, JSON.stringify(matches, null, 2), 'utf8'
  catch error
    console.error "Could not save versus matches: #{error.message}"

shuffle = (arr, random = Math.random) ->
  copy = arr.slice()
  i = copy.length - 1
  while i > 0
    j = Math.floor(random() * (i + 1))
    tmp = copy[i]
    copy[i] = copy[j]
    copy[j] = tmp
    i -= 1
  copy

newDeck = (random = Math.random) ->
  deck = []
  for s in SUITS
    for r, idx in RANKS
      deck.push { r, s, v: idx + 2 }
  shuffle deck, random

bjTotal = (hand) ->
  total = 0
  aces = 0
  for c in hand
    if c.r is 'A'
      total += 11
      aces += 1
    else if c.r in ['K', 'Q', 'J']
      total += 10
    else
      total += Number(c.r)
  while total > 21 and aces > 0
    total -= 10
    aces -= 1
  total

evalPokerHand = (hand) ->
  vals = hand.map((c) -> c.v).sort((a, b) -> b - a)
  counts = {}
  for v in vals
    counts[v] = (counts[v] ? 0) + 1
  groups = Object.entries(counts)
    .map(([v, cnt]) -> { v: Number(v), cnt })
    .sort((a, b) -> (b.cnt - a.cnt) or (b.v - a.v))
  flush = hand.every((c) -> c.s is hand[0].s)
  uniq = Array.from(new Set(vals))
  straight = false
  straightHigh = vals[0]
  if uniq.length is 5
    if uniq[0] - uniq[4] is 4
      straight = true
      straightHigh = uniq[0]
    else if uniq.join(',') is '14,5,4,3,2'
      straight = true
      straightHigh = 5

  rank = 0
  name = 'High Card'
  tiebreakers = groups.map((g) -> g.v)
  if straight and flush
    rank = 8
    name = if straightHigh is 14 then 'Royal Flush' else 'Straight Flush'
    tiebreakers = [straightHigh]
  else if groups[0].cnt is 4
    rank = 7
    name = 'Four of a Kind'
  else if groups[0].cnt is 3 and groups[1].cnt is 2
    rank = 6
    name = 'Full House'
  else if flush
    rank = 5
    name = 'Flush'
    tiebreakers = vals
  else if straight
    rank = 4
    name = 'Straight'
    tiebreakers = [straightHigh]
  else if groups[0].cnt is 3
    rank = 3
    name = 'Three of a Kind'
  else if groups[0].cnt is 2 and groups[1].cnt is 2
    rank = 2
    name = 'Two Pair'
  else if groups[0].cnt is 2
    rank = 1
    name = 'One Pair'

  { rank, name, tiebreakers }

comparePokerHands = (a, b) ->
  return 1 if a.rank > b.rank
  return -1 if a.rank < b.rank
  for i in [0...Math.max(a.tiebreakers.length, b.tiebreakers.length)]
    va = a.tiebreakers[i] ? 0
    vb = b.tiebreakers[i] ? 0
    return 1 if va > vb
    return -1 if va < vb
  0

generateMinesBombs = (random = Math.random) ->
  indices = [0...25]
  shuffle(indices, random).slice(0, 5)

minesMultiplier = (safeCount) ->
  return 0 if safeCount <= 0
  mult = 1
  for i in [0...safeCount]
    mult *= (25 - i) / (20 - i)
  Number((mult * 0.96).toFixed(2))

generateMathQuestions = (random = Math.random) ->
  qs = []
  for i in [0...3]
    opRoll = Math.floor(random() * 3)
    if opRoll is 0
      a = 12 + Math.floor(random() * 45)
      b = 11 + Math.floor(random() * 45)
      qs.push { q: "#{a} + #{b}", ans: a + b }
    else if opRoll is 1
      a = 30 + Math.floor(random() * 55)
      b = 8 + Math.floor(random() * 25)
      qs.push { q: "#{a} - #{b}", ans: a - b }
    else
      a = 4 + Math.floor(random() * 11)
      b = 4 + Math.floor(random() * 11)
      qs.push { q: "#{a} × #{b}", ans: a * b }
  qs

scrambleWord = (word, random = Math.random) ->
  chars = word.split('')
  scrambled = shuffle(chars, random).join('')
  if scrambled is word
    scrambled = chars.slice(1).concat(chars[0]).join('')
  scrambled

buildInitialState = (game, random = Math.random) ->
  switch game
    when 'poker'
      deck = newDeck random
      {
        deck: deck.slice(10)
        p1: { hand: deck.slice(0, 5), drawn: false, eval: null }
        p2: { hand: deck.slice(5, 10), drawn: false, eval: null }
      }
    when 'blackjack'
      deck = newDeck random
      p1Hand = [deck[0], deck[2]]
      p2Hand = [deck[1], deck[3]]
      p1Tot = bjTotal p1Hand
      p2Tot = bjTotal p2Hand
      {
        deck: deck.slice(4)
        p1: { hand: p1Hand, done: p1Tot >= 21, busted: false, total: p1Tot }
        p2: { hand: p2Hand, done: p2Tot >= 21, busted: false, total: p2Tot }
      }
    when 'penalty'
      {
        kickIndex: 0
        maxKicks: 6
        scores: { p1: 0, p2: 0 }
        current: { shooter: 'p1', keeper: 'p2', shooterDir: null, keeperDir: null }
        history: []
      }
    when 'plinko'
      {
        p1: { dropped: false, path: null, bucketIdx: null, mult: null }
        p2: { dropped: false, path: null, bucketIdx: null, mult: null }
      }
    when 'crash'
      r = Math.max(0.01, random())
      crashPoint = Math.min(10, Math.max(1.12, Number((0.97 / r).toFixed(2))))
      {
        ready: { p1: false, p2: false }
        launchAt: null
        crashPoint: crashPoint
        p1: { cashedAt: null, busted: false }
        p2: { cashedAt: null, busted: false }
      }
    when 'mines'
      {
        p1: { bombs: generateMinesBombs(random), revealed: [], cashedOut: false, busted: false, mult: 0 }
        p2: { bombs: generateMinesBombs(random), revealed: [], cashedOut: false, busted: false, mult: 0 }
      }
    when 'roulette'
      {
        round: 1
        phase: 'betting'
        p1: { choice: null, mult: 0, ride: false }
        p2: { choice: null, mult: 0, ride: false }
        winningNum: null
        colorTxt: null
        pendingWinner: null
        spun: false
      }
    when 'higherlower'
      deck = newDeck random
      cards = deck.slice(0, 5)
      {
        cards: cards
        p1: { step: 0, done: false, busted: false, mult: 1 }
        p2: { step: 0, done: false, busted: false, mult: 1 }
      }
    when 'reaction'
      {
        ready: { p1: false, p2: false }
        goAt: null
        delayMs: 2200 + Math.floor(random() * 2600)
        p1: { done: false, falseStart: false, ms: null }
        p2: { done: false, falseStart: false, ms: null }
      }
    when 'memory'
      roll = random()
      tier =
        if roll < 0.30
          { difficulty: 'EASY', gridSize: 4, count: 5, flashMs: 1700 }
        else if roll < 0.60
          { difficulty: 'MEDIUM', gridSize: 4, count: 7, flashMs: 1350 }
        else
          { difficulty: 'REALLY HARD', gridSize: 5, count: 10, flashMs: 1150 }
      totalTiles = tier.gridSize * tier.gridSize
      targets = shuffle([0...totalTiles], random).slice(0, tier.count)
      {
        ready: { p1: false, p2: false }
        startedAt: null
        difficulty: tier.difficulty
        gridSize: tier.gridSize
        totalTiles: totalTiles
        flashMs: tier.flashMs
        targetCount: tier.count
        targets: targets
        p1: { picked: [], done: false, wrong: false, score: 0, finishMs: null }
        p2: { picked: [], done: false, wrong: false, score: 0, finishMs: null }
      }
    when 'wordscramble'
      word = SCRAMBLE_WORDS[Math.floor(random() * SCRAMBLE_WORDS.length)]
      {
        ready: { p1: false, p2: false }
        startedAt: null
        word: word
        scrambled: scrambleWord(word, random)
        p1: { attempts: 0, solvedAt: null }
        p2: { attempts: 0, solvedAt: null }
      }
    when 'mathblitz'
      {
        ready: { p1: false, p2: false }
        startedAt: null
        questions: generateMathQuestions(random)
        p1: { index: 0, correct: 0, done: false, finishMs: null }
        p2: { index: 0, correct: 0, done: false, finishMs: null }
      }
    else
      if game in SKILL_2D_GAMES
        {
          is2d: true
          round: 1
          lastTieMessage: null
          seed: Math.floor(random() * 1_000_000)
          p1: { score: 0, label: '0', done: false }
          p2: { score: 0, label: '0', done: false }
        }
      else
        throw new Error "Unsupported versus game: #{game}"

parseVersusCommand = (message, state = {}) ->
  text = String(message?.text ? '').trim()
  return null unless text
  target = extractTaggedTarget message, state.botEmail ? '', state.botName ? 'Tarkin Gupta'
  return null unless target

  cleaned = text
  for annotation in message?.annotations ? []
    continue unless annotation.type is 'USER_MENTION'
    name = annotation.userMention?.user?.displayName
    if name
      cleaned = cleaned.split("@#{name}").join(' ').split(name).join(' ')
  cleaned = cleaned.replace(/^\s*(?:@?sonny|@?sunny|@?tarkin)\b[\s,:-]*/i, '').trim()
  cleaned = cleaned.replace(/@\S+/g, ' ').replace(/\s+/g, ' ').trim()

  # Match "play <game> <wager>" OR direct interactive-only games like "@Friend penalty 100"
  m = cleaned.match /^(?:play|vs|versus)\s+([a-z0-9_]+)\s+(\d+|all(?:-?in)?|random|rand|rng)$/i
  if m
    game = GAME_ALIASES[m[1].toLowerCase()]
    return null unless game
    return { target, game, wager: parseWagerToken(m[2]) }

  interactiveOnly = [
    'poker', 'plinko', 'penalty', 'football', 'soccer', 'reaction', 'reflex', 'memory',
    'wordscramble', 'scramble', 'mathblitz', 'math', 'higherlower', 'hilo',
    'dash', 'platformer', 'gd', 'flappy', 'flappybird', 'snake', 'breakout', 'bricks',
    'invaders', 'space', 'shooter', 'stacker', 'stack', 'tower', 'aim', 'aimtrainer',
    'pong', 'asteroids', 'dodge', 'frogger', 'crossy', 'random', 'rand', 'rng'
  ]
  m2 = cleaned.match /^([a-z0-9_]+)\s+(\d+|all(?:-?in)?|random|rand|rng)$/i
  if m2 and m2[1].toLowerCase() in interactiveOnly
    game = GAME_ALIASES[m2[1].toLowerCase()]
    return { target, game, wager: parseWagerToken(m2[2]) } if game

  null

createVersusMatch = ({ challengerId, challengerName, opponentId, opponentName, game, wager }, file = DEFAULT_VERSUS_FILE, random = Math.random, nowMs = Date.now(), stateFile = undefined) ->
  resolvedGame = if game is 'random' then pickRandomGameKey(random) else game
  meta = ARCADE_GAMES[resolvedGame]
  throw new Error 'Unknown game.' unless meta
  throw new Error 'You cannot challenge yourself.' if challengerId is opponentId
  assertNotJailed challengerId, stateFile, nowMs
  bet = resolveWagerAmount wager, challengerId, stateFile, random

  matches = loadVersusMatches file
  id = "vs-#{resolvedGame}-#{nowMs}-#{Math.random().toString(36).slice(2, 6)}"
  p1Token = "#{Math.random().toString(36).slice(2)}#{Math.random().toString(36).slice(2)}".slice(0, 14)
  p2Token = "#{Math.random().toString(36).slice(2)}#{Math.random().toString(36).slice(2)}".slice(0, 14)
  match =
    id: id
    game: resolvedGame
    gameName: meta.name
    emoji: meta.emoji
    wager: bet
    status: 'playing'
    createdAt: new Date(nowMs).toISOString()
    updatedAt: nowMs
    p1: { userId: challengerId, displayName: challengerName or 'Player 1' }
    p2: { userId: opponentId, displayName: opponentName or 'Player 2' }
    p1Token: p1Token
    p2Token: p2Token
    dmSent: { p1: false, p2: false }
    state: buildInitialState(resolvedGame, random)
    result: null

  matches[id] = match
  saveVersusMatches matches, file
  match

markVersusDmStatus = (matchId, dmSent = {}, file = DEFAULT_VERSUS_FILE) ->
  matches = loadVersusMatches file
  match = matches[matchId]
  return null unless match
  match.dmSent =
    p1: Boolean(dmSent.p1)
    p2: Boolean(dmSent.p2)
  matches[matchId] = match
  saveVersusMatches matches, file
  match

resolveRoleFromToken = (match, token = null, fallbackRole = 'spectator') ->
  tok = String(token ? '').trim()
  return 'p1' if tok and match.p1Token and tok is match.p1Token
  return 'p2' if tok and match.p2Token and tok is match.p2Token
  return 'p1' if fallbackRole is 'p1' and not match.dmSent?.p1
  return 'p2' if fallbackRole is 'p2' and not match.dmSent?.p2
  'spectator'

settleVersusMatch = (match, winnerRole, summary, stateFile = undefined, nowMs = Date.now()) ->
  return match.result if match.status is 'done'
  bet = match.wager
  state = loadSocialCreditState stateFile

  ensureEntry = (u) ->
    entry = state.scores[u.userId] ? { userId: u.userId, displayName: u.displayName, score: 0 }
    entry.displayName = u.displayName if u.displayName
    state.scores[u.userId] = entry
    entry

  e1 = ensureEntry match.p1
  e2 = ensureEntry match.p2

  if winnerRole is 'tie'
    match.status = 'done'
    match.result =
      winnerRole: 'tie'
      winnerId: null
      winnerName: null
      loserId: null
      loserName: null
      wager: bet
      p1Score: e1.score
      p2Score: e2.score
      summary: summary
    return match.result

  winner = if winnerRole is 'p1' then e1 else e2
  loser = if winnerRole is 'p1' then e2 else e1
  winner.score = (Number(winner.score) or 0) + bet
  loser.score = (Number(loser.score) or 0) - bet

  ts = new Date(nowMs).toISOString()
  state.history.unshift
    userId: winner.userId
    displayName: winner.displayName
    kind: "vs_#{match.game}_win"
    delta: bet
    newScore: winner.score
    actorName: "1v1 #{match.gameName} vs #{loser.displayName}"
    timestamp: ts
  state.history.unshift
    userId: loser.userId
    displayName: loser.displayName
    kind: "vs_#{match.game}_loss"
    delta: -bet
    newScore: loser.score
    actorName: "1v1 #{match.gameName} vs #{winner.displayName}"
    timestamp: ts
  state.history = state.history.slice 0, 50
  saveSocialCreditState state, stateFile

  match.status = 'done'
  match.result =
    winnerRole: winnerRole
    winnerId: winner.userId
    winnerName: winner.displayName
    loserId: loser.userId
    loserName: loser.displayName
    wager: bet
    winnerScore: winner.score
    loserScore: loser.score
    summary: summary
  match.result

checkTimeoutsAndAutoSettle = (match, stateFile = undefined, nowMs = Date.now()) ->
  return false if match.status is 'done'
  s = match.state
  changed = false

  if match.game is 'crash' and s.launchAt
    elapsed = Math.max(0, (nowMs - s.launchAt) / 1000)
    currentMult = Math.exp(0.18 * elapsed)
    if currentMult >= s.crashPoint
      s.p1.busted = true unless s.p1.cashedAt
      s.p2.busted = true unless s.p2.cashedAt
      m1 = s.p1.cashedAt ? 0
      m2 = s.p2.cashedAt ? 0
      winner = if m1 > m2 then 'p1' else if m2 > m1 then 'p2' else 'tie'
      p1Txt = if s.p1.cashedAt then "#{s.p1.cashedAt}x" else 'CRASHED'
      p2Txt = if s.p2.cashedAt then "#{s.p2.cashedAt}x" else 'CRASHED'
      settleVersusMatch match, winner, "Rocket crashed @ #{s.crashPoint}x! #{match.p1.displayName} (#{p1Txt}) vs #{match.p2.displayName} (#{p2Txt})", stateFile, nowMs
      changed = true

  else if match.game is 'wordscramble' and s.startedAt
    if nowMs - s.startedAt >= 20000
      settleVersusMatch match, 'tie', "Time's up! Word was #{s.word}. Neither player solved it!", stateFile, nowMs
      changed = true

  else if match.game is 'mathblitz' and s.startedAt
    if nowMs - s.startedAt >= 25000
      s.p1.done = true
      s.p2.done = true
      c1 = s.p1.correct
      c2 = s.p2.correct
      t1 = s.p1.finishMs ? 999999
      t2 = s.p2.finishMs ? 999999
      winner =
        if c1 > c2 then 'p1'
        else if c2 > c1 then 'p2'
        else if t1 < t2 then 'p1'
        else if t2 < t1 then 'p2'
        else 'tie'
      settleVersusMatch match, winner, "#{match.p1.displayName} (#{c1}/3) vs #{match.p2.displayName} (#{c2}/3)", stateFile, nowMs
      changed = true

  changed

getVersusMatchView = (matchId, viewerRole = 'spectator', file = DEFAULT_VERSUS_FILE, stateFile = undefined, nowMs = Date.now(), token = null) ->
  matches = loadVersusMatches file
  match = matches[matchId]
  return null unless match

  effectiveRole = resolveRoleFromToken match, token, viewerRole
  viewerRole = effectiveRole

  if checkTimeoutsAndAutoSettle(match, stateFile, nowMs)
    matches[matchId] = match
    saveVersusMatches matches, file

  s = match.state
  done = match.status is 'done'
  other = if viewerRole is 'p1' then 'p2' else if viewerRole is 'p2' then 'p1' else null

  viewState = JSON.parse JSON.stringify(s)

  # Sanitize hidden opponent info while playing
  unless done
    switch match.game
      when 'poker'
        delete viewState.deck
        for r in ['p1', 'p2']
          if r isnt viewerRole
            viewState[r].hand = viewState[r].hand.map -> { hidden: true }
      when 'blackjack'
        delete viewState.deck
        for r in ['p1', 'p2']
          if r isnt viewerRole
            viewState[r].hand = viewState[r].hand.map -> { hidden: true }
            viewState[r].total = null
      when 'penalty'
        cur = viewState.current
        if cur.shooter isnt viewerRole
          cur.shooterDir = if cur.shooterDir then 'locked' else null
        if cur.keeper isnt viewerRole
          cur.keeperDir = if cur.keeperDir then 'locked' else null
      when 'crash'
        delete viewState.crashPoint
      when 'mines'
        delete viewState.p1.bombs
        delete viewState.p2.bombs
      when 'roulette'
        if viewState.phase is 'betting'
          delete viewState.winningNum
          for r in ['p1', 'p2']
            if r isnt viewerRole and viewState[r].choice
              viewState[r].choice = 'locked'
      when 'higherlower'
        myStep = if viewerRole in ['p1', 'p2'] then viewState[viewerRole].step else 0
        viewState.cards = viewState.cards.map (c, idx) ->
          if idx <= myStep then c else { hidden: true }
      when 'memory'
        # Only reveal targets during the flash window after startedAt
        flashWin = (viewState.flashMs ? 1700) + 250
        if not viewState.startedAt or (nowMs - viewState.startedAt > flashWin)
          delete viewState.targets
      when 'wordscramble'
        delete viewState.word
      when 'mathblitz'
        viewState.questions = viewState.questions.map (q) -> { q: q.q }

  {
    id: match.id
    game: match.game
    gameName: match.gameName
    emoji: match.emoji
    wager: match.wager
    status: match.status
    serverNow: nowMs
    viewerRole: viewerRole
    canClaim:
      p1: not Boolean(match.dmSent?.p1)
      p2: not Boolean(match.dmSent?.p2)
    p1: match.p1
    p2: match.p2
    state: viewState
    result: match.result
  }

submitVersusAction = (matchId, role, payload = {}, file = DEFAULT_VERSUS_FILE, stateFile = undefined, random = Math.random, nowMs = Date.now()) ->
  matches = loadVersusMatches file
  match = matches[matchId]
  throw new Error 'Match not found.' unless match

  effectiveRole = resolveRoleFromToken match, payload?.token, role
  unless effectiveRole in ['p1', 'p2']
    throw new Error 'Spectators cannot make moves! Open your private DM link from Tarkin Gupta.'
  role = effectiveRole

  wasDone = match.status is 'done'
  checkTimeoutsAndAutoSettle match, stateFile, nowMs
  if match.status is 'done'
    matches[matchId] = match
    saveVersusMatches matches, file
    return { settledNow: (not wasDone), match, view: getVersusMatchView(matchId, role, file, stateFile, nowMs) }

  s = match.state
  me = s[role]
  otherRole = if role is 'p1' then 'p2' else 'p1'
  opp = s[otherRole]
  action = String(payload.action ? '')

  switch match.game
    when 'poker'
      if action is 'draw' and not me.drawn
        holds = new Set((payload.holdIndices ? []).map((n) -> Number(n)))
        for i in [0...5]
          unless holds.has(i)
            me.hand[i] = s.deck.shift()
        me.drawn = true
        me.eval = evalPokerHand me.hand
        if s.p1.drawn and s.p2.drawn
          cmp = comparePokerHands s.p1.eval, s.p2.eval
          winner = if cmp > 0 then 'p1' else if cmp < 0 then 'p2' else 'tie'
          settleVersusMatch match, winner, "#{match.p1.displayName} (#{s.p1.eval.name}) vs #{match.p2.displayName} (#{s.p2.eval.name})", stateFile, nowMs

    when 'blackjack'
      unless me.done
        if action is 'hit'
          me.hand.push s.deck.shift()
          me.total = bjTotal me.hand
          if me.total > 21
            me.busted = true
            me.done = true
          else if me.total is 21
            me.done = true
        else if action is 'stand'
          me.done = true
      if s.p1.done and s.p2.done
        v1 = if s.p1.busted then -1 else s.p1.total
        v2 = if s.p2.busted then -1 else s.p2.total
        winner = if v1 > v2 then 'p1' else if v2 > v1 then 'p2' else 'tie'
        t1 = if s.p1.busted then "BUST (#{s.p1.total})" else "#{s.p1.total}"
        t2 = if s.p2.busted then "BUST (#{s.p2.total})" else "#{s.p2.total}"
        settleVersusMatch match, winner, "#{match.p1.displayName} (#{t1}) vs #{match.p2.displayName} (#{t2})", stateFile, nowMs

    when 'penalty'
      dir = String(payload.dir ? '')
      if action is 'pick' and dir in ['left', 'center', 'right']
        cur = s.current
        if cur.shooter is role and not cur.shooterDir
          cur.shooterDir = dir
        else if cur.keeper is role and not cur.keeperDir
          cur.keeperDir = dir
        if cur.shooterDir and cur.keeperDir
          scored = cur.shooterDir isnt cur.keeperDir
          s.scores[cur.shooter] += 1 if scored
          s.history.push
            kick: s.kickIndex + 1
            shooter: cur.shooter
            keeper: cur.keeper
            shooterDir: cur.shooterDir
            keeperDir: cur.keeperDir
            scored: scored
          s.kickIndex += 1
          # Check if match finished (after 6 kicks, or sudden death pairs)
          if s.kickIndex >= s.maxKicks and (s.kickIndex % 2 is 0) and (s.scores.p1 isnt s.scores.p2 or s.kickIndex >= 10)
            winner = if s.scores.p1 > s.scores.p2 then 'p1' else if s.scores.p2 > s.scores.p1 then 'p2' else 'tie'
            settleVersusMatch match, winner, "Penalty Shootout #{s.scores.p1}-#{s.scores.p2} (#{match.p1.displayName} vs #{match.p2.displayName})", stateFile, nowMs
          else
            nextShooter = if s.kickIndex % 2 is 0 then 'p1' else 'p2'
            nextKeeper = if nextShooter is 'p1' then 'p2' else 'p1'
            s.current = { shooter: nextShooter, keeper: nextKeeper, shooterDir: null, keeperDir: null }

    when 'plinko'
      if action is 'drop' and not me.dropped
        pathArr = []
        rightSteps = 0
        for i in [0...8]
          step = if random() < 0.5 then 0 else 1
          pathArr.push step
          rightSteps += step
        me.dropped = true
        me.path = pathArr
        me.bucketIdx = rightSteps
        me.mult = PLINKO_BUCKETS[rightSteps]
        if s.p1.dropped and s.p2.dropped
          winner = if s.p1.mult > s.p2.mult then 'p1' else if s.p2.mult > s.p1.mult then 'p2' else 'tie'
          settleVersusMatch match, winner, "Plinko: #{match.p1.displayName} (#{s.p1.mult}x) vs #{match.p2.displayName} (#{s.p2.mult}x)", stateFile, nowMs

    when 'crash'
      if action is 'ready'
        s.ready[role] = true
        if s.ready.p1 and s.ready.p2 and not s.launchAt
          s.launchAt = nowMs + 1200
      else if action is 'cashout' and s.launchAt and not me.cashedAt and not me.busted
        elapsed = Math.max(0, (nowMs - s.launchAt) / 1000)
        mult = Number(Math.exp(0.18 * elapsed).toFixed(2))
        if mult >= s.crashPoint
          me.busted = true
        else
          me.cashedAt = Math.max(1.01, mult)
        if (s.p1.cashedAt or s.p1.busted) and (s.p2.cashedAt or s.p2.busted)
          m1 = s.p1.cashedAt ? 0
          m2 = s.p2.cashedAt ? 0
          winner = if m1 > m2 then 'p1' else if m2 > m1 then 'p2' else 'tie'
          p1Txt = if s.p1.cashedAt then "#{s.p1.cashedAt}x" else 'CRASHED'
          p2Txt = if s.p2.cashedAt then "#{s.p2.cashedAt}x" else 'CRASHED'
          settleVersusMatch match, winner, "Crash (boom @ #{s.crashPoint}x): #{match.p1.displayName} (#{p1Txt}) vs #{match.p2.displayName} (#{p2Txt})", stateFile, nowMs

    when 'mines'
      unless me.cashedOut or me.busted
        if action is 'reveal'
          idx = Number(payload.index)
          if Number.isInteger(idx) and idx >= 0 and idx < 25 and not me.revealed.includes(idx)
            me.revealed.push idx
            if me.bombs.includes(idx)
              me.busted = true
              me.mult = 0
            else
              me.mult = minesMultiplier me.revealed.length
              if me.revealed.length >= 20
                me.cashedOut = true
        else if action is 'cashout' and me.revealed.length > 0
          me.cashedOut = true
      if (s.p1.cashedOut or s.p1.busted) and (s.p2.cashedOut or s.p2.busted)
        m1 = if s.p1.busted then 0 else s.p1.mult
        m2 = if s.p2.busted then 0 else s.p2.mult
        winner = if m1 > m2 then 'p1' else if m2 > m1 then 'p2' else 'tie'
        t1 = if s.p1.busted then 'BOOM 💣' else "#{m1}x"
        t2 = if s.p2.busted then 'BOOM 💣' else "#{m2}x"
        settleVersusMatch match, winner, "Mines: #{match.p1.displayName} (#{t1}) vs #{match.p2.displayName} (#{t2})", stateFile, nowMs

    when 'roulette'
      choice = String(payload.choice ? '')
      if s.phase is 'betting' and action is 'bet' and choice in ['red', 'black', 'even', 'odd', 'green'] and not me.choice
        me.choice = choice
        if s.p1.choice and s.p2.choice and not s.spun
          num = Math.floor(random() * 37)
          s.winningNum = num
          s.spun = true
          s.phase = 'post_spin'
          isRed = RED_NUMS.has(num)
          s.colorTxt = if num is 0 then 'GREEN' else if isRed then 'RED' else 'BLACK'
          scoreBet = (c) ->
            return 14 if c is 'green' and num is 0
            return 2 if c is 'red' and isRed
            return 2 if c is 'black' and num > 0 and not isRed
            return 2 if c is 'even' and num > 0 and num % 2 is 0
            return 2 if c is 'odd' and num % 2 is 1
            0
          s.p1.mult = scoreBet s.p1.choice
          s.p2.mult = scoreBet s.p2.choice
          s.p1.ride = false
          s.p2.ride = false
          s.pendingWinner = if s.p1.mult > s.p2.mult then 'p1' else if s.p2.mult > s.p1.mult then 'p2' else 'tie'
      else if s.phase is 'post_spin' and action is 'ride'
        me.ride = true
        if s.p1.ride and s.p2.ride
          match.wager = match.wager * 2
          s.round += 1
          s.phase = 'betting'
          s.spun = false
          s.winningNum = null
          s.colorTxt = null
          s.pendingWinner = null
          s.p1 = { choice: null, mult: 0, ride: false }
          s.p2 = { choice: null, mult: 0, ride: false }
      else if s.phase is 'post_spin' and action is 'settle'
        rideNote = if s.round > 1 then " (after #{s.round - 1}x Let It Ride!)" else ''
        settleVersusMatch match, s.pendingWinner, "Wheel hit #{s.winningNum} #{s.colorTxt}! #{match.p1.displayName} (#{s.p1.choice}) vs #{match.p2.displayName} (#{s.p2.choice})#{rideNote}", stateFile, nowMs

    when 'higherlower'
      unless me.done
        if action is 'guess' and payload.dir in ['higher', 'lower']
          curr = s.cards[me.step]
          nxt = s.cards[me.step + 1]
          win = (payload.dir is 'higher' and nxt.v >= curr.v) or (payload.dir is 'lower' and nxt.v <= curr.v)
          me.step += 1
          if win
            me.mult = [1, 1.5, 2.2, 3.5, 5][me.step] ? 5
            me.done = true if me.step >= 4
          else
            me.busted = true
            me.mult = 0
            me.done = true
        else if action is 'cashout' and me.step > 0
          me.done = true
      if s.p1.done and s.p2.done
        m1 = if s.p1.busted then 0 else s.p1.mult
        m2 = if s.p2.busted then 0 else s.p2.mult
        winner = if m1 > m2 then 'p1' else if m2 > m1 then 'p2' else 'tie'
        t1 = if s.p1.busted then 'BUST' else "#{m1}x"
        t2 = if s.p2.busted then 'BUST' else "#{m2}x"
        settleVersusMatch match, winner, "Higher/Lower: #{match.p1.displayName} (#{t1}) vs #{match.p2.displayName} (#{t2})", stateFile, nowMs

    when 'reaction'
      if action is 'ready'
        s.ready[role] = true
        if s.ready.p1 and s.ready.p2 and not s.goAt
          s.goAt = nowMs + s.delayMs
      else if action is 'click' and s.goAt and not me.done
        if nowMs < s.goAt
          me.falseStart = true
          me.done = true
        else
          clientMs = Number(payload.ms)
          serverMs = nowMs - s.goAt
          me.ms = if Number.isFinite(clientMs) and clientMs >= 50 and Math.abs(clientMs - serverMs) < 1500 then Math.round(clientMs) else Math.round(serverMs)
          me.done = true
        if s.p1.done and s.p2.done
          winner =
            if s.p1.falseStart and s.p2.falseStart then 'tie'
            else if s.p1.falseStart then 'p2'
            else if s.p2.falseStart then 'p1'
            else if s.p1.ms < s.p2.ms then 'p1'
            else if s.p2.ms < s.p1.ms then 'p2'
            else 'tie'
          t1 = if s.p1.falseStart then 'FALSE START' else "#{s.p1.ms}ms"
          t2 = if s.p2.falseStart then 'FALSE START' else "#{s.p2.ms}ms"
          settleVersusMatch match, winner, "Reaction Duel: #{match.p1.displayName} (#{t1}) vs #{match.p2.displayName} (#{t2})", stateFile, nowMs

    when 'memory'
      if action is 'ready'
        s.ready[role] = true
        if s.ready.p1 and s.ready.p2 and not s.startedAt
          s.startedAt = nowMs
      else if action is 'pick' and s.startedAt and not me.done
        idx = Number(payload.index)
        maxTiles = s.totalTiles ? 16
        if Number.isInteger(idx) and idx >= 0 and idx < maxTiles and not me.picked.includes(idx)
          me.picked.push idx
          if s.targets.includes(idx)
            me.score += 1
            if me.score >= s.targets.length
              me.done = true
              me.finishMs = nowMs - s.startedAt
          else
            me.wrong = true
            me.done = true
            me.finishMs = nowMs - s.startedAt
        if s.p1.done and s.p2.done
          winner =
            if s.p1.score > s.p2.score then 'p1'
            else if s.p2.score > s.p1.score then 'p2'
            else if (s.p1.finishMs ? 999999) < (s.p2.finishMs ? 999999) then 'p1'
            else if (s.p2.finishMs ? 999999) < (s.p1.finishMs ? 999999) then 'p2'
            else 'tie'
          totalT = s.targets.length
          settleVersusMatch match, winner, "Memory Flash [#{s.difficulty ? 'EASY'}]: #{match.p1.displayName} (#{s.p1.score}/#{totalT}) vs #{match.p2.displayName} (#{s.p2.score}/#{totalT})", stateFile, nowMs

    when 'wordscramble'
      if action is 'ready'
        s.ready[role] = true
        if s.ready.p1 and s.ready.p2 and not s.startedAt
          s.startedAt = nowMs
      else if action is 'guess' and s.startedAt
        guess = String(payload.text ? '').trim().toUpperCase()
        me.attempts += 1
        if guess is s.word
          me.solvedAt = nowMs - s.startedAt
          sec = (me.solvedAt / 1000).toFixed(2)
          settleVersusMatch match, role, "#{match[role].displayName} unscrambled #{s.word} first in #{sec}s!", stateFile, nowMs

    when 'mathblitz'
      if action is 'ready'
        s.ready[role] = true
        if s.ready.p1 and s.ready.p2 and not s.startedAt
          s.startedAt = nowMs
      else if action is 'answer' and s.startedAt and not me.done
        q = s.questions[me.index]
        if q
          me.correct += 1 if Number(payload.value) is q.ans
          me.index += 1
          if me.index >= s.questions.length
            me.done = true
            me.finishMs = nowMs - s.startedAt
        if s.p1.done and s.p2.done
          c1 = s.p1.correct
          c2 = s.p2.correct
          t1 = s.p1.finishMs ? 999999
          t2 = s.p2.finishMs ? 999999
          winner =
            if c1 > c2 then 'p1'
            else if c2 > c1 then 'p2'
            else if t1 < t2 then 'p1'
            else if t2 < t1 then 'p2'
            else 'tie'
          settleVersusMatch match, winner, "Math Blitz: #{match.p1.displayName} (#{c1}/3 in #{(t1/1000).toFixed(1)}s) vs #{match.p2.displayName} (#{c2}/3 in #{(t2/1000).toFixed(1)}s)", stateFile, nowMs

    else
      if match.game in SKILL_2D_GAMES and action is 'score_update' and not me.done
        # Ignore stale updates from a previous round after a Sudden Death Redo
        if payload.round and Number(payload.round) isnt (s.round ? 1)
          return { settledNow: false, match, view: getVersusMatchView(matchId, role, file, stateFile, nowMs, payload?.token) }
        sc = Number(payload.score)
        me.score = if Number.isFinite(sc) then Math.max(0, Math.min(100000, sc)) else me.score
        me.label = String(payload.label ? me.score).slice(0, 40)
        me.done = true if Boolean(payload.done)
        if s.p1.done and s.p2.done
          if s.p1.score is s.p2.score
            # Sudden Death Redo instead of a tie!
            s.lastTieMessage = "Round #{s.round ? 1} tied (#{s.p1.label} vs #{s.p2.label}) — Sudden Death REDO!"
            s.round = (s.round ? 1) + 1
            s.seed = Math.floor(random() * 1_000_000)
            s.p1 = { score: 0, label: '0', done: false }
            s.p2 = { score: 0, label: '0', done: false }
          else
            winner = if s.p1.score > s.p2.score then 'p1' else 'p2'
            rdNote = if (s.round ? 1) > 1 then " (Sudden Death Rd #{s.round})" else ''
            settleVersusMatch match, winner, "#{match.gameName}#{rdNote}: #{match.p1.displayName} (#{s.p1.label}) vs #{match.p2.displayName} (#{s.p2.label})", stateFile, nowMs

  match.updatedAt = nowMs
  matches[matchId] = match
  saveVersusMatches matches, file
  settledNow = (not wasDone) and (match.status is 'done')
  {
    settledNow
    match
    view: getVersusMatchView(matchId, role, file, stateFile, nowMs, payload?.token)
  }

module.exports = {
  PLINKO_BUCKETS
  parseVersusCommand
  createVersusMatch
  markVersusDmStatus
  resolveRoleFromToken
  getVersusMatchView
  submitVersusAction
  evalPokerHand
  comparePokerHands
}
