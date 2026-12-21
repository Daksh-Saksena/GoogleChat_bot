fs = require 'node:fs'
path = require 'node:path'
{ MEMBER_NAME_TO_USER_ID } = require './chat_formatting'

DEFAULT_STATE_FILE = path.resolve 'social_credit.json'
MAX_HISTORY_ITEMS = 50
DEFAULT_FORCE_EXPONENT = 11
SCORE_SCALE = BigInt('10000000000')

zeroDecimal = ->
  sign: 0
  units: BigInt(0)
  exponent: BigInt(0)

normalizeDecimal = (value) ->
  return zeroDecimal() if value.units is BigInt(0)
  while value.units >= SCORE_SCALE * BigInt(10)
    value.units = (value.units + BigInt(5)) / BigInt(10)
    value.exponent += BigInt(1)
  while value.units < SCORE_SCALE
    value.units *= BigInt(10)
    value.exponent -= BigInt(1)
  value

decimalFromParts = (sign, units, exponent) ->
  return zeroDecimal() if units is BigInt(0)
  normalizeDecimal { sign, units, exponent }

decimalFromNumber = (value) ->
  return zeroDecimal() if value is 0
  match = Math.abs(value).toExponential(10).match /^(\d)\.(\d{10})e([+-]?\d+)$/i
  decimalFromParts (if value < 0 then -1 else 1), BigInt("#{match[1]}#{match[2]}"), BigInt(match[3])

parseDecimal = (value) ->
  return value if value and typeof value is 'object' and typeof value.sign is 'number' and typeof value.units is 'bigint' and typeof value.exponent is 'bigint'
  return decimalFromNumber(value) if typeof value is 'number' and Number.isFinite(value)
  text = String(value ? '').trim()
  match = text.match /^([+-]?)(\d)\.(\d{10})e([+-]?\d+)$/i
  if match
    return decimalFromParts(
      if match[1] is '-' then -1 else 1,
      BigInt("#{match[2]}#{match[3]}"),
      BigInt(match[4])
    )
  number = Number(text)
  if Number.isFinite(number) then decimalFromNumber(number) else null

decimalToScientific = (value) ->
  return '0' if value.sign is 0
  fraction = (value.units % SCORE_SCALE).toString().padStart(10, '0')
  exponent = if value.exponent >= BigInt(0) then "+#{value.exponent}" else value.exponent.toString()
  "#{if value.sign < 0 then '-' else ''}#{value.units / SCORE_SCALE}.#{fraction}e#{exponent}"

decimalToStoredValue = (value) ->
  return 0 if value.sign is 0
  if value.exponent >= BigInt(0) and value.exponent <= BigInt(15)
    number = value.sign * Number(value.units) / Number(SCORE_SCALE) * Math.pow(10, Number(value.exponent))
    return number if Number.isSafeInteger(number)
  decimalToScientific value

compareDecimalMagnitude = (left, right) ->
  return left.exponent < right.exponent and -1 or 1 if left.exponent isnt right.exponent
  return 0 if left.units is right.units
  if left.units < right.units then -1 else 1

compareDecimals = (leftValue, rightValue) ->
  left = parseDecimal(leftValue) ? zeroDecimal()
  right = parseDecimal(rightValue) ? zeroDecimal()
  return 0 if left.sign is 0 and right.sign is 0
  return left.sign if right.sign is 0
  return -right.sign if left.sign is 0
  return left.sign if left.sign isnt right.sign
  magnitude = compareDecimalMagnitude left, right
  if left.sign < 0 then -magnitude else magnitude

