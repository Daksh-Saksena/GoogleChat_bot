fs = require 'node:fs'
path = require 'node:path'
{ MEMBER_NAME_TO_USER_ID } = require './chat_formatting'

DEFAULT_STATE_FILE = path.resolve 'social_credit.json'
MAX_HISTORY_ITEMS = 50
DEFAULT_FORCE_EXPONENT = 11
MAX_FORCE_EXPONENT = 154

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
  forceMatch = text.match /--\s*force(?:\s+([^\s]+))?/i
  force = rawKind isnt 'really_bad' and Boolean(forceMatch)
  {
    kind: rawKind
    target
    force
    forceExponent: if force then Number(forceMatch[1] ? DEFAULT_FORCE_EXPONENT) else null
  }

resolveSenderId = (sender = {}) ->
  userId = String(sender.name ? '').trim()
  return userId if userId
  displayName = String(sender.displayName ? '').trim().toLowerCase()
  MEMBER_NAME_TO_USER_ID[displayName] ? null

applySocialCreditChange = (target, kind, actorName = 'Someone', randomFn = Math.random, stateFile = DEFAULT_STATE_FILE, actorUserId = null, forceExponent = null) ->
  state = loadSocialCreditState stateFile

  existing = state.scores[target.userId] ? {
    userId: target.userId
    displayName: target.displayName
    score: 0
  }
  existing.displayName = target.displayName if target.displayName

  if forceExponent isnt null and kind in ['bad', 'good']
    unless Number.isInteger(forceExponent) and forceExponent >= 1 and forceExponent <= MAX_FORCE_EXPONENT
      return
        error: 'invalid_force_exponent'
        userId: target.userId
        displayName: existing.displayName

  if kind is 'really_bad'
    delta = -1000
  else
    amount = Math.floor(randomFn() * 101)
    delta = if kind is 'bad' then -amount else amount
    if forceExponent isnt null and kind in ['bad', 'good']
      magnitude = Math.pow(amount, forceExponent)
      delta = if kind is 'bad' then -magnitude else magnitude

  newScore = (Number(existing.score) or 0) + delta
  if not Number.isFinite(delta) or not Number.isFinite(newScore)
    return
      error: 'score_overflow'
      userId: target.userId
      displayName: existing.displayName

  existing.score = newScore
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

formatSocialCreditReply = (event) ->
  mention = if event.userId.startsWith('users/') then "<#{event.userId}>" else event.displayName
  if event.error is 'invalid_force_exponent'
    return "#{mention}: force exponent must be an integer from 1 to #{MAX_FORCE_EXPONENT}."
  if event.error is 'score_overflow'
    return "#{mention}: that forced credit change would exceed the supported score range."
  if event.kind is 'really_bad'
    "-1000 Social Credit! 🚨 #{mention} is a REALLY bad boy (Total: #{event.newScore})"
  else if event.kind is 'good'
    "+#{event.delta} Social Credit! ✨ #{mention} is a good boy (Total: #{event.newScore})"
  else
    "#{event.delta} Social Credit! 🚨 #{mention} is a bad boy (Total: #{event.newScore})"

getSocialCreditLeaderboard = (stateFile = DEFAULT_STATE_FILE) ->
  state = loadSocialCreditState stateFile
  leaderboard = Object.values(state.scores).sort (a, b) ->
    if b.score isnt a.score then b.score - a.score else a.displayName.localeCompare(b.displayName)
  {
    leaderboard
    history: state.history
  }

module.exports = {
  CANONICAL_MEMBERS
  applySocialCreditChange
  extractTaggedTarget
  formatSocialCreditReply
  getSocialCreditLeaderboard
  loadSocialCreditState
  parseSocialCreditCommand
  resolveSenderId
}
