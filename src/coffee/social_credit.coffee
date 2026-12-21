fs = require 'node:fs'
path = require 'node:path'
{ MEMBER_NAME_TO_USER_ID } = require './chat_formatting'

DEFAULT_STATE_FILE = path.resolve 'social_credit.json'
MAX_HISTORY_ITEMS = 50

CANONICAL_MEMBERS = [
  { userId: 'users/106475513799107614379', displayName: 'Eshant Sonhar' }
  { userId: 'users/117783847086614296267', displayName: 'Arpith Rajeev' }
  { userId: 'users/108674968642475738151', displayName: 'Daksh Saksena' }
  { userId: 'users/111710115907275336708', displayName: 'Flying Geek' }
  { userId: 'users/108231325290639098422', displayName: 'Aarush Rajesh' }
  { userId: 'users/102867590603828823534', displayName: 'Advaith Sanoop' }
  { userId: 'users/113292712703934446865', displayName: 'Soham Majumder' }
  { userId: 'users/110441734986992103236', displayName: 'Pratyush Brahmachari' }
  { userId: 'users/106960177633224314596', displayName: 'Shally Gupta' }
  { userId: 'users/118397439127186570510', displayName: 'Ayush Mehrotra' }
]

CANONICAL_BY_ID = Object.fromEntries CANONICAL_MEMBERS.map((m) -> [m.userId, m.displayName])
PING_NAMES = Object.keys(MEMBER_NAME_TO_USER_ID).sort (a, b) -> b.length - a.length
TEXT_MENTION_PATTERN = new RegExp("@(#{PING_NAMES.map((n) -> n.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')).join('|')})\\b", 'i')

buildInitialState = ->
  scores = {}
  for member in CANONICAL_MEMBERS
    scores[member.userId] =
      userId: member.userId
      displayName: member.displayName
      score: 0
  { scores, history: [], challenges: [], stockBets: [] }

loadSocialCreditState = (stateFile = DEFAULT_STATE_FILE) ->
  base = buildInitialState()
  try
    if fs.existsSync stateFile
      parsed = JSON.parse fs.readFileSync(stateFile, 'utf8')
      if parsed and typeof parsed is 'object'
        for own userId, entry of (parsed.scores ? {})
          continue unless entry and typeof entry is 'object'
          base.scores[userId] =
            userId: userId
            displayName: entry.displayName ? CANONICAL_BY_ID[userId] ? 'Unknown'
            score: Number(entry.score ? 0) or 0
            stealFailStreak: Number(entry.stealFailStreak ? 0) or 0
            jailedUntil: if entry.jailedUntil and Number.isFinite(Number(entry.jailedUntil)) then Number(entry.jailedUntil) else null
        base.history = if Array.isArray(parsed.history) then parsed.history.slice(0, MAX_HISTORY_ITEMS) else []
        base.challenges = if Array.isArray(parsed.challenges) then parsed.challenges.slice(0, 20) else []
        base.stockBets = if Array.isArray(parsed.stockBets) then parsed.stockBets.slice(0, 20) else []
  catch error
    console.error "Could not load social credit state: #{error.message}"
  base

saveSocialCreditState = (state, stateFile = DEFAULT_STATE_FILE) ->
  try
    fs.writeFileSync stateFile, JSON.stringify(state, null, 2), 'utf8'
  catch error
    console.error "Could not save social credit state: #{error.message}"

extractTaggedTarget = (message, botEmail = '', botName = '') ->
  annotations = if Array.isArray(message?.annotations) then message.annotations else []
  for annotation in annotations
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
    return { userId: resolvedId, displayName: resolvedName }

  text = String(message?.text ? '')
  match = text.match TEXT_MENTION_PATTERN
  if match
    key = match[1].toLowerCase()
    return null if /^(sonny|sunny|tarkin)$/i.test key
    userId = MEMBER_NAME_TO_USER_ID[key]
    if userId
      return { userId, displayName: CANONICAL_BY_ID[userId] ? match[1] }

  null

parseSocialCreditCommand = (message, state = {}) ->
  text = String(message?.text ? '')
  kindMatch = text.match /\bis\s+a\s+(really\s+bad|bad|good)\s+boy\b/i
  return null unless kindMatch

  target = extractTaggedTarget message, state.botEmail, state.botName
  return null unless target

  rawKind = kindMatch[1].toLowerCase().replace(/\s+/g, '_')
  {
    kind: rawKind
    target
  }

parseGambleCommand = (message) ->
  text = String(message?.text ? '')
  match = text.match /\bgamble\s+(all|\d+)\b/i
  return null unless match
  { amount: match[1].toLowerCase() }

parseSocialCreditStealCommand = (message, state = {}) ->
  return null unless /\bsteal\b/i.test(String(message?.text ? ''))
  target = extractTaggedTarget message, state.botEmail, state.botName
  return null unless target
  { target }

parseWhoHateCommand = (message) ->
  text = String(message?.text ? '')
  /\bwho\s+(?:do\s+you|does\s+sonny)\s+hate\b/i.test text

getIstDateKey = (date = new Date()) ->
  istMs = date.getTime() + (5.5 * 60 * 60 * 1000)
  new Date(istMs).toISOString().slice 0, 10

getDailyHatedMember = (date = new Date()) ->
  dateKey = getIstDateKey date
  hash = 0
  for i in [0...dateKey.length]
    hash = ((hash * 31) + dateKey.charCodeAt(i)) >>> 0
  chosen = CANONICAL_MEMBERS[hash % CANONICAL_MEMBERS.length]
  {
    userId: chosen.userId
    displayName: chosen.displayName
    dateKey: dateKey
  }

resolveSenderId = (sender = {}) ->
  userId = String(sender.name ? '').trim()
  return userId if userId
  displayName = String(sender.displayName ? '').trim().toLowerCase()
  MEMBER_NAME_TO_USER_ID[displayName] ? null

applySocialCreditChange = (target, kind, actorName = 'Someone', randomFn = Math.random, stateFile = DEFAULT_STATE_FILE) ->
  state = loadSocialCreditState stateFile

  existing = state.scores[target.userId] ? {
    userId: target.userId
    displayName: target.displayName
    score: 0
  }
  existing.displayName = target.displayName if target.displayName

  if kind is 'really_bad'
    delta = -1000
  else
    amount = Math.floor(randomFn() * 101)
    delta = if kind is 'bad' then -amount else amount

  existing.score = (Number(existing.score) or 0) + delta
  state.scores[target.userId] = existing

  event =
    blocked: false
    userId: target.userId
    displayName: existing.displayName
    kind: kind
    delta: delta
    newScore: existing.score
    actorName: actorName
    timestamp: new Date().toISOString()

  state.history.unshift event
  state.history = state.history.slice 0, MAX_HISTORY_ITEMS
  saveSocialCreditState state, stateFile

  event

