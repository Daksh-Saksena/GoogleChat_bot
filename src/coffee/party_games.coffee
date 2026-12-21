fs = require 'node:fs'
path = require 'node:path'
{
  CANONICAL_MEMBERS
  assertNotJailed
  loadSocialCreditState
  saveSocialCreditState
  parseWagerToken
  resolveWagerAmount
} = require './social_credit'
{ MEMBER_NAME_TO_USER_ID } = require './chat_formatting'

DEFAULT_PARTY_FILE = path.resolve 'party_sessions.json'
MAX_PARTY = 80
ROLES = ['p1', 'p2', 'p3']
PLINKO_BUCKETS = [5, 2, 1.5, 1, 0.5, 1, 1.5, 2, 5]
UNO_COLORS = ['red', 'blue', 'green', 'yellow']

CANONICAL_BY_ID = Object.fromEntries CANONICAL_MEMBERS.map((m) -> [m.userId, m.displayName])
PING_NAMES = Object.keys(MEMBER_NAME_TO_USER_ID).sort (a, b) -> b.length - a.length
TEXT_MENTION_GLOBAL = new RegExp("@(#{PING_NAMES.map((n) -> n.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')).join('|')})\\b", 'gi')

PARTY_GAMES =
  standoff: { name: '3-Way Mexican Standoff', emoji: '🤠', desc: 'Secretly Shoot a rival or Shield — last cowboy standing wins!' }
  hotpotato: { name: 'Live Bomb Pass', emoji: '💣', desc: 'Pass the ticking bomb before the hidden fuse blows!' }
  uno: { name: '3-Player Chaos Cards', emoji: '🃏', desc: 'Match colors/numbers, drop +2 / Skip / Reverse / Wild — first empty hand wins!' }
  russian: { name: '3-Player Russian Roulette', emoji: '🔫', desc: '6-chamber revolver — Pull Trigger or Spin once; last survivor wins!' }
  auction: { name: 'Secret 3-Way Blind Auction', emoji: '💰', desc: '3 rounds, 100 gold chips — highest unique bid wins Mystery Stars!' }
  liarsdice: { name: '3-Player Liar\'s Dice', emoji: '🎲', desc: '3 secret dice each — Raise the bid or call LIAR! Last alive wins!' }
  heist: { name: '3-Way Vault Heist', emoji: '🤝', desc: '3 rounds: Split, Steal (solo thief takes all, 2+ thieves get 0!), or Guard!' }
  trivia: { name: 'Last Brain Standing Trivia', emoji: '🧠', desc: '5 rapid-fire trivia Qs — accuracy + speed wins!' }
  crash3: { name: '3-Player Shared Rocket Crash', emoji: '🚀', desc: 'All 3 ride the SAME rocket — highest cashout before explosion wins!' }
  plinko3: { name: '3-Way Plinko Royale', emoji: '🔴', desc: '3 live Plinko boards side-by-side — highest bucket wins!' }

PARTY_ALIASES =
  standoff: 'standoff'
  mexican: 'standoff'
  cowboy: 'standoff'
  hotpotato: 'hotpotato'
  potato: 'hotpotato'
  bomb: 'hotpotato'
  uno: 'uno'
  cards: 'uno'
  russian: 'russian'
  revolver: 'russian'
  auction: 'auction'
  bid: 'auction'
  liarsdice: 'liarsdice'
  liar: 'liarsdice'
  dice3: 'liarsdice'
  heist: 'heist'
  vault: 'heist'
  split: 'heist'
  trivia: 'trivia'
  quiz: 'trivia'
  crash3: 'crash3'
  crash: 'crash3'
  plinko3: 'plinko3'
  plinko: 'plinko3'
  random: 'random'
  rand: 'random'
  rng: 'random'

TRIVIA_BANK = [
  { q: 'Which planet has the most moons in our Solar System?', opts: ['Jupiter', 'Saturn', 'Uranus', 'Neptune'], ans: 1 }
  { q: 'What is the chemical symbol for Gold?', opts: ['Gd', 'Go', 'Au', 'Ag'], ans: 2 }
  { q: 'Which language runs natively in every web browser?', opts: ['Python', 'JavaScript', 'C++', 'Rust'], ans: 1 }
  { q: 'What is the largest desert on Earth?', opts: ['Sahara', 'Gobi', 'Antarctica', 'Arabian'], ans: 2 }
  { q: 'How many bits are in a single byte?', opts: ['4', '8', '16', '32'], ans: 1 }
  { q: 'Which country has the most natural lakes?', opts: ['Canada', 'Russia', 'Finland', 'Brazil'], ans: 0 }
  { q: 'What year was the first iPhone released?', opts: ['2005', '2007', '2009', '2010'], ans: 1 }
  { q: 'Which animal has 3 hearts?', opts: ['Blue Whale', 'Octopus', 'Shark', 'Dolphin'], ans: 1 }
  { q: 'What is the square root of 144?', opts: ['11', '12', '13', '14'], ans: 1 }
  { q: 'Which video game sold the most copies of all time?', opts: ['GTA V', 'Tetris', 'Minecraft', 'Wii Sports'], ans: 2 }
  { q: 'What is the capital of Australia?', opts: ['Sydney', 'Melbourne', 'Canberra', 'Perth'], ans: 2 }
  { q: 'Which element has atomic number 1?', opts: ['Helium', 'Hydrogen', 'Oxygen', 'Carbon'], ans: 1 }
]