addDecimals = (leftValue, rightValue) ->
  left = parseDecimal(leftValue) ? zeroDecimal()
  right = parseDecimal(rightValue) ? zeroDecimal()
  return right if left.sign is 0
  return left if right.sign is 0

  magnitudeOrder = compareDecimalMagnitude left, right
  [larger, smaller] = if magnitudeOrder >= 0 then [left, right] else [right, left]
  exponentGap = larger.exponent - smaller.exponent
  return larger if exponentGap > BigInt(12)

  divisor = BigInt(1)
  for _ in [0...Number(exponentGap)]
    divisor *= BigInt(10)
  alignedUnits = (smaller.units + divisor / BigInt(2)) / divisor
  if larger.sign is smaller.sign
    decimalFromParts larger.sign, larger.units + alignedUnits, larger.exponent
  else if larger.units >= alignedUnits
    decimalFromParts larger.sign, larger.units - alignedUnits, larger.exponent
  else
    decimalFromParts smaller.sign, alignedUnits - larger.units, larger.exponent

lnRatioScaled = (numerator, denominator, scale) ->
  z = BigInt(numerator) * scale / BigInt(denominator)
  zSquared = z * z / scale
  term = z
  divisor = BigInt(1)
  total = BigInt(0)
  while term isnt BigInt(0)
    contribution = term / divisor
    break if contribution is BigInt(0)
    total += contribution
    term = term * zSquared / scale
    divisor += BigInt(2)
  total * BigInt(2)

log10Scaled = (base, precision) ->
  scale = BigInt("1#{'0'.repeat(precision)}")
  return scale if base is 10
  return BigInt(2) * scale if base is 100
  twoPower = 1
  binaryExponent = 0
  while twoPower * 2 <= base
    twoPower *= 2
    binaryExponent += 1
  lnTwo = lnRatioScaled 1, 3, scale
  lnBase = lnRatioScaled(base - twoPower, base + twoPower, scale) + BigInt(binaryExponent) * lnTwo
  lnTen = lnRatioScaled(1, 9, scale) + BigInt(3) * lnTwo
  lnBase * scale / lnTen

log10DecimalScaled = (value, precision) ->
  scale = BigInt("1#{'0'.repeat(precision)}")
  twoPower = SCORE_SCALE
  binaryExponent = 0
  while twoPower * BigInt(2) <= value.units
    twoPower *= BigInt(2)
    binaryExponent += 1
  lnTwo = lnRatioScaled 1, 3, scale
  lnMantissa = lnRatioScaled(value.units - twoPower, value.units + twoPower, scale) + BigInt(binaryExponent) * lnTwo
  lnTen = lnRatioScaled(1, 9, scale) + BigInt(3) * lnTwo
  value.exponent * scale + lnMantissa * scale / lnTen

decimalPowerFromLog = (scaledLog, exponent, precision, sign) ->
  logScale = BigInt("1#{'0'.repeat(precision)}")
  scaledPower = scaledLog * exponent
  powerExponent = scaledPower / logScale
  remainder = scaledPower % logScale
  if remainder < BigInt(0)
    powerExponent -= BigInt(1)
    remainder += logScale
  fractionDigits = remainder.toString().padStart(precision, '0').slice(0, 16)
  mantissa = Math.pow(10, Number("0.#{fractionDigits}"))
  units = BigInt(Math.round(mantissa * Number(SCORE_SCALE)))
  decimalFromParts sign, units, powerExponent

powerDecimal = (base, exponent, sign) ->
  return zeroDecimal() if base is 0 and exponent > BigInt(0)
  return decimalFromParts(sign, SCORE_SCALE, BigInt(0)) if exponent is BigInt(0)
  return decimalFromParts(sign, SCORE_SCALE, BigInt(0)) if base is 1
  precision = exponent.toString().length + 15
  scaledLog = log10Scaled base, precision
  decimalPowerFromLog scaledLog, exponent, precision, sign

powerDecimalFromDecimal = (value, exponent) ->
  return zeroDecimal() if value.sign is 0
  return decimalFromParts(value.sign, SCORE_SCALE, BigInt(0)) if exponent is BigInt(0)
  precision = exponent.toString().length + 15
  scaledLog = log10DecimalScaled value, precision
  decimalPowerFromLog scaledLog, exponent, precision, value.sign