applySocialCreditGamble = (sender = {}, rawAmount = '50', randomFn = Math.random, stateFile = DEFAULT_STATE_FILE) ->
  displayName = String(sender.displayName ? 'Someone').trim() or 'Someone'
  userId = resolveSenderId(sender) ? "name:#{displayName.toLowerCase()}"
  resolvedName = CANONICAL_BY_ID[userId] ? displayName

  state = loadSocialCreditState stateFile
  existing = state.scores[userId] ? {
    userId: userId
    displayName: resolvedName
    score: 0
  }
  existing.displayName = resolvedName

  currentScore = Number(existing.score) or 0
  bet =
    if String(rawAmount).toLowerCase() is 'all'
      if currentScore > 0 then currentScore else 50
    else
      Number.parseInt rawAmount, 10

  if not Number.isFinite(bet) or bet < 1
    return { invalid: true, message: 'Bet at least 1 social credit (e.g. `gamble 50` or `gamble all`).' }
  bet = Math.min bet, 10000

  roll = randomFn()
  if roll < 0.05
    outcome = 'jackpot'
    delta = bet * 3
  else if roll < 0.50
    outcome = 'win'
    delta = bet
  else
    outcome = 'lose'
    delta = -bet

  existing.score = currentScore + delta
  state.scores[userId] = existing

  event =
    userId: userId
    displayName: existing.displayName
    kind: "gamble_#{outcome}"
    bet: bet
    outcome: outcome
    delta: delta
    newScore: existing.score
    actorName: existing.displayName
    timestamp: new Date().toISOString()

  state.history.unshift event
  state.history = state.history.slice 0, MAX_HISTORY_ITEMS
  saveSocialCreditState state, stateFile

  event

formatGambleReply = (event) ->
  return event.message if event?.invalid
  mention = if event.userId.startsWith('users/') then "<#{event.userId}>" else event.displayName
  if event.outcome is 'jackpot'
    "🎰 JACKPOT! #{mention} bet #{event.bet} and WON +#{event.delta} Social Credit! (Total: #{event.newScore})"
  else if event.outcome is 'win'
    "🎰 #{mention} bet #{event.bet} and WON +#{event.delta} Social Credit! (Total: #{event.newScore})"
  else
    "🎰 #{mention} bet #{event.bet} and LOST #{event.delta} Social Credit! 💀 (Total: #{event.newScore})"

JAIL_DURATION_MS = 5 * 60 * 1000

formatJailRemaining = (remMs) ->
  totalSec = Math.max(1, Math.ceil(remMs / 1000))
  mins = Math.floor(totalSec / 60)
  secs = totalSec % 60
  if mins > 0 then "#{mins}m #{secs}s" else "#{secs}s"

getJailRemainingMs = (userId, stateFile = DEFAULT_STATE_FILE, nowMs = Date.now()) ->
  return 0 unless userId
  state = loadSocialCreditState stateFile
  untilMs = Number(state.scores[userId]?.jailedUntil) or 0
  Math.max(0, untilMs - nowMs)

assertNotJailed = (userId, stateFile = DEFAULT_STATE_FILE, nowMs = Date.now()) ->
  rem = getJailRemainingMs userId, stateFile, nowMs
  if rem > 0
    throw new Error "⛓️ You're in JAIL for getting caught stealing 3 times in a row! Wait #{formatJailRemaining(rem)} before you can do anything."

applySocialCreditSteal = (sender = {}, target, randomFn = Math.random, stateFile = DEFAULT_STATE_FILE, nowMs = Date.now()) ->
  displayName = String(sender.displayName ? 'Someone').trim() or 'Someone'
  userId = resolveSenderId(sender) ? "name:#{displayName.toLowerCase()}"
  actorName = CANONICAL_BY_ID[userId] ? displayName
  remJail = getJailRemainingMs userId, stateFile, nowMs
  if remJail > 0
    return { invalid: true, jailed: true, message: "⛓️ You're in JAIL! Wait #{formatJailRemaining(remJail)} before you can do anything." }
  return { invalid: true, message: 'You cannot steal from yourself.' } if userId is target.userId

  state = loadSocialCreditState stateFile
  actor = state.scores[userId] ? {
    userId: userId
    displayName: actorName
    score: 0
    stealFailStreak: 0
    jailedUntil: null
  }
  victim = state.scores[target.userId] ? {
    userId: target.userId
    displayName: target.displayName
    score: 0
  }
  actor.displayName = actorName
  victim.displayName = target.displayName if target.displayName
  actorScore = Number(actor.score) or 0
  victimScore = Number(victim.score) or 0
  return { invalid: true, message: "#{victim.displayName} has no positive social credit to steal." } unless victimScore > 0

  maxPossibleSteal = Math.floor(victimScore / 2)
  jailed = false
  failStreak = Number(actor.stealFailStreak) or 0
  if randomFn() < 0.5
    percentage = Math.floor(randomFn() * 51)
    amount = Math.floor(victimScore * percentage / 100)
    actor.score = actorScore + amount
    victim.score = victimScore - amount
    actor.stealFailStreak = 0
    failStreak = 0
    kind = 'steal_success'
    delta = amount
    outcome = 'success'
  else
    maxPenalty = Math.floor(maxPossibleSteal / 2)
    percentage = Math.floor(randomFn() * 101)
    amount = Math.floor(maxPenalty * percentage / 100)
    actor.score = actorScore - amount
    failStreak += 1
    if failStreak >= 3
      actor.stealFailStreak = 0
      actor.jailedUntil = nowMs + JAIL_DURATION_MS
      jailed = true
    else
      actor.stealFailStreak = failStreak
    kind = 'steal_caught'
    delta = -amount
    outcome = 'caught'

  state.scores[userId] = actor
  state.scores[target.userId] = victim
  event =
    userId: userId
    displayName: actor.displayName
    targetUserId: target.userId
    targetDisplayName: victim.displayName
    kind: kind
    outcome: outcome
    amount: amount
    delta: delta
    newScore: actor.score
    targetNewScore: victim.score
    actorName: actor.displayName
    failStreak: failStreak
    jailed: jailed
    jailedUntil: actor.jailedUntil ? null
    timestamp: new Date(nowMs).toISOString()

  state.history.unshift event
  state.history = state.history.slice 0, MAX_HISTORY_ITEMS
  saveSocialCreditState state, stateFile
  event