shuffle = (arr, random = Math.random) ->
  copy = arr.slice()
  i = copy.length - 1
  while i > 0
    j = Math.floor(random() * (i + 1))
    tmp = copy[i]; copy[i] = copy[j]; copy[j] = tmp
    i -= 1
  copy

loadPartyMatches = (file = DEFAULT_PARTY_FILE) ->
  try
    if fs.existsSync file
      parsed = JSON.parse fs.readFileSync(file, 'utf8')
      return parsed if parsed and typeof parsed is 'object'
  catch error
    console.error "Could not load party matches: #{error.message}"
  {}

savePartyMatches = (matches, file = DEFAULT_PARTY_FILE) ->
  try
    keys = Object.keys(matches)
    if keys.length > MAX_PARTY
      for key in keys.slice(0, keys.length - MAX_PARTY)
        delete matches[key]
    fs.writeFileSync file, JSON.stringify(matches, null, 2), 'utf8'
  catch error
    console.error "Could not save party matches: #{error.message}"

extractTwoTaggedTargets = (message, botEmail = '', botName = '') ->
  found = []
  seenIds = new Set()
  add = (userId, displayName) ->
    return if seenIds.has(userId)
    seenIds.add userId
    found.push { userId, displayName }

  for annotation in message?.annotations ? []
    continue unless annotation?.type is 'USER_MENTION'
    user = annotation?.userMention?.user ? {}
    userId = String(user.name ? '').trim()
    displayName = String(user.displayName ? '').trim()
    continue unless userId or displayName
    continue if botEmail and userId.toLowerCase() is "users/#{botEmail.toLowerCase()}"
    continue if botName and displayName.toLowerCase() is botName.toLowerCase()
    continue if /^(sonny|sunny|tarkin)$/i.test displayName
    resolvedId = userId or "name:#{displayName.toLowerCase()}"
    resolvedName = CANONICAL_BY_ID[resolvedId] ? (displayName or resolvedId)
    add resolvedId, resolvedName

  text = String(message?.text ? '')
  for m in text.matchAll(TEXT_MENTION_GLOBAL)
    key = m[1].toLowerCase()
    continue if /^(sonny|sunny|tarkin)$/i.test key
    uid = MEMBER_NAME_TO_USER_ID[key]
    if uid
      add uid, (CANONICAL_BY_ID[uid] ? m[1])

  found.slice(0, 2)

parsePartyCommand = (message, state = {}) ->
  text = String(message?.text ? '').trim()
  return null unless text
  targets = extractTwoTaggedTargets message, state.botEmail ? '', state.botName ? 'Tarkin Gupta'
  return null unless targets.length is 2

  cleaned = text
  for annotation in message?.annotations ? []
    continue unless annotation.type is 'USER_MENTION'
    name = annotation.userMention?.user?.displayName
    if name
      cleaned = cleaned.split("@#{name}").join(' ').split(name).join(' ')
  cleaned = cleaned.replace(/^\s*(?:@?sonny|@?sunny|@?tarkin)\b[\s,:-]*/i, '').trim()
  cleaned = cleaned.replace(/@\S+/g, ' ').replace(/\s+/g, ' ').trim()

  m = cleaned.match /^(?:play3|party|3p|play)?\s*([a-z0-9_]+)\s+(\d+|all(?:-?in)?|random|rand|rng)$/i
  return null unless m
  game = PARTY_ALIASES[m[1].toLowerCase()]
  return null unless game
  {
    targets
    game
    wager: parseWagerToken(m[2])
  }

pickRandomPartyGame = (random = Math.random) ->
  keys = Object.keys(PARTY_GAMES)
  keys[Math.floor(random() * keys.length)]

