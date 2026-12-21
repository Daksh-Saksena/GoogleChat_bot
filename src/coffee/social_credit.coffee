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
  { scores, history: [] }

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
        base.history = if Array.isArray(parsed.history) then parsed.history.slice(0, MAX_HISTORY_ITEMS) else []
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
    resolvedId = userId or "name:#{displayName.toLowerCase()}"
    resolvedName = CANONICAL_BY_ID[resolvedId] ? (displayName or resolvedId)
    return { userId: resolvedId, displayName: resolvedName }

  text = String(message?.text ? '')
  match = text.match TEXT_MENTION_PATTERN
  if match
    key = match[1].toLowerCase()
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

playSocialCreditMinigame = ({ userId, game, choice = 'heads', wager = 10 }, randomFn = Math.random, stateFile = DEFAULT_STATE_FILE, nowMs = Date.now()) ->
  state = loadSocialCreditState stateFile
  entry = state.scores[userId]
  unless entry
    throw new Error 'Select a valid citizen first.'

  bet = Number.parseInt wager, 10
  if not Number.isFinite(bet) or bet < 1 or bet > MAX_MINIGAME_WAGER
    throw new Error "Wager must be between 1 and #{MAX_MINIGAME_WAGER} social credit."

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
      detail = "Coin landed on #{flip.toUpperCase()}! You won +#{delta}"
    else
      detail = "Coin landed on #{flip.toUpperCase()}! You lost #{delta}"
  else if game is 'dice'
    pick = if String(choice).toLowerCase() is 'low' then 'low' else 'high'
    roll = Math.floor(randomFn() * 6) + 1
    isHigh = roll >= 4
    won = (pick is 'high' and isHigh) or (pick is 'low' and not isHigh)
    if won
      outcome = 'win'
      delta = bet
      detail = "Rolled a #{roll}! You won +#{delta}"
    else
      detail = "Rolled a #{roll}! You lost #{delta}"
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

getSocialCreditLeaderboard = (stateFile = DEFAULT_STATE_FILE, date = new Date()) ->
  state = loadSocialCreditState stateFile
  leaderboard = Object.values(state.scores).sort (a, b) ->
    if b.score isnt a.score then b.score - a.score else a.displayName.localeCompare(b.displayName)
  {
    leaderboard
    history: state.history
    hatedToday: getDailyHatedMember date
  }

module.exports = {
  CANONICAL_MEMBERS
  MAX_MINIGAME_WAGER
  applySocialCreditChange
  applySocialCreditGamble
  extractTaggedTarget
  formatGambleReply
  formatSocialCreditReply
  getDailyHatedMember
  getSocialCreditLeaderboard
  loadSocialCreditState
  parseGambleCommand
  parseSocialCreditCommand
  parseWhoHateCommand
  playSocialCreditMinigame
  resetSocialCreditState
  resolveSenderId
}