formatSocialCreditStealReply = (event) ->
  return event.message if event?.invalid
  actor = if event.userId.startsWith('users/') then "<#{event.userId}>" else event.displayName
  target = if event.targetUserId.startsWith('users/') then "<#{event.targetUserId}>" else event.targetDisplayName
  if event.outcome is 'success'
    "hehe boi #{actor} stole #{event.amount} from #{target}! (Your total: #{event.newScore}; their total: #{event.targetNewScore})"
  else if event.jailed
    "🚨⛓️ CAUGHT 3 TIMES IN A ROW! #{actor} got busted stealing from #{target} (-#{event.amount} Social Credit • Total: #{event.newScore}) and thrown in JAIL for 5 minutes! You can't do anything until your sentence is up!"
  else
    "🚨 #{actor} was caught stealing from #{target} and publicly shamed! You lost #{event.amount} Social Credit. (Your total: #{event.newScore} • Strike #{event.failStreak}/3)"

formatSocialCreditReply = (event) ->
  mention = if event.userId.startsWith('users/') then "<#{event.userId}>" else event.displayName
  if event.kind is 'really_bad'
    "-1000 Social Credit! 🚨 #{mention} is a REALLY bad boy (Total: #{event.newScore})"
  else if event.kind is 'good'
    "+#{event.delta} Social Credit! ✨ #{mention} is a good boy (Total: #{event.newScore})"
  else
    "#{event.delta} Social Credit! 🚨 #{mention} is a bad boy (Total: #{event.newScore})"

MAX_MINIGAME_WAGER = 50
MINIGAME_COOLDOWN_MS = 3000
SLOT_SYMBOLS = ['🍒', '🍋', '🔔', '💎', '7️⃣']
lastPlayByUser = new Map()

ensureScoreEntry = (state, userId, fallbackName = 'Player') ->
  return null unless userId
  unless state.scores[userId]
    state.scores[userId] =
      userId: userId
      displayName: CANONICAL_BY_ID[userId] ? fallbackName
      score: 0
  state.scores[userId]

playSocialCreditMinigame = ({ userId, displayName, game, choice = 'heads', wager = 10 }, randomFn = Math.random, stateFile = DEFAULT_STATE_FILE, nowMs = Date.now()) ->
  state = loadSocialCreditState stateFile
  entry = ensureScoreEntry state, userId, displayName or 'Player'
  unless entry
    throw new Error 'Select a valid citizen first.'

  assertNotJailed userId, stateFile, nowMs
  bet = resolveWagerAmount wager, userId, stateFile

  lastPlayed = lastPlayByUser.get(userId) ? 0
  if nowMs - lastPlayed < MINIGAME_COOLDOWN_MS
    waitSec = Math.ceil((MINIGAME_COOLDOWN_MS - (nowMs - lastPlayed)) / 1000)
    throw new Error "Slow down! Wait #{waitSec}s before playing again."
  lastPlayByUser.set userId, nowMs

  outcome = 'lose'
  delta = -bet
  detail = ''

  if game is 'coinflip'
    pick = if String(choice).toLowerCase() is 'tails' then 'tails' else 'heads'
    flip = if randomFn() < 0.5 then 'heads' else 'tails'
    if flip is pick
      outcome = 'win'
      delta = bet
      detail = "Coin landed on #{flip.toUpperCase()}! Won +#{delta}"
    else
      detail = "Coin landed on #{flip.toUpperCase()}! Lost #{delta}"
  else if game is 'dice'
    pick = if String(choice).toLowerCase() is 'low' then 'low' else 'high'
    roll = Math.floor(randomFn() * 6) + 1
    isHigh = roll >= 4
    won = (pick is 'high' and isHigh) or (pick is 'low' and not isHigh)
    if won
      outcome = 'win'
      delta = bet
      detail = "Rolled #{roll}! Won +#{delta}"
    else
      detail = "Rolled #{roll}! Lost #{delta}"
  else if game is 'lucky_number'
    pick = Math.min(6, Math.max(1, Number.parseInt(choice, 10) or 1))
    roll = Math.floor(randomFn() * 6) + 1
    if roll is pick
      outcome = 'jackpot'
      delta = bet * 5
      detail = "Picked #{pick}, rolled #{roll}! JACKPOT +#{delta}"
    else
      detail = "Picked #{pick}, rolled #{roll}! Lost #{delta}"
  else if game is 'slots'
    r1 = SLOT_SYMBOLS[Math.floor(randomFn() * SLOT_SYMBOLS.length)]
    r2 = SLOT_SYMBOLS[Math.floor(randomFn() * SLOT_SYMBOLS.length)]
    r3 = SLOT_SYMBOLS[Math.floor(randomFn() * SLOT_SYMBOLS.length)]
    if r1 is r2 and r2 is r3
      outcome = 'jackpot'
      delta = bet * 5
      detail = "[ #{r1} | #{r2} | #{r3} ] JACKPOT! +#{delta}"
    else if r1 is r2 or r2 is r3 or r1 is r3
      outcome = 'win'
      delta = Math.max(1, Math.round(bet * 0.5))
      detail = "[ #{r1} | #{r2} | #{r3} ] Pair! +#{delta}"
    else
      detail = "[ #{r1} | #{r2} | #{r3} ] No match! #{delta}"
  else if game is 'roulette'
    pick = String(choice).toLowerCase()
    pick = 'red' unless pick in ['red', 'black', 'green']
    spin = Math.floor(randomFn() * 37)
    color = if spin is 0 then 'green' else if spin % 2 is 0 then 'black' else 'red'
    if pick is color and color is 'green'
      outcome = 'jackpot'
      delta = bet * 14
      detail = "Ball landed on 0 GREEN! +#{delta}"
    else if pick is color
      outcome = 'win'
      delta = bet
      detail = "Ball landed on #{spin} #{color.toUpperCase()}! Won +#{delta}"
    else
      detail = "Ball landed on #{spin} #{color.toUpperCase()}! Lost #{delta}"
  else if game is 'high_low'
    pick = if String(choice).toLowerCase() is 'lower' then 'lower' else 'higher'
    shown = Math.floor(randomFn() * 13) + 2
    nextCard = Math.floor(randomFn() * 13) + 2
    if nextCard is shown
      outcome = 'push'
      delta = 0
      detail = "Shown #{shown}, drew #{nextCard} — Push (0)"
    else if (pick is 'higher' and nextCard > shown) or (pick is 'lower' and nextCard < shown)
      outcome = 'win'
      delta = bet
      detail = "Shown #{shown}, drew #{nextCard} (#{pick})! Won +#{delta}"
    else
      detail = "Shown #{shown}, drew #{nextCard}! Lost #{delta}"
  else if game is 'rps'
    moves = ['rock', 'paper', 'scissors']
    pick = String(choice).toLowerCase()
    pick = 'rock' unless pick in moves
    botMove = moves[Math.floor(randomFn() * 3)]
    if pick is botMove
      outcome = 'push'
      delta = 0
      detail = "Both picked #{pick}! Tie (0)"
    else if (pick is 'rock' and botMove is 'scissors') or (pick is 'paper' and botMove is 'rock') or (pick is 'scissors' and botMove is 'paper')
      outcome = 'win'
      delta = bet
      detail = "#{pick} beats #{botMove}! Won +#{delta}"
    else
      detail = "#{botMove} beats #{pick}! Lost #{delta}"
  else if game is 'mines'
    pick = Math.min(4, Math.max(1, Number.parseInt(choice, 10) or 1))
    bomb = Math.floor(randomFn() * 4) + 1
    if pick is bomb
      detail = "Tile #{pick} had a BOMB! 💥 Lost #{delta}"
    else
      outcome = 'win'
      delta = Math.max(1, Math.round(bet * 0.4))
      detail = "Tile #{pick} was a GEM! 💎 (Bomb was #{bomb}) +#{delta}"
  else if game is 'wheel'
    r = randomFn()
    if r < 0.20
      outcome = 'jackpot'
      delta = bet * 2
      detail = "Wheel hit 2X! +#{delta}"
    else if r < 0.50
      outcome = 'win'
      delta = bet
      detail = "Wheel hit 1X! +#{delta}"
    else if r < 0.65
      outcome = 'win'
      delta = Math.max(1, Math.round(bet * 0.5))
      detail = "Wheel hit 0.5X! +#{delta}"
    else if r < 0.80
      outcome = 'push'
      delta = 0
      detail = "Wheel hit FREE SPIN (0)"
    else
      detail = "Wheel hit BANKRUPT! #{delta}"
  else if game is 'blackjack'
    player = Math.floor(randomFn() * 10) + 12
    dealer = Math.floor(randomFn() * 10) + 12
    if player is 21 and dealer isnt 21
      outcome = 'jackpot'
      delta = Math.max(1, Math.round(bet * 1.5))
      detail = "BLACKJACK 21 vs #{dealer}! +#{delta}"
    else if player > dealer
      outcome = 'win'
      delta = bet
      detail = "You #{player} vs Sonny #{dealer}! Won +#{delta}"
    else if player is dealer
      outcome = 'push'
      delta = 0
      detail = "Push #{player} vs #{dealer} (0)"
    else
      detail = "You #{player} vs Sonny #{dealer}! Lost #{delta}"
  else if game is 'crash'
    target = Number.parseFloat(choice) or 2
    target = 2 unless target in [1.5, 2, 3, 5]
    crashAt = Number((1 / Math.max(0.05, 1 - randomFn())).toFixed(2))
    if crashAt >= target
      outcome = if target >= 3 then 'jackpot' else 'win'
      delta = Math.max(1, Math.round(bet * (target - 1)))
      detail = "Cashed out at #{target}x (crashed at #{crashAt}x)! +#{delta}"
    else
      detail = "Crashed at #{crashAt}x before #{target}x! 💥 Lost #{delta}"
  else if game is 'double_up'
    if randomFn() < 0.35
      outcome = 'jackpot'
      delta = bet * 2
      detail = "HIGH RISK PAID OFF! +#{delta}"
    else
      detail = "Risk failed! Lost #{delta}"
  else
    throw new Error 'Unsupported minigame.'

  entry.score = (Number(entry.score) or 0) + delta
  state.scores[userId] = entry

  event =
    userId: userId
    displayName: entry.displayName
    kind: "minigame_#{game}"
    game: game
    bet: bet
    outcome: outcome
    delta: delta
    newScore: entry.score
    detail: detail
    actorName: "#{entry.displayName} (#{game})"
    timestamp: new Date(nowMs).toISOString()

  state.history.unshift event
  state.history = state.history.slice 0, MAX_HISTORY_ITEMS
  saveSocialCreditState state, stateFile

  event

