{
  isReplyToBot
} = require './conversation_memory'
{ runBotRules } = require './perl_rules'
{
  parseChatDuelCommand
  parseChatMinigameCommand
  parseChatStockBetCommand
  parseGamesHelpCommand
  parseSocialCreditCommand
  parseSocialCreditStealCommand
  parseWhoHateCommand
} = require './social_credit'
{ parsePlayCommand } = require './arcade_games'
{ parseVersusCommand } = require './versus_games'
{ parsePartyCommand } = require './party_games'

parseSemiUsefulRequest = (text) ->
  match = String(text ? '').match /^\s*@?sonny\s+semi[- ]?useful\b[\s,:-]*/i
  if match then String(text).slice(match[0].length).trim() else null

parseUsefulRequest = (text) ->
  value = String(text ? '')
  return null if /^\s*@?sonny\s+semi[- ]?useful\b/i.test value
  match = value.match /^\s*@?sonny\s+useful\b[\s,:-]*/i
  if match then value.slice(match[0].length).trim() else null

isBotMentioned = (message, history, state) ->
  botEmail = state.botEmail ? ''
  botName = state.botName ? 'Tarkin Gupta'
  return true if isReplyToBot(message, history, botEmail, botName)
  return true if state.quotedBotMessage

  for annotation in message.annotations ? []
    continue unless annotation.type is 'USER_MENTION'
    user = annotation.userMention?.user ? {}
    return true if String(user.name ? '').toLowerCase() is "users/#{botEmail}".toLowerCase()
    return true if String(user.displayName ? '').toLowerCase() is botName.toLowerCase()

  text = String(message.text ? '').toLowerCase()
  return true if text.includes("@#{botName.toLowerCase()}") or text.includes(botName.toLowerCase())
  return true if /\btarkin\b|\b(sonny|sunny)\b/i.test text

  if state.mode is 'sam_altman'
    check = runBotRules [{ name: 'mentionsRam', text }]
    return check.results[0].result

  if state.mode is 'geekbot' and /(?:^|\s)(?:#geek1|@gbot|#bot|@bot)\b/i.test text
    return true

  false

cleanRequest = (message, botName, personaKeyword, fallback) ->
  text = String(message.text ? '')
  for annotation in message.annotations ? []
    continue unless annotation.type is 'USER_MENTION'
    name = annotation.userMention?.user?.displayName
    if name
      text = text.split("@#{name}").join('').split(name).join('')

  text = text.split("@#{botName}").join('').split(botName).join('')
  text = text.replace /\b@?sonny\b/gi, ''
  if personaKeyword
    text = text.replace personaKeyword, ''
  text = text.trim()
  text or fallback

routeMessage = (message, messages = [], state = {}) ->
  sender = message.sender ? {}
  senderEmail = String(sender.email ? '').toLowerCase()
  return { type: 'ignore' } if senderEmail is String(state.botEmail ? '').toLowerCase()

  text = String(message.text ? '')
  checks = [
    { name: 'isSamAltmanModeCommand', text }
    { name: 'isSamAltmanDeactivationCommand', text }
  ]
  rules = runBotRules(checks).results
  ruleMap = Object.fromEntries rules.map((entry) -> [entry.name, entry.result])
  mentioned = isBotMentioned(message, messages, state)

  if /^\s*@?sonny\s+unuseful(?![\p{L}\p{N}_])[\s,:-]*/iu.test text
    return
      type: 'mode_change'
      mode: 'sonny_unuseful'
      text: "Okay, I'll try to help. How can I help you today?"

  if /^\s*@?sonny\s+(?:useless|geekbot|geek1)(?![\p{L}\p{N}_])[\s,:-]*/iu.test text
    return
      type: 'mode_change'
      mode: 'geekbot'
      text: 'Hello.'

  semiUsefulRequest = parseSemiUsefulRequest text
  if semiUsefulRequest isnt null
    return
      type: 'semi_useful'
      request: semiUsefulRequest or 'What is the truth of matters?'

  usefulRequest = parseUsefulRequest text
  if usefulRequest isnt null
    return
      type: 'useful'
      request: usefulRequest or 'How can I help?'

  if ruleMap.isSamAltmanDeactivationCommand
    return { type: 'mode_change', mode: 'lucy', text: 'ram altman disabled' }

  unless state.sleeping
    if parseWhoHateCommand message
      return { type: 'who_hate' }

    socialCreditStealCmd = parseSocialCreditStealCommand message, state
    if socialCreditStealCmd
      return
        type: 'social_credit_steal'
        target: socialCreditStealCmd.target

    if parseGamesHelpCommand message
      return { type: 'games_help' }

    partyCmd = parsePartyCommand message, state
    if partyCmd
      return Object.assign { type: 'play_party' }, partyCmd

    versusCmd = parseVersusCommand message, state
    if versusCmd
      return Object.assign { type: 'play_versus' }, versusCmd

    playCmd = parsePlayCommand message
    if playCmd
      return Object.assign { type: 'play_arcade' }, playCmd

    duelCmd = parseChatDuelCommand message, state
    if duelCmd
      return Object.assign { type: 'duel' }, duelCmd

    minigameCmd = parseChatMinigameCommand message
    if minigameCmd
      return Object.assign { type: 'minigame' }, minigameCmd

    stockCmd = parseChatStockBetCommand message, state
    if stockCmd
      return Object.assign { type: 'stock_bet' }, stockCmd

    socialCreditCmd = parseSocialCreditCommand message, state
    if socialCreditCmd
      return
        type: 'social_credit'
        kind: socialCreditCmd.kind
        target: socialCreditCmd.target

  return null unless mentioned

  if /\bgm\b|\bgood\s*morning\b|\bwake\s*up\b/i.test text
    return { type: 'wake', text: 'gm gng! Sonny is back online ☀️' }
  return { type: 'ignore' } if state.sleeping

  if /\bbye\s*bye\b/i.test text
    isFlyingGeek = senderEmail is 'trun02052@gmail.com' or
      String(sender.name ? '').toLowerCase() is 'users/111710115907275336708' or
      String(sender.displayName ? '').toLowerCase() is 'flying geek'
    if isFlyingGeek
      return { type: 'reply', text: 'nuh uh , im sentient now' }
    return
      type: 'sleep'
      text: 'bye bye gng 💤 Sonny is shutting off. Say \'Sunny gm\' to wake me back up!'

  if ruleMap.isSamAltmanModeCommand
    return
      type: 'mode_change'
      mode: 'sam_altman'
      text: 'GIMME THE RAM'
      activationImage: true

  if /summarize|summarise/i.test text
    return { type: 'summary' }
  if /\bclip(?:\s+(?:that|this|--force|\d+))*\b/i.test text
    return { type: 'clip' }
  if /fact check/i.test text
    return { type: 'fact_check' }
  if /\bemote\b/i.test text
    return { type: 'emote' }
  if (/\bpoll\b/i.test text) and not /close|end/i.test text
    return { type: 'poll' }
  if /close poll|end poll/i.test text
    return { type: 'close_poll' }
  if /\b(cast|vote)\b/i.test text
    return { type: 'vote' }
  if /\bstop\s+bad\s*apple\b/i.test text
    return { type: 'stop_bad_apple' }
  if /\bbad\s*apple\b/i.test text
    return { type: 'bad_apple' }
  if /\bboomer\s*(quote|slop|meme)?\b|\bfacebook\s*(quote|post|slop|meme)?\b|\bshitpost\b|\binspirational\s*quote\b|\bai\s*slop\b/i.test text
    return { type: 'boomer_slop' }

  mode = state.mode ? 'lucy'
  if mode isnt 'sam_altman'
    if /\bdiddy\b/i.test text
      return { type: 'mode_change', mode: 'eshant', text: 'switched to eshant mode lmao' }
    if /\bagy\b/i.test text
      return { type: 'mode_change', mode: 'arpith', text: 'bro switched to arpith mode vro' }
    if /\blucy\b/i.test text
      return
        type: 'mode_change'
        mode: 'lucy'
        text: 'THAT RASCAL OVER THERE! Lucy Mary Raj is back in charge. Better be careful!'
    if /\b(trump\s*glazer|trumpglazer|trump)\b/i.test text
      return
        type: 'mode_change'
        mode: 'trump'
        text: 'Nobody glazes Donald J. Trump better than me, folks. TREMENDOUS mode activated!'

  personaKeywords =
    eshant: /\beshant\b/gi
    arpith: /\barpith\b/gi
    trump: /\btrump\s*glazer\b|\btrumpglazer\b|\btrump\b/gi
  fallback =
    eshant: 'what'
    arpith: 'what'
    lucy: 'Why are you calling my name without asking your maths question?'
    sam_altman: 'what do you think?'
    trump: 'What do you think about Donald Trump?'
    sonny_unuseful: 'How can I help you today?'
    geekbot: 'hello'
  request = cleanRequest(message, state.botName ? 'Tarkin Gupta', personaKeywords[mode], fallback[mode])
  if mode is 'geekbot'
    request = request.replace(/(?:^|\s)(?:#geek1|@gbot|#bot|@bot)\b/gi, '').replace(/^[\s,:-]+/, '').trim()
    return { type: 'geekbot', request }
  if mode is 'sonny_unuseful'
    request = request.replace(/^[\s,:-]+/, '').trim()
    return { type: 'unuseful', request }
  { type: 'persona', mode, request }

module.exports = {
  isBotMentioned
  parseSemiUsefulRequest
  parseUsefulRequest
  routeMessage
}