newUnoDeck = (random = Math.random) ->
  deck = []
  for c in UNO_COLORS
    for v in ['1', '2', '3', '4', '5', '6', '7', '8', '9', '+2', 'SKIP', 'REV']
      deck.push { color: c, val: v }
  for i in [0...4]
    deck.push { color: 'wild', val: 'WILD' }
  shuffle deck, random

rollDice3 = (random = Math.random) ->
  [1, 2, 3].map -> Math.floor(random() * 6) + 1

buildPartyState = (game, random = Math.random) ->
  switch game
    when 'standoff'
      {
        round: 1
        alive: { p1: true, p2: true, p3: true }
        lastShielded: { p1: false, p2: false, p3: false }
        picks: { p1: null, p2: null, p3: null }
        history: []
      }
    when 'hotpotato'
      {
        ready: { p1: false, p2: false, p3: false }
        round: 1
        alive: { p1: true, p2: true, p3: true }
        holder: ROLES[Math.floor(random() * 3)]
        explodeAt: null
        passCount: 0
        history: []
      }
    when 'uno'
      deck = newUnoDeck random
      firstIdx = deck.findIndex (c) -> c.color isnt 'wild' and not (c.val in ['+2', 'SKIP', 'REV'])
      top = deck.splice((if firstIdx >= 0 then firstIdx else 0), 1)[0]
      {
        deck: deck.slice(15)
        discard: [top]
        activeColor: top.color
        turn: 0
        dir: 1
        hands:
          p1: deck.slice(0, 5)
          p2: deck.slice(5, 10)
          p3: deck.slice(10, 15)
        lastMove: 'Game started!'
      }
    when 'russian'
      {
        alive: { p1: true, p2: true, p3: true }
        turn: 0
        chamber: 0
        bullet: Math.floor(random() * 6)
        spunUsed: { p1: false, p2: false, p3: false }
        history: []
      }
    when 'auction'
      {
        round: 1
        prizes: [1, 2, 3]
        chips: { p1: 100, p2: 100, p3: 100 }
        stars: { p1: 0, p2: 0, p3: 0 }
        bids: { p1: null, p2: null, p3: null }
        history: []
      }
    when 'liarsdice'
      {
        lives: { p1: 2, p2: 2, p3: 2 }
        dice: { p1: rollDice3(random), p2: rollDice3(random), p3: rollDice3(random) }
        turn: 0
        currentBid: null
        lastReveal: null
      }
    when 'heist'
      {
        round: 1
        gold: { p1: 0, p2: 0, p3: 0 }
        picks: { p1: null, p2: null, p3: null }
        history: []
      }
    when 'trivia'
      qs = shuffle(TRIVIA_BANK, random).slice(0, 5)
      {
        index: 0
        questions: qs
        qStartedAt: null
        scores: { p1: 0, p2: 0, p3: 0 }
        answers: { p1: null, p2: null, p3: null }
        history: []
      }
    when 'crash3'
      r = Math.max(0.01, random())
      crashPoint = Math.min(10, Math.max(1.15, Number((0.97 / r).toFixed(2))))
      {
        ready: { p1: false, p2: false, p3: false }
        launchAt: null
        crashPoint: crashPoint
        p1: { cashedAt: null, busted: false }
        p2: { cashedAt: null, busted: false }
        p3: { cashedAt: null, busted: false }
      }
    when 'plinko3'
      {
        round: 1
        lastTieMessage: null
        p1: { dropped: false, path: null, bucketIdx: null, mult: null }
        p2: { dropped: false, path: null, bucketIdx: null, mult: null }
        p3: { dropped: false, path: null, bucketIdx: null, mult: null }
      }
    else
      throw new Error "Unsupported 3-player game: #{game}"

createPartyMatch = ({ p1, p2, p3, game, wager }, file = DEFAULT_PARTY_FILE, random = Math.random, nowMs = Date.now(), stateFile = undefined) ->
  resolvedGame = if game is 'random' then pickRandomPartyGame(random) else game
  meta = PARTY_GAMES[resolvedGame]
  throw new Error 'Unknown 3-player game.' unless meta
  ids = new Set([p1.userId, p2.userId, p3.userId])
  throw new Error 'Need 3 different players for a 3-player game!' if ids.size < 3
  assertNotJailed p1.userId, stateFile, nowMs
  bet = resolveWagerAmount wager, p1.userId, stateFile, random

  matches = loadPartyMatches file
  id = "p3-#{resolvedGame}-#{nowMs}-#{Math.random().toString(36).slice(2, 6)}"
  mkTok = -> "#{Math.random().toString(36).slice(2)}#{Math.random().toString(36).slice(2)}".slice(0, 14)
  match =
    id: id
    game: resolvedGame
    gameName: meta.name
    emoji: meta.emoji
    wager: bet
    status: 'playing'
    createdAt: new Date(nowMs).toISOString()
    updatedAt: nowMs
    p1: { userId: p1.userId, displayName: p1.displayName or 'Player 1' }
    p2: { userId: p2.userId, displayName: p2.displayName or 'Player 2' }
    p3: { userId: p3.userId, displayName: p3.displayName or 'Player 3' }
    tokens: { p1: mkTok(), p2: mkTok(), p3: mkTok() }
    dmSent: { p1: false, p2: false, p3: false }
    state: buildPartyState(resolvedGame, random)
    result: null

  matches[id] = match
  savePartyMatches matches, file
  match