resetSocialCreditState = (stateFile = DEFAULT_STATE_FILE) ->
  fresh = buildInitialState()
  saveSocialCreditState fresh, stateFile
  fresh

createRpsChallenge = ({ challengerId, challengerName, opponentId, opponentName, wager = 10 }, stateFile = DEFAULT_STATE_FILE, nowMs = Date.now()) ->
  state = loadSocialCreditState stateFile
  challenger = ensureScoreEntry state, challengerId, challengerName or 'Challenger'
  opponent = ensureScoreEntry state, opponentId, opponentName or 'Opponent'
  throw new Error 'Select both yourself and a friend.' unless challenger and opponent
  throw new Error 'You cannot challenge yourself!' if challengerId is opponentId

  assertNotJailed challengerId, stateFile, nowMs
  bet = resolveWagerAmount wager, challengerId, stateFile

  challenge =
    id: "rps-#{nowMs}-#{Math.random().toString(36).slice(2, 7)}"
    type: 'rps'
    challengerId: challengerId
    challengerName: challenger.displayName
    opponentId: opponentId
    opponentName: opponent.displayName
    challengerMove: null
    opponentMove: null
    wager: bet
    createdAt: new Date(nowMs).toISOString()

  state.challenges.unshift challenge
  state.challenges = state.challenges.slice 0, 20
  saveSocialCreditState state, stateFile
  challenge

getRpsChallenge = (challengeId, stateFile = DEFAULT_STATE_FILE) ->
  state = loadSocialCreditState stateFile
  c = state.challenges.find (item) -> item.id is challengeId and item.type is 'rps'
  return null unless c
  {
    id: c.id
    challengerId: c.challengerId
    challengerName: c.challengerName
    opponentId: c.opponentId
    opponentName: c.opponentName
    wager: c.wager
    challengerPicked: Boolean(c.challengerMove)
    opponentPicked: Boolean(c.opponentMove)
  }