negateDecimal = (value) ->
  sign: -value.sign
  units: value.units
  exponent: value.exponent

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
            score: decimalToStoredValue(parseDecimal(entry.score ? 0) ? zeroDecimal())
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
  nukeMatch = text.match /--\s*nuke\b(?:\s+([^\s]+))?/i
  forceMatch = text.match /--\s*force\b(?:\s+([^\s]+))?/i
  return null unless kindMatch or nukeMatch or forceMatch
  target = extractTaggedTarget message, state.botEmail, state.botName
  return null unless target

  if nukeMatch or (not kindMatch and forceMatch)
    exponentMatch = nukeMatch ? forceMatch
    return {
      kind: 'nuke'
      target
      force: true
      forceExponent: String(exponentMatch[1] ? DEFAULT_FORCE_EXPONENT)
    }

  rawKind = kindMatch[1].toLowerCase().replace(/\s+/g, '_')
  force = rawKind isnt 'really_bad' and Boolean(forceMatch)
  {
    kind: rawKind
    target
    force
    forceExponent: if force then String(forceMatch[1] ? DEFAULT_FORCE_EXPONENT) else null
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

  exponent = null
  if (forceExponent isnt null or kind is 'nuke') and kind in ['bad', 'good', 'nuke']
    unless /^\d+$/.test(String(forceExponent))
      return
        error: 'invalid_force_exponent'
        userId: target.userId
        displayName: existing.displayName
    exponent = BigInt(String(forceExponent))

  currentScore = parseDecimal(existing.score) ? zeroDecimal()
  if kind is 'nuke'
    newScoreValue = powerDecimalFromDecimal currentScore, exponent
    deltaValue = addDecimals newScoreValue, negateDecimal(currentScore)
  else if kind is 'really_bad'
    deltaValue = decimalFromNumber(-1000)
  else
    amount = Math.floor(randomFn() * 101)
    if exponent isnt null
      deltaValue = powerDecimal amount, exponent, (if kind is 'bad' then -1 else 1)
    else
      deltaValue = decimalFromNumber(if kind is 'bad' then -amount else amount)

  newScoreValue = addDecimals(currentScore, deltaValue) unless kind is 'nuke'
  delta = if exponent isnt null then decimalToScientific(deltaValue) else decimalToStoredValue(deltaValue)
  newScore = if exponent isnt null then decimalToScientific(newScoreValue) else decimalToStoredValue(newScoreValue)
  existing.score = newScore
  state.scores[target.userId] = existing

  event =
    blocked: false
    userId: target.userId
    displayName: existing.displayName
    kind: kind
    delta: delta
    newScore: newScore
    forceExponent: if exponent isnt null then exponent.toString() else null
    actorName: actorName
    timestamp: new Date().toISOString()

  state.history.unshift event
  state.history = state.history.slice 0, MAX_HISTORY_ITEMS
  saveSocialCreditState state, stateFile

  event

formatSocialCreditReply = (event) ->
  mention = if event.userId.startsWith('users/') then "<#{event.userId}>" else event.displayName
  if event.error is 'invalid_force_exponent'
    return "#{mention}: force exponent must be a non-negative integer."
  if event.kind is 'nuke'
    return "#{mention}'s current social credit was raised to the power of #{event.forceExponent}. (Change: #{event.delta}; Total: #{event.newScore})"
  if event.kind is 'really_bad'
    "-1000 Social Credit! 🚨 #{mention} is a REALLY bad boy (Total: #{event.newScore})"
  else if event.kind is 'good'
    "+#{event.delta} Social Credit! ✨ #{mention} is a good boy (Total: #{event.newScore})"
  else
    "#{event.delta} Social Credit! 🚨 #{mention} is a bad boy (Total: #{event.newScore})"

getSocialCreditLeaderboard = (stateFile = DEFAULT_STATE_FILE) ->
  state = loadSocialCreditState stateFile
  leaderboard = Object.values(state.scores).sort (a, b) ->
    scoreOrder = compareDecimals b.score, a.score
    if scoreOrder isnt 0 then scoreOrder else a.displayName.localeCompare(b.displayName)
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