markPartyDmStatus = (matchId, dmSent = {}, file = DEFAULT_PARTY_FILE) ->
  matches = loadPartyMatches file
  match = matches[matchId]
  return null unless match
  match.dmSent = { p1: Boolean(dmSent.p1), p2: Boolean(dmSent.p2), p3: Boolean(dmSent.p3) }
  matches[matchId] = match
  savePartyMatches matches, file
  match

resolvePartyRole = (match, token = null, fallbackRole = 'spectator') ->
  tok = String(token ? '').trim()
  for r in ROLES
    return r if tok and match.tokens?[r] and tok is match.tokens[r]
  if fallbackRole in ROLES and not match.dmSent?[fallbackRole]
    return fallbackRole
  'spectator'

# Zero-sum 3-player settlement: winnerRoles = ['p1'] (winner gets +2*wager, 2 losers -wager)
# or ['p1', 'p2'] (2 winners split +wager/2 each, 1 loser -wager) or [] (tie, 0 changed)
settlePartyMatch = (match, winnerRoles, summary, stateFile = undefined, nowMs = Date.now()) ->
  return match.result if match.status is 'done'
  bet = match.wager
  state = loadSocialCreditState stateFile

  ensure = (r) ->
    u = match[r]
    entry = state.scores[u.userId] ? { userId: u.userId, displayName: u.displayName, score: 0 }
    entry.displayName = u.displayName if u.displayName
    state.scores[u.userId] = entry
    entry

  entries = { p1: ensure('p1'), p2: ensure('p2'), p3: ensure('p3') }
  ts = new Date(nowMs).toISOString()

  if winnerRoles.length is 0 or winnerRoles.length is 3
    match.status = 'done'
    match.result = { winnerRoles: [], winnerNames: [], wager: bet, payout: 0, summary }
    return match.result

  loserRoles = ROLES.filter (r) -> not (r in winnerRoles)
  totalPotFromLosers = bet * loserRoles.length
  winEach = Math.round(totalPotFromLosers / winnerRoles.length)

  for r in winnerRoles
    entries[r].score = (Number(entries[r].score) or 0) + winEach
    state.history.unshift
      userId: entries[r].userId
      displayName: entries[r].displayName
      kind: "p3_#{match.game}_win"
      delta: winEach
      newScore: entries[r].score
      actorName: "3P #{match.gameName}"
      timestamp: ts

  for r in loserRoles
    entries[r].score = (Number(entries[r].score) or 0) - bet
    state.history.unshift
      userId: entries[r].userId
      displayName: entries[r].displayName
      kind: "p3_#{match.game}_loss"
      delta: -bet
      newScore: entries[r].score
      actorName: "3P #{match.gameName}"
      timestamp: ts

  state.history = state.history.slice 0, 50
  saveSocialCreditState state, stateFile

  match.status = 'done'
  match.result =
    winnerRoles: winnerRoles
    winnerIds: winnerRoles.map (r) -> match[r].userId
    winnerNames: winnerRoles.map (r) -> match[r].displayName
    wager: bet
    payout: winEach
    summary: summary
  match.result

topScorers = (scoreMap) ->
  vals = ROLES.map (r) -> { r, v: Number(scoreMap[r]) or 0 }
  maxV = Math.max(vals[0].v, vals[1].v, vals[2].v)
  vals.filter((x) -> x.v is maxV).map((x) -> x.r)

nextAliveTurn = (aliveMap, currentIdx, dir = 1) ->
  idx = currentIdx
  for i in [0...3]
    idx = (idx + dir + 3) % 3
    return idx if aliveMap[ROLES[idx]]
  currentIdx