submitRpsMove = (challengeId, userId, move, stateFile = DEFAULT_STATE_FILE, nowMs = Date.now()) ->
  state = loadSocialCreditState stateFile
  idx = state.challenges.findIndex (c) -> c.id is challengeId and c.type is 'rps'
  throw new Error 'RPS match not found or already finished.' if idx < 0

  pick = String(move ? '').toLowerCase()
  throw new Error 'Pick rock, paper, or scissors.' unless pick in ['rock', 'paper', 'scissors']

  challenge = state.challenges[idx]
  if userId is challenge.challengerId
    throw new Error 'You already locked in your move!' if challenge.challengerMove
    challenge.challengerMove = pick
  else if userId is challenge.opponentId
    throw new Error 'You already locked in your move!' if challenge.opponentMove
    challenge.opponentMove = pick
  else
    throw new Error 'You are not in this RPS match.'

  unless challenge.challengerMove and challenge.opponentMove
    saveSocialCreditState state, stateFile
    return {
      resolved: false
      challengerPicked: Boolean(challenge.challengerMove)
      opponentPicked: Boolean(challenge.opponentMove)
    }

  state.challenges.splice idx, 1
  challenger = state.scores[challenge.challengerId]
  opponent = state.scores[challenge.opponentId]
  throw new Error 'Players not found.' unless challenger and opponent

  cMove = challenge.challengerMove
  oMove = challenge.opponentMove
  if cMove is oMove
    saveSocialCreditState state, stateFile
    return {
      resolved: true
      tie: true
      challengerId: challenger.userId
      opponentId: opponent.userId
      challengerName: challenger.displayName
      opponentName: opponent.displayName
      cMove
      oMove
      wager: challenge.wager
    }

  challengerWins =
    (cMove is 'rock' and oMove is 'scissors') or
    (cMove is 'paper' and oMove is 'rock') or
    (cMove is 'scissors' and oMove is 'paper')

  winner = if challengerWins then challenger else opponent
  loser = if challengerWins then opponent else challenger
  bet = challenge.wager

  winner.score = (Number(winner.score) or 0) + bet
  loser.score = (Number(loser.score) or 0) - bet
  state.scores[winner.userId] = winner
  state.scores[loser.userId] = loser

  timestamp = new Date(nowMs).toISOString()
  state.history.unshift(
    {
      userId: winner.userId
      displayName: winner.displayName
      kind: 'rps_duel_win'
      delta: bet
      newScore: winner.score
      actorName: "RPS vs #{loser.displayName}"
      timestamp
    }
    {
      userId: loser.userId
      displayName: loser.displayName
      kind: 'rps_duel_lose'
      delta: -bet
      newScore: loser.score
      actorName: "RPS vs #{winner.displayName}"
      timestamp
    }
  )
  state.history = state.history.slice 0, MAX_HISTORY_ITEMS
  saveSocialCreditState state, stateFile

  {
    resolved: true
    tie: false
    winnerId: winner.userId
    winnerName: winner.displayName
    loserId: loser.userId
    loserName: loser.displayName
    challengerId: challenger.userId
    opponentId: opponent.userId
    challengerName: challenger.displayName
    opponentName: opponent.displayName
    cMove
    oMove
    wager: bet
    winnerScore: winner.score
    loserScore: loser.score
  }

DUEL_GAME_ALIASES =
  duel: 'duel'
  roll: 'duel'
  coinflip: 'coinflip'
  dice: 'dice'
  lucky: 'lucky_number'
  lucky_number: 'lucky_number'
  slots: 'slots'
  roulette: 'roulette'
  highlow: 'high_low'
  high_low: 'high_low'
  hilo: 'high_low'
  mines: 'mines'
  wheel: 'wheel'
  blackjack: 'blackjack'
  crash: 'crash'
  doubleup: 'double_up'
  double_up: 'double_up'

DUEL_GAME_LABELS =
  duel: '1–100 Roll Duel'
  coinflip: 'Coinflip Duel'
  dice: 'Dice Duel'
  lucky_number: 'Lucky Number Duel'
  slots: 'Slots Duel'
  roulette: 'Roulette Duel'
  high_low: 'Higher/Lower Duel'
  mines: 'Mines Duel'
  wheel: 'Wheel of Fortune Duel'
  blackjack: 'Blackjack Duel'
  crash: 'Rocket Crash Duel'
  double_up: 'Double Up Duel'

rollDuelOutcome = (game, randomFn) ->
  switch game
    when 'coinflip'
      flip = if randomFn() < 0.5 then 'HEADS' else 'TAILS'
      { score: (if flip is 'HEADS' then 1 else 0), label: flip }
    when 'dice'
      roll = Math.floor(randomFn() * 6) + 1
      { score: roll, label: "rolled #{roll}" }
    when 'lucky_number'
      pick = Math.floor(randomFn() * 6) + 1
      roll = Math.floor(randomFn() * 6) + 1
      diff = Math.abs(pick - roll)
      { score: 6 - diff, label: "picked #{pick}, rolled #{roll}" }
    when 'slots'
      r1 = Math.floor(randomFn() * SLOT_SYMBOLS.length)
      r2 = Math.floor(randomFn() * SLOT_SYMBOLS.length)
      r3 = Math.floor(randomFn() * SLOT_SYMBOLS.length)
      syms = "[#{SLOT_SYMBOLS[r1]}|#{SLOT_SYMBOLS[r2]}|#{SLOT_SYMBOLS[r3]}]"
      tier = if r1 is r2 and r2 is r3 then 3 else if r1 is r2 or r2 is r3 or r1 is r3 then 2 else 1
      { score: tier * 100 + r1 + r2 + r3, label: syms }
    when 'roulette'
      spin = Math.floor(randomFn() * 37)
      color = if spin is 0 then 'GREEN' else if spin % 2 is 0 then 'BLACK' else 'RED'
      { score: spin, label: "#{spin} #{color}" }
    when 'high_low'
      card = Math.floor(randomFn() * 13) + 2
      { score: card, label: "card #{card}" }
    when 'mines'
      bomb = Math.floor(randomFn() * 4) + 1
      pick = Math.floor(randomFn() * 4) + 1
      safe = pick isnt bomb
      { score: (if safe then 1 else 0), label: (if safe then 'GEM 💎' else 'BOMB 💥') }
    when 'wheel'
      sectors = [
        { val: 2, label: '2X' }
        { val: 1, label: '1X' }
        { val: 0.5, label: '0.5X' }
        { val: 0, label: 'FREE' }
        { val: -1, label: 'BUST' }
      ]
      hit = sectors[Math.floor(randomFn() * sectors.length)]
      { score: hit.val, label: hit.label }
    when 'blackjack'
      hand = Math.floor(randomFn() * 10) + 12
      { score: hand, label: "hand #{hand}" }
    when 'crash'
      crashAt = Number((1 / Math.max(0.05, 1 - randomFn())).toFixed(2))
      { score: crashAt, label: "crashed at #{crashAt}x" }
    when 'double_up'
      hit = randomFn() < 0.35
      { score: (if hit then 1 else 0), label: (if hit then '2X HIT ⚡' else 'MISS 💀') }
    else
      roll = Math.floor(randomFn() * 100) + 1
      { score: roll, label: "rolled #{roll}" }

createFriendChallenge = ({ challengerId, challengerName, opponentId, opponentName, wager = 10, game = 'duel' }, stateFile = DEFAULT_STATE_FILE, nowMs = Date.now()) ->
  state = loadSocialCreditState stateFile
  challenger = ensureScoreEntry state, challengerId, challengerName or 'Challenger'
  opponent = ensureScoreEntry state, opponentId, opponentName or 'Opponent'
  throw new Error 'Select both yourself and a friend.' unless challenger and opponent
  throw new Error 'You cannot bet against yourself!' if challengerId is opponentId

  assertNotJailed challengerId, stateFile, nowMs
  bet = resolveWagerAmount wager, challengerId, stateFile

  canonicalGame = DUEL_GAME_ALIASES[String(game ? 'duel').toLowerCase()] ? 'duel'
  challenge =
    id: "#{nowMs}-#{Math.random().toString(36).slice(2, 8)}"
    type: 'duel'
    game: canonicalGame
    challengerId: challengerId
    challengerName: challenger.displayName
    opponentId: opponentId
    opponentName: opponent.displayName
    wager: bet
    createdAt: new Date(nowMs).toISOString()

  state.challenges.unshift challenge
  state.challenges = state.challenges.slice 0, 20
  saveSocialCreditState state, stateFile
  challenge

acceptFriendChallenge = (challengeId, randomFn = Math.random, stateFile = DEFAULT_STATE_FILE, nowMs = Date.now()) ->
  state = loadSocialCreditState stateFile
  idx = state.challenges.findIndex (c) -> c.id is challengeId
  throw new Error 'Challenge not found or already resolved.' if idx < 0

  [challenge] = state.challenges.splice idx, 1
  challenger = state.scores[challenge.challengerId]
  opponent = state.scores[challenge.opponentId]
  throw new Error 'Players not found.' unless challenger and opponent

  game = challenge.game ? 'duel'
  cRes = rollDuelOutcome game, randomFn
  oRes = rollDuelOutcome game, randomFn
  challengerWins =
    if cRes.score isnt oRes.score
      cRes.score > oRes.score
    else
      randomFn() < 0.5

  winner = if challengerWins then challenger else opponent
  loser = if challengerWins then opponent else challenger
  bet = challenge.wager
  gameLabel = DUEL_GAME_LABELS[game] ? '1–100 Roll Duel'

  winner.score = (Number(winner.score) or 0) + bet
  loser.score = (Number(loser.score) or 0) - bet
  state.scores[winner.userId] = winner
  state.scores[loser.userId] = loser

  timestamp = new Date(nowMs).toISOString()
  state.history.unshift(
    {
      userId: winner.userId
      displayName: winner.displayName
      kind: 'duel_win'
      delta: bet
      newScore: winner.score
      actorName: "#{gameLabel} vs #{loser.displayName}"
      timestamp
    }
    {
      userId: loser.userId
      displayName: loser.displayName
      kind: 'duel_lose'
      delta: -bet
      newScore: loser.score
      actorName: "#{gameLabel} vs #{winner.displayName}"
      timestamp
    }
  )
  state.history = state.history.slice 0, MAX_HISTORY_ITEMS
  saveSocialCreditState state, stateFile

  {
    challenge
    game
    gameLabel
    winnerId: winner.userId
    winnerName: winner.displayName
    loserId: loser.userId
    loserName: loser.displayName
    challengerRoll: cRes.label
    opponentRoll: oRes.label
    wager: bet
    winnerScore: winner.score
    loserScore: loser.score
  }

cancelFriendChallenge = (challengeId, stateFile = DEFAULT_STATE_FILE) ->
  state = loadSocialCreditState stateFile
  before = state.challenges.length
  state.challenges = state.challenges.filter (c) -> c.id isnt challengeId
  saveSocialCreditState state, stateFile if state.challenges.length isnt before
  state.challenges.length isnt before

fetchStockPrice = (ticker, fetchFn = fetch) ->
  symbol = String(ticker ? '').trim().toUpperCase()
  unless /^[A-Z0-9.\-^]{1,15}$/.test symbol
    throw new Error 'Enter a valid stock ticker (e.g. NVDA, AAPL, TSLA, BTC-USD).'
  url = "https://query1.finance.yahoo.com/v8/finance/chart/#{encodeURIComponent(symbol)}?interval=1m&range=1d&includePrePost=true"
  resp = await fetchFn url,
    headers: { 'User-Agent': 'Mozilla/5.0' }
    signal: AbortSignal.timeout(8000)
  throw new Error "Could not fetch #{symbol} (HTTP #{resp.status})." unless resp.ok
  data = await resp.json()
  result = data?.chart?.result?[0]
  meta = result?.meta
  closes = (result?.indicators?.quote?[0]?.close ? []).filter (v) -> Number.isFinite(Number(v)) and Number(v) > 0
  latestCandle = if closes.length > 0 then Number(closes[closes.length - 1]) else NaN
  price =
    if Number.isFinite(latestCandle) and latestCandle > 0
      latestCandle
    else
      Number(meta?.postMarketPrice ? meta?.preMarketPrice ? meta?.regularMarketPrice)
  throw new Error "Ticker #{symbol} not found." unless Number.isFinite(price) and price > 0
  {
    symbol: meta?.symbol ? symbol
    price: Number(price.toFixed(4))
    currency: meta?.currency ? 'USD'
  }

createStockBet = ({ creatorId, creatorName, opponentId, opponentName, ticker, direction = 'up', wager = 15, durationMinutes = 5 }, fetchFn = fetch, stateFile = DEFAULT_STATE_FILE, nowMs = Date.now()) ->
  state = loadSocialCreditState stateFile
  creator = ensureScoreEntry state, creatorId, creatorName or 'Challenger'
  opponent = ensureScoreEntry state, opponentId, opponentName or 'Opponent'
  throw new Error 'Select both yourself and a friend.' unless creator and opponent
  throw new Error 'You cannot bet against yourself!' if creatorId is opponentId

  dir = if String(direction).toLowerCase() is 'down' then 'down' else 'up'
  assertNotJailed creatorId, stateFile, nowMs
  bet = resolveWagerAmount wager, creatorId, stateFile

  mins = Number.parseInt durationMinutes, 10
  mins = 5 unless mins in [1, 5, 15, 60]

  quote = await fetchStockPrice ticker, fetchFn
  stockBet =
    id: "stk-#{nowMs}-#{Math.random().toString(36).slice(2, 7)}"
    creatorId: creatorId
    creatorName: creator.displayName
    opponentId: opponentId
    opponentName: opponent.displayName
    symbol: quote.symbol
    currency: quote.currency
    direction: dir
    startPrice: quote.price
    wager: bet
    durationMinutes: mins
    status: 'open'
    createdAt: new Date(nowMs).toISOString()
    endsAt: null

  state.stockBets.unshift stockBet
  state.stockBets = state.stockBets.slice 0, 20
  saveSocialCreditState state, stateFile
  stockBet