checkPartyTimeouts = (match, stateFile = undefined, random = Math.random, nowMs = Date.now()) ->
  return false if match.status is 'done'
  s = match.state
  changed = false

  if match.game is 'hotpotato' and s.explodeAt and nowMs >= s.explodeAt
    boomRole = s.holder
    s.alive[boomRole] = false
    s.history.push "Round #{s.round}: 💥 BOOM! #{match[boomRole].displayName} got blown up after #{s.passCount} passes!"
    survivors = ROLES.filter (r) -> s.alive[r]
    if survivors.length <= 1
      settlePartyMatch match, survivors, "💣 #{match[survivors[0]].displayName} survived Live Bomb Pass!", stateFile, nowMs
    else
      s.round += 1
      s.holder = survivors[Math.floor(random() * survivors.length)]
      s.explodeAt = nowMs + 7000 + Math.floor(random() * 9000)
      s.passCount = 0
    changed = true

  else if match.game is 'crash3' and s.launchAt
    elapsed = Math.max(0, (nowMs - s.launchAt) / 1000)
    if Math.exp(0.18 * elapsed) >= s.crashPoint
      for r in ROLES
        s[r].busted = true unless s[r].cashedAt
      scores = { p1: (s.p1.cashedAt ? 0), p2: (s.p2.cashedAt ? 0), p3: (s.p3.cashedAt ? 0) }
      winners = if Math.max(scores.p1, scores.p2, scores.p3) > 0 then topScorers(scores) else []
      desc = ROLES.map((r) -> "#{match[r].displayName} (#{if s[r].cashedAt then s[r].cashedAt + 'x' else 'BOOM'})").join(' vs ')
      settlePartyMatch match, winners, "🚀 Crashed @ #{s.crashPoint}x! #{desc}", stateFile, nowMs
      changed = true

  changed

getPartyMatchView = (matchId, viewerRole = 'spectator', file = DEFAULT_PARTY_FILE, stateFile = undefined, nowMs = Date.now(), token = null) ->
  matches = loadPartyMatches file
  match = matches[matchId]
  return null unless match

  if checkPartyTimeouts(match, stateFile, Math.random, nowMs)
    matches[matchId] = match
    savePartyMatches matches, file

  role = resolvePartyRole match, token, viewerRole
  done = match.status is 'done'
  viewState = JSON.parse JSON.stringify(match.state)

  unless done
    switch match.game
      when 'standoff'
        for r in ROLES
          if r isnt role and viewState.picks[r]
            viewState.picks[r] = 'locked'
      when 'hotpotato'
        delete viewState.explodeAt
      when 'uno'
        delete viewState.deck
        for r in ROLES
          if r isnt role
            viewState.hands[r] = viewState.hands[r].map -> { hidden: true }
      when 'russian'
        delete viewState.bullet
      when 'auction'
        for r in ROLES
          if r isnt role and viewState.bids[r] isnt null
            viewState.bids[r] = 'locked'
      when 'liarsdice'
        for r in ROLES
          if r isnt role
            viewState.dice[r] = viewState.dice[r].map -> 0
      when 'heist'
        for r in ROLES
          if r isnt role and viewState.picks[r]
            viewState.picks[r] = 'locked'
      when 'trivia'
        viewState.questions = viewState.questions.map (q) -> { q: q.q, opts: q.opts }
        for r in ROLES
          if r isnt role and viewState.answers[r] isnt null
            viewState.answers[r] = 'locked'
      when 'crash3'
        delete viewState.crashPoint

  {
    id: match.id
    game: match.game
    gameName: match.gameName
    emoji: match.emoji
    wager: match.wager
    status: match.status
    serverNow: nowMs
    viewerRole: role
    canClaim:
      p1: not Boolean(match.dmSent?.p1)
      p2: not Boolean(match.dmSent?.p2)
      p3: not Boolean(match.dmSent?.p3)
    p1: match.p1
    p2: match.p2
    p3: match.p3
    state: viewState
    result: match.result
  }