acceptStockBet = (betId, fetchFn = fetch, stateFile = DEFAULT_STATE_FILE, nowMs = Date.now()) ->
  state = loadSocialCreditState stateFile
  bet = state.stockBets.find (b) -> b.id is betId
  throw new Error 'Stock bet not found.' unless bet
  throw new Error 'Stock bet is already active.' if bet.status isnt 'open'

  quote = await fetchStockPrice bet.symbol, fetchFn
  bet.startPrice = quote.price
  bet.status = 'active'
  bet.endsAt = new Date(nowMs + bet.durationMinutes * 60_000).toISOString()
  saveSocialCreditState state, stateFile
  bet

settleStockBet = (betId, fetchFn = fetch, stateFile = DEFAULT_STATE_FILE, nowMs = Date.now()) ->
  state = loadSocialCreditState stateFile
  idx = state.stockBets.findIndex (b) -> b.id is betId
  throw new Error 'Stock bet not found.' if idx < 0
  bet = state.stockBets[idx]
  throw new Error 'Friend has not accepted this bet yet.' if bet.status isnt 'active'

  endsMs = Date.parse bet.endsAt
  if nowMs < endsMs
    remSec = Math.ceil((endsMs - nowMs) / 1000)
    throw new Error "Market still open! Wait #{remSec}s to settle."

  quote = await fetchStockPrice bet.symbol, fetchFn
  endPrice = quote.price
  state.stockBets.splice idx, 1

  if endPrice is bet.startPrice
    saveSocialCreditState state, stateFile
    return { bet, endPrice, draw: true, winnerName: null, loserName: null }

  wentUp = endPrice > bet.startPrice
  creatorWon = (bet.direction is 'up' and wentUp) or (bet.direction is 'down' and not wentUp)
  winnerId = if creatorWon then bet.creatorId else bet.opponentId
  loserId = if creatorWon then bet.opponentId else bet.creatorId
  winner = state.scores[winnerId]
  loser = state.scores[loserId]
  throw new Error 'Players not found.' unless winner and loser

  winner.score = (Number(winner.score) or 0) + bet.wager
  loser.score = (Number(loser.score) or 0) - bet.wager
  state.scores[winnerId] = winner
  state.scores[loserId] = loser

  timestamp = new Date(nowMs).toISOString()
  state.history.unshift(
    {
      userId: winnerId
      displayName: winner.displayName
      kind: 'stock_win'
      delta: bet.wager
      newScore: winner.score
      actorName: "#{bet.symbol} (#{bet.startPrice} -> #{endPrice})"
      timestamp
    }
    {
      userId: loserId
      displayName: loser.displayName
      kind: 'stock_lose'
      delta: -bet.wager
      newScore: loser.score
      actorName: "#{bet.symbol} (#{bet.startPrice} -> #{endPrice})"
      timestamp
    }
  )
  state.history = state.history.slice 0, MAX_HISTORY_ITEMS
  saveSocialCreditState state, stateFile

  {
    bet
    endPrice
    draw: false
    winnerId
    winnerName: winner.displayName
    loserId
    loserName: loser.displayName
    wager: bet.wager
  }

cancelStockBet = (betId, stateFile = DEFAULT_STATE_FILE) ->
  state = loadSocialCreditState stateFile
  before = state.stockBets.length
  state.stockBets = state.stockBets.filter (b) -> not (b.id is betId and b.status is 'open')
  saveSocialCreditState state, stateFile if state.stockBets.length isnt before
  state.stockBets.length isnt before

parseWagerToken = (raw) ->
  val = String(raw ? '').trim()
  if /^(?:all|all-?in)$/i.test val
    'all'
  else if /^(?:random|rand|rng)$/i.test val
    'random'
  else
    Number(val)

resolveWagerAmount = (wager, userId, stateFile = DEFAULT_STATE_FILE, randomFn = Math.random) ->
  val = String(wager ? '').trim()
  if /^(?:all|all-?in)$/i.test val
    state = loadSocialCreditState stateFile
    bal = Number(state.scores[userId]?.score) or 0
    if bal <= 0
      throw new Error "You need positive Social Credit to go all-in! (Current balance: #{bal})"
    return bal
  if /^(?:random|rand|rng)$/i.test val
    return Math.floor(randomFn() * 1_000_000_000) + 1
  bet = Number.parseInt wager, 10
  if not Number.isFinite(bet) or bet < 1
    throw new Error 'Wager must be at least 1 social credit.'
  bet

parseGamesHelpCommand = (message) ->
  text = String(message?.text ? '')
  /\b(?:sonny|sunny|tarkin)\s+(?:games|minigames|gambling\s*rules|casino)\b/i.test text

parseChatMinigameCommand = (message) ->
  text = String(message?.text ? '').trim()
  # Strip optional @Sonny / Sonny prefix
  cleaned = text.replace(/^\s*(?:@?sonny|@?sunny|@?tarkin)\b[\s,:-]*/i, '').trim()

  if m = cleaned.match /^coinflip\s+(heads|tails)\s+(\d+|all(?:-?in)?)$/i
    return { game: 'coinflip', choice: m[1].toLowerCase(), wager: parseWagerToken(m[2]) }
  if m = cleaned.match /^dice\s+(high|low)\s+(\d+|all(?:-?in)?)$/i
    return { game: 'dice', choice: m[1].toLowerCase(), wager: parseWagerToken(m[2]) }
  if m = cleaned.match /^(?:lucky|lucky_number)\s+([1-6])\s+(\d+|all(?:-?in)?)$/i
    return { game: 'lucky_number', choice: m[1], wager: parseWagerToken(m[2]) }
  if m = cleaned.match /^slots\s+(\d+|all(?:-?in)?)$/i
    return { game: 'slots', choice: 'spin', wager: parseWagerToken(m[1]) }
  if m = cleaned.match /^roulette\s+(red|black|green)\s+(\d+|all(?:-?in)?)$/i
    return { game: 'roulette', choice: m[1].toLowerCase(), wager: parseWagerToken(m[2]) }
  if m = cleaned.match /^(?:highlow|high_low|hilo)\s+(higher|lower)\s+(\d+|all(?:-?in)?)$/i
    return { game: 'high_low', choice: m[1].toLowerCase(), wager: parseWagerToken(m[2]) }
  if m = cleaned.match /^rps\s+(rock|paper|scissors)\s+(\d+|all(?:-?in)?)$/i
    return { game: 'rps', choice: m[1].toLowerCase(), wager: parseWagerToken(m[2]) }
  if m = cleaned.match /^mines\s+([1-4])\s+(\d+|all(?:-?in)?)$/i
    return { game: 'mines', choice: m[1], wager: parseWagerToken(m[2]) }
  if m = cleaned.match /^wheel\s+(\d+|all(?:-?in)?)$/i
    return { game: 'wheel', choice: 'spin', wager: parseWagerToken(m[1]) }
  if m = cleaned.match /^blackjack\s+(\d+|all(?:-?in)?)$/i
    return { game: 'blackjack', choice: 'deal', wager: parseWagerToken(m[1]) }
  if m = cleaned.match /^crash\s+(1\.5|2|3|5)\s+(\d+|all(?:-?in)?)$/i
    return { game: 'crash', choice: m[1], wager: parseWagerToken(m[2]) }
  if m = cleaned.match /^(?:doubleup|double_up)\s+(\d+|all(?:-?in)?)$/i
    return { game: 'double_up', choice: 'go', wager: parseWagerToken(m[1]) }
  null

parseChatDuelCommand = (message, state = {}) ->
  text = String(message?.text ? '').trim()
  cleaned = text.replace(/^\s*(?:@?sonny|@?sunny|@?tarkin)\b[\s,:-]*/i, '').trim()

  if /^accept\s+duel$/i.test cleaned
    return { action: 'accept' }
  if /^(?:decline|cancel)\s+duel$/i.test cleaned
    return { action: 'decline' }
  if m = cleaned.match /\brps\s+(\d+|all(?:-?in)?)\b/i
    target = extractTaggedTarget message, state.botEmail, state.botName
    if target
      return { action: 'create_rps', target, wager: parseWagerToken(m[1]) }
  if m = cleaned.match /\bduel\s+(coinflip|dice|lucky_number|lucky|slots|roulette|high_low|highlow|hilo|mines|wheel|blackjack|crash|double_up|doubleup|roll)\s+(\d+|all(?:-?in)?)\b/i
    target = extractTaggedTarget message, state.botEmail, state.botName
    if target
      return { action: 'create', game: DUEL_GAME_ALIASES[m[1].toLowerCase()], target, wager: parseWagerToken(m[2]) }
  if m = cleaned.match /\b(coinflip|dice|lucky_number|lucky|slots|roulette|high_low|highlow|hilo|mines|wheel|blackjack|crash|double_up|doubleup)\s+(\d+|all(?:-?in)?)\b/i
    target = extractTaggedTarget message, state.botEmail, state.botName
    if target
      return { action: 'create', game: DUEL_GAME_ALIASES[m[1].toLowerCase()], target, wager: parseWagerToken(m[2]) }
  if m = cleaned.match /\bduel\s+(\d+|all(?:-?in)?)\b/i
    target = extractTaggedTarget message, state.botEmail, state.botName
    return null unless target
    return { action: 'create', game: 'duel', target, wager: parseWagerToken(m[1]) }
  null

parseChatStockBetCommand = (message, state = {}) ->
  text = String(message?.text ? '').trim()
  cleaned = text.replace(/^\s*(?:@?sonny|@?sunny|@?tarkin)\b[\s,:-]*/i, '').trim()

  if /^accept\s+bet$/i.test cleaned
    return { action: 'accept' }
  if /^settle\s+bet$/i.test cleaned
    return { action: 'settle' }
  if /^cancel\s+bet$/i.test cleaned
    return { action: 'cancel' }
  if m = cleaned.match /\bbet\s+([A-Za-z0-9.\-^]{1,15})\s+(up|down)\s+(\d+|all(?:-?in)?)(?:\s+(\d+)(m|h))?\b/i
    target = extractTaggedTarget message, state.botEmail, state.botName
    return null unless target
    durationMinutes = 5
    if m[4]
      val = Number(m[4])
      durationMinutes = if String(m[5]).toLowerCase() is 'h' then val * 60 else val
      durationMinutes = 5 unless durationMinutes in [1, 5, 15, 60]
    return
      action: 'create'
      target: target
      ticker: m[1].toUpperCase()
      direction: m[2].toLowerCase()
      wager: parseWagerToken(m[3])
      durationMinutes: durationMinutes
  null

MINIGAME_RULES_TEXT = """🎰 *SOCIAL CREDIT MINIGAMES & RULES* (No wager limit for minigames, 3s cooldown)
• `coinflip <heads|tails> <wager>` (+1x)
• `dice <high|low> <wager>` (+1x)
• `lucky <1-6> <wager>` (+5x)
• `slots <wager>` (Pair +0.5x, Triple +5x)
• `roulette <red|black|green> <wager>` (+1x, Green +14x)
• `highlow <higher|lower> <wager>` (+1x)
• `rps <rock|paper|scissors> <wager>` (+1x)
• `mines <1-4> <wager>` (3 gems +0.4x, 1 bomb -1x)
• `wheel <wager>` (up to +2x)
• `blackjack <wager>` (+1x, 21 = +1.5x)
• `crash <1.5|2|3|5> <wager>`
• `doubleup <wager>` (35% for +2x)

⚔️ *1v1 Against Friends (ALL 12 games!):* `@Friend <game> <wager>` (e.g. `@Friend roulette 50`, `@Friend slots 25`, `@Friend blackjack 40`, `@Friend duel 50`) → `accept duel` / `decline duel` | `@Friend rps <wager>` → private secret link
📈 *Stock Polymarket:* `@Friend bet <TICKER> <up|down> <wager> [1m|5m|15m|1h]` → `accept bet` → `settle bet`"""

getSocialCreditLeaderboard = (stateFile = DEFAULT_STATE_FILE, date = new Date()) ->
  state = loadSocialCreditState stateFile
  leaderboard = Object.values(state.scores).sort (a, b) ->
    if b.score isnt a.score then b.score - a.score else a.displayName.localeCompare(b.displayName)
  {
    leaderboard
    history: state.history
    challenges: state.challenges
    stockBets: state.stockBets
    hatedToday: getDailyHatedMember date
  }

module.exports = {
  CANONICAL_MEMBERS
  MAX_MINIGAME_WAGER
  MINIGAME_RULES_TEXT
  acceptFriendChallenge
  acceptStockBet
  JAIL_DURATION_MS
  applySocialCreditChange
  applySocialCreditSteal
  assertNotJailed
  cancelFriendChallenge
  cancelStockBet
  createFriendChallenge
  createRpsChallenge
  createStockBet
  extractTaggedTarget
  fetchStockPrice
  formatJailRemaining
  formatSocialCreditStealReply
  formatSocialCreditReply
  getDailyHatedMember
  getJailRemainingMs
  getRpsChallenge
  getSocialCreditLeaderboard
  loadSocialCreditState
  saveSocialCreditState
  parseChatDuelCommand
  parseChatMinigameCommand
  parseChatStockBetCommand
  parseGamesHelpCommand
  parseSocialCreditStealCommand
  parseSocialCreditCommand
  parseWagerToken
  parseWhoHateCommand
  playSocialCreditMinigame
  resetSocialCreditState
  resolveSenderId
  resolveWagerAmount
  settleStockBet
  submitRpsMove
}