submitPartyAction = (matchId, rawRole, payload = {}, file = DEFAULT_PARTY_FILE, stateFile = undefined, random = Math.random, nowMs = Date.now()) ->
  matches = loadPartyMatches file
  match = matches[matchId]
  throw new Error '3-player match not found.' unless match

  role = resolvePartyRole match, payload?.token, rawRole
  unless role in ROLES
    throw new Error 'Spectators cannot make moves! Open your private DM link from Tarkin Gupta.'

  wasDone = match.status is 'done'
  checkPartyTimeouts match, stateFile, random, nowMs
  if match.status is 'done'
    matches[matchId] = match
    savePartyMatches matches, file
    return { settledNow: (not wasDone), match, view: getPartyMatchView(matchId, role, file, stateFile, nowMs, payload?.token) }

  s = match.state
  action = String(payload.action ? '')

  switch match.game
    when 'standoff'
      if action is 'pick' and s.alive[role] and not s.picks[role]
        choice = String(payload.choice ? '')
        validTargets = ROLES.filter (r) -> r isnt role and s.alive[r]
        if choice is 'shield'
          throw new Error 'Cannot shield two rounds in a row!' if s.lastShielded[role]
          s.picks[role] = 'shield'
        else if choice in validTargets
          s.picks[role] = choice
        aliveList = ROLES.filter (r) -> s.alive[r]
        if aliveList.every((r) -> Boolean(s.picks[r]))
          shotSet = new Set()
          logParts = []
          for r in aliveList
            c = s.picks[r]
            if c is 'shield'
              logParts.push "#{match[r].displayName} 🛡️"
            else
              logParts.push "#{match[r].displayName} 🔫 #{match[c].displayName}"
              shotSet.add c if s.picks[c] isnt 'shield'
          for r in aliveList
            s.lastShielded[r] = (s.picks[r] is 'shield')
            s.alive[r] = false if shotSet.has(r)
          s.history.push "Rd #{s.round}: #{logParts.join(' | ')}"
          survivors = ROLES.filter (r) -> s.alive[r]
          if survivors.length is 1
            settlePartyMatch match, survivors, "🤠 #{match[survivors[0]].displayName} won the Mexican Standoff!", stateFile, nowMs
          else if survivors.length is 0
            # Everyone eliminated same round -> revive those who were alive that round for sudden death!
            for r in aliveList then s.alive[r] = true; s.lastShielded[r] = false
            s.history.push "Everyone got shot! Sudden Death Redo!"
            s.round += 1
            s.picks = { p1: null, p2: null, p3: null }
          else
            s.round += 1
            s.picks = { p1: null, p2: null, p3: null }

    when 'hotpotato'
      if action is 'ready'
        s.ready[role] = true
        if s.ready.p1 and s.ready.p2 and s.ready.p3 and not s.explodeAt
          s.explodeAt = nowMs + 8000 + Math.floor(random() * 10000)
      else if action is 'pass' and s.explodeAt and s.holder is role and s.alive[role]
        to = String(payload.to ? '')
        if to in ROLES and to isnt role and s.alive[to]
          s.holder = to
          s.passCount += 1

    when 'uno'
      if ROLES[s.turn] is role
        hand = s.hands[role]
        top = s.discard[s.discard.length - 1]
        if action is 'draw'
          s.deck = newUnoDeck(random) if s.deck.length is 0
          hand.push s.deck.shift()
          s.lastMove = "#{match[role].displayName} drew a card."
          s.turn = (s.turn + s.dir + 3) % 3
        else if action is 'play'
          idx = Number(payload.index)
          card = hand[idx]
          if card and (card.color is 'wild' or card.color is s.activeColor or card.val is top.val)
            hand.splice idx, 1
            s.discard.push card
            s.activeColor = if card.color is 'wild' then (if payload.color in UNO_COLORS then payload.color else 'red') else card.color
            s.lastMove = "#{match[role].displayName} played #{card.color.toUpperCase()} #{card.val}!"
            if hand.length is 0
              settlePartyMatch match, [role], "🃏 #{match[role].displayName} emptied their hand in Chaos Cards!", stateFile, nowMs
            else
              if card.val is 'REV'
                s.dir *= -1
                s.turn = (s.turn + s.dir + 3) % 3
              else if card.val is 'SKIP'
                s.turn = (s.turn + s.dir * 2 + 6) % 3
              else if card.val is '+2'
                victimRole = ROLES[(s.turn + s.dir + 3) % 3]
                for i in [0...2]
                  s.deck = newUnoDeck(random) if s.deck.length is 0
                  s.hands[victimRole].push s.deck.shift()
                s.lastMove += " (#{match[victimRole].displayName} drew +2!)"
                s.turn = (s.turn + s.dir * 2 + 6) % 3
              else
                s.turn = (s.turn + s.dir + 3) % 3

    when 'russian'
      if ROLES[s.turn] is role and s.alive[role] and action in ['pull', 'spin']
        if action is 'spin'
          throw new Error 'You already used your 1 spin!' if s.spunUsed[role]
          s.spunUsed[role] = true
          s.chamber = Math.floor(random() * 6)
        if s.chamber is s.bullet
          s.alive[role] = false
          s.history.push "💥 BANG! #{match[role].displayName} was eliminated!"
          survivors = ROLES.filter (r) -> s.alive[r]
          if survivors.length is 1
            settlePartyMatch match, survivors, "🔫 #{match[survivors[0]].displayName} survived Russian Roulette!", stateFile, nowMs
          else
            s.chamber = 0
            s.bullet = Math.floor(random() * 6)
            s.turn = nextAliveTurn s.alive, s.turn, 1
        else
          s.history.push "😮‍💨 *click* — #{match[role].displayName} survived!"
          s.chamber = (s.chamber + 1) % 6
          s.turn = nextAliveTurn s.alive, s.turn, 1

    when 'auction'
      if action is 'bid' and s.bids[role] is null
        amt = Math.max(0, Math.min(s.chips[role], Math.floor(Number(payload.amount) or 0)))
        s.bids[role] = amt
        if s.bids.p1 isnt null and s.bids.p2 isnt null and s.bids.p3 isnt null
          prize = s.prizes[s.round - 1] ? 1
          for r in ROLES then s.chips[r] -= s.bids[r]
          maxBid = Math.max(s.bids.p1, s.bids.p2, s.bids.p3)
          topBidders = ROLES.filter (r) -> s.bids[r] is maxBid
          if topBidders.length is 1 and maxBid > 0
            w = topBidders[0]
            s.stars[w] += prize
            s.history.push "Rd #{s.round} (#{prize}⭐): #{match[w].displayName} won with #{maxBid}g! (#{ROLES.map((r) -> "#{match[r].displayName}:#{s.bids[r]}").join(', ')})"
          else
            s.history.push "Rd #{s.round} (#{prize}⭐): TIE at #{maxBid}g — nobody won the stars!"
          if s.round >= 3
            winners = topScorers s.stars
            settlePartyMatch match, winners, "💰 Auction: #{ROLES.map((r) -> "#{match[r].displayName} (#{s.stars[r]}⭐)").join(' vs ')}", stateFile, nowMs
          else
            s.round += 1
            s.bids = { p1: null, p2: null, p3: null }

    when 'liarsdice'
      if ROLES[s.turn] is role and s.lives[role] > 0
        if action is 'bid'
          qty = Math.floor(Number(payload.qty) or 1)
          face = Math.floor(Number(payload.face) or 1)
          throw new Error 'Invalid dice bid.' unless qty >= 1 and qty <= 9 and face >= 1 and face <= 6
          if s.currentBid
            higher = (qty > s.currentBid.qty) or (qty is s.currentBid.qty and face > s.currentBid.face)
            throw new Error 'Bid must be higher than current bid!' unless higher
          s.currentBid = { by: role, qty, face }
          aliveMap = { p1: s.lives.p1 > 0, p2: s.lives.p2 > 0, p3: s.lives.p3 > 0 }
          s.turn = nextAliveTurn aliveMap, s.turn, 1
        else if action is 'liar' and s.currentBid
          allDice = []
          for r in ROLES
            allDice = allDice.concat(s.dice[r]) if s.lives[r] > 0
          actualCount = allDice.filter((d) -> d is s.currentBid.face).length
          loser = if actualCount >= s.currentBid.qty then role else s.currentBid.by
          s.lives[loser] -= 1
          s.lastReveal = "Bid: #{s.currentBid.qty}×#{s.currentBid.face}s • Actual: #{actualCount} → #{match[loser].displayName} lost a life! (Dice: #{ROLES.map((r) -> "#{match[r].displayName}:[#{s.dice[r].join(',')}]").join(' ')})"
          aliveRoles = ROLES.filter (r) -> s.lives[r] > 0
          if aliveRoles.length is 1
            settlePartyMatch match, aliveRoles, "🎲 #{match[aliveRoles[0]].displayName} won Liar's Dice!", stateFile, nowMs
          else
            s.currentBid = null
            for r in ROLES
              s.dice[r] = if s.lives[r] > 0 then rollDice3(random) else []
            aliveMap = { p1: s.lives.p1 > 0, p2: s.lives.p2 > 0, p3: s.lives.p3 > 0 }
            s.turn = nextAliveTurn aliveMap, s.turn, 1

    when 'heist'
      choice = String(payload.choice ? '')
      if action is 'pick' and choice in ['split', 'steal', 'guard'] and not s.picks[role]
        s.picks[role] = choice
        if s.picks.p1 and s.picks.p2 and s.picks.p3
          stealers = ROLES.filter (r) -> s.picks[r] is 'steal'
          splitters = ROLES.filter (r) -> s.picks[r] is 'split'
          guarders = ROLES.filter (r) -> s.picks[r] is 'guard'
          for r in guarders then s.gold[r] += 3
          if stealers.length is 1
            s.gold[stealers[0]] += 12
          else if stealers.length is 0 and splitters.length > 0
            share = Math.floor(12 / splitters.length)
            for r in splitters then s.gold[r] += share
          s.history.push "Rd #{s.round}: #{ROLES.map((r) -> "#{match[r].displayName}=#{s.picks[r].toUpperCase()}").join(' | ')}"
          if s.round >= 3
            winners = topScorers s.gold
            settlePartyMatch match, winners, "🤝 Vault Heist: #{ROLES.map((r) -> "#{match[r].displayName} (#{s.gold[r]} bars)").join(' vs ')}", stateFile, nowMs
          else
            s.round += 1
            s.picks = { p1: null, p2: null, p3: null }

    when 'trivia'
      if action is 'answer' and s.answers[role] is null
        optIdx = Number(payload.option)
        s.qStartedAt = nowMs unless s.qStartedAt
        s.answers[role] = { opt: optIdx, at: nowMs }
        if s.answers.p1 and s.answers.p2 and s.answers.p3
          q = s.questions[s.index]
          for r in ROLES
            if s.answers[r].opt is q.ans
              speedBonus = Math.max(1, 5 - Math.floor((s.answers[r].at - s.qStartedAt) / 2500))
              s.scores[r] += 10 + speedBonus
          s.history.push "Q#{s.index + 1}: Ans = #{q.opts[q.ans]}"
          if s.index + 1 >= s.questions.length
            winners = topScorers s.scores
            settlePartyMatch match, winners, "🧠 Trivia: #{ROLES.map((r) -> "#{match[r].displayName} (#{s.scores[r]} pts)").join(' vs ')}", stateFile, nowMs
          else
            s.index += 1
            s.qStartedAt = nowMs
            s.answers = { p1: null, p2: null, p3: null }

    when 'crash3'
      if action is 'ready'
        s.ready[role] = true
        if s.ready.p1 and s.ready.p2 and s.ready.p3 and not s.launchAt
          s.launchAt = nowMs + 1200
      else if action is 'cashout' and s.launchAt and not s[role].cashedAt and not s[role].busted
        elapsed = Math.max(0, (nowMs - s.launchAt) / 1000)
        mult = Number(Math.exp(0.18 * elapsed).toFixed(2))
        if mult >= s.crashPoint
          s[role].busted = true
        else
          s[role].cashedAt = Math.max(1.01, mult)
        if ROLES.every((r) -> s[r].cashedAt or s[r].busted)
          scores = { p1: (s.p1.cashedAt ? 0), p2: (s.p2.cashedAt ? 0), p3: (s.p3.cashedAt ? 0) }
          winners = if Math.max(scores.p1, scores.p2, scores.p3) > 0 then topScorers(scores) else []
          desc = ROLES.map((r) -> "#{match[r].displayName} (#{if s[r].cashedAt then s[r].cashedAt + 'x' else 'BOOM'})").join(' vs ')
          settlePartyMatch match, winners, "🚀 Crash @ #{s.crashPoint}x: #{desc}", stateFile, nowMs

    when 'plinko3'
      if action is 'drop' and not s[role].dropped
        pathArr = []
        rightSteps = 0
        for i in [0...8]
          step = if random() < 0.5 then 0 else 1
          pathArr.push step
          rightSteps += step
        s[role] = { dropped: true, path: pathArr, bucketIdx: rightSteps, mult: PLINKO_BUCKETS[rightSteps] }
        if s.p1.dropped and s.p2.dropped and s.p3.dropped
          scores = { p1: s.p1.mult, p2: s.p2.mult, p3: s.p3.mult }
          winners = topScorers scores
          if winners.length is 3
            s.lastTieMessage = "3-way tie at #{s.p1.mult}x — Sudden Death REDO!"
            s.round += 1
            s.p1 = { dropped: false, path: null, bucketIdx: null, mult: null }
            s.p2 = { dropped: false, path: null, bucketIdx: null, mult: null }
            s.p3 = { dropped: false, path: null, bucketIdx: null, mult: null }
          else
            settlePartyMatch match, winners, "🔴 Plinko Royale: #{ROLES.map((r) -> "#{match[r].displayName} (#{s[r].mult}x)").join(' vs ')}", stateFile, nowMs

  match.updatedAt = nowMs
  matches[matchId] = match
  savePartyMatches matches, file
  {
    settledNow: (not wasDone) and (match.status is 'done')
    match
    view: getPartyMatchView(matchId, role, file, stateFile, nowMs, payload?.token)
  }

module.exports = {
  PARTY_GAMES
  PARTY_ALIASES
  PLINKO_BUCKETS
  parsePartyCommand
  createPartyMatch
  markPartyDmStatus
  getPartyMatchView
  submitPartyAction
}
