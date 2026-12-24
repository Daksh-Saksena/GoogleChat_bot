fsDefault = require 'node:fs'
os = require 'node:os'
path = require 'node:path'
{ buildQuotedReplyBody, formatConversationContext, isBotMessage, isReplyToBot } = require './conversation_memory'
{ formatPings } = require './chat_formatting'
{ handle_clip_request } = require './clip_service'
{ generateSummary, buildSummaryInput, formatSummaryMessage } = require './summary'
{ generatePersonaReply } = require './personas'
{ create_social_commands } = require './social_commands'
{
  MAX_SEARCH_MESSAGES
  run_sonny_unuseful_assistant
  run_semi_useful_assistant
  search_chat_messages
  run_useful_assistant
} = require './useful_mode'
{ generateBoomerSlopPost } = require './boomer_slop'
{
  MINIGAME_RULES_TEXT
  acceptFriendChallenge
  acceptStockBet
  applySocialCreditChange
  applySocialCreditSteal
  cancelFriendChallenge
  cancelStockBet
  createFriendChallenge
  createRpsChallenge
  createStockBet
  formatJailRemaining
  formatSocialCreditStealReply
  formatSocialCreditReply
  getDailyHatedMember
  getJailRemainingMs
  getSocialCreditLeaderboard
  playSocialCreditMinigame
  resolveSenderId
  settleStockBet
} = require './social_credit'
{ ARCADE_LIST_TEXT, createArcadeSession } = require './arcade_games'
{ createVersusMatch, markVersusDmStatus } = require './versus_games'
{ createPartyMatch, markPartyDmStatus } = require './party_games'
{ firstReplyMessage } = require './reply_formatting'
{ routeMessage } = require './message_router'

DEFAULT_SOURCE_SPACE = 'spaces/AAQAwjqNQNY'
DEFAULT_DESTINATION_SPACE = 'spaces/AAQAZRUbksc'
ALLOWED_MODES = new Set ['eshant', 'arpith', 'lucy', 'sam_altman', 'trump', 'sonny_unuseful', 'geekbot']
IMAGE_EXTENSIONS =
  'image/jpeg': '.jpg'
  'image/png': '.png'
  'image/gif': '.gif'
  'image/webp': '.webp'
  'image/bmp': '.bmp'
  'image/tiff': '.tif'
  'image/svg+xml': '.svg'
  'image/heic': '.heic'
  'image/heif': '.heif'
  'image/avif': '.avif'
  'image/x-icon': '.ico'
  'image/vnd.microsoft.icon': '.ico'

readFileOr = (fs, filename, fallback) ->
  try
    fs.readFileSync filename, 'utf8'
  catch error
    if error.code is 'ENOENT' then fallback else throw error

delay = (milliseconds) -> new Promise (resolve) -> setTimeout resolve, milliseconds

class BotRuntime
  constructor: (options = {}) ->
    @api = options.api
    @client = options.client
    @model = options.model ? process.env.OPENAI_MODEL ? 'gpt-4.1-mini'
    @sourceSpace = options.sourceSpace ? process.env.SOURCE_SPACE ? DEFAULT_SOURCE_SPACE
    @destinationSpace = options.destinationSpace ? process.env.DESTINATION_SPACE ? DEFAULT_DESTINATION_SPACE
    @botEmail = String(options.botEmail ? process.env.BOT_EMAIL ? 'tarkingupta@gmail.com').toLowerCase()
    @botName = options.botName ? process.env.BOT_NAME ? 'Tarkin Gupta'
    pollSeconds = Number(options.pollInterval ? process.env.POLL_INTERVAL ? 5)
    throw new TypeError('POLL_INTERVAL must be a positive number.') unless Number.isFinite(pollSeconds) and pollSeconds > 0
    @pollInterval = pollSeconds * 1000
    @stateDirectory = options.stateDirectory ? process.cwd()
    @sleepFile = options.sleepFile ? path.join(@stateDirectory, 'bot_sleep_state.txt')
    @modeFile = options.modeFile ? path.join(@stateDirectory, 'bot_persona_mode.txt')
    @pollFile = options.pollFile ? path.join(@stateDirectory, 'active_poll.json')
    @activationImage = options.activationImage ? path.join(@stateDirectory, 'a6Dr0X9_460s.jpg')
    @fs = options.fs ? fsDefault
    @fetch = options.fetch ? globalThis.fetch
    @random = options.random ? Math.random
    @logger = options.logger ? console
    @router = options.router ? routeMessage
    @lastSeenTime = null
    @stopRequested = false

    throw new TypeError('An API adapter client is required.') unless typeof @api?.request is 'function'
    throw new TypeError('An OpenAI Responses client is required.') unless typeof @client?.responses?.create is 'function'

    @social = create_social_commands
      client: @client
      model: @model
      get_latest_messages: (limit) => @getLatestMessages limit
      post_reply_to_source: (text, message) => @postReply text, message
      search_tenor_gif: (query) => @searchTenorGif query
      poll_storage_path: @pollFile
      fs: @fs
      bot_email: @botEmail
      bot_name: @botName

    @clipCallbacks =
      readMessage: (name) => @api.request 'get_message', { name }
      listMessages: (params) => @api.request 'list_messages', Object.assign({ parent: @sourceSpace }, params)
      uploadImage: (attachment) => @uploadClipImage attachment
      createDestinationMessage: (space, body) => @api.request 'create_message', { parent: space, body }
      replyToTrigger: (text, message) => @postReply text, message

  getLatestMessages: (limit = 20) ->
    messages = []
    seenTokens = new Set()
    pageToken = null
    while messages.length < limit
      params =
        parent: @sourceSpace
        pageSize: Math.min(limit - messages.length, 1000)
        orderBy: 'createTime desc'
      params.pageToken = pageToken if pageToken
      response = await @api.request 'list_messages', params
      pageMessages = response?.messages ? []
      messages.push ...pageMessages.slice(0, limit - messages.length)
      nextToken = response?.nextPageToken
      break unless nextToken and pageMessages.length and not seenTokens.has(nextToken)
      seenTokens.add nextToken
      pageToken = nextToken
    messages

  postReply: (text, sourceMessage) ->
    formatted = formatPings text
    body = buildQuotedReplyBody formatted, sourceMessage
    @api.request 'create_message',
      parent: @sourceSpace
      body: body

  postActivation: (text, sourceMessage) ->
    image = await @api.request 'upload_media',
      parent: @sourceSpace
      file_path: @activationImage
      filename: path.basename(@activationImage)
      content_type: 'image/jpeg'
    body = buildQuotedReplyBody formatPings(text), sourceMessage
    body.attachment = [image]
    @api.request 'create_message',
      parent: @sourceSpace
      body: body

  postSummary: (summary) ->
    @api.request 'create_message',
      parent: @destinationSpace
      body:
        text: formatSummaryMessage(summary)

  readMode: ->
    mode = readFileOr(@fs, @modeFile, 'lucy').trim().toLowerCase()
    if ALLOWED_MODES.has(mode) then mode else 'lucy'

  writeMode: (mode) ->
    throw new TypeError("Unsupported persona mode: #{mode}") unless ALLOWED_MODES.has mode
    @fs.writeFileSync @modeFile, mode, 'utf8'

  readSleeping: ->
    readFileOr(@fs, @sleepFile, 'awake').trim().toLowerCase() is 'sleeping'

  writeSleeping: (sleeping) ->
    value = if sleeping then 'sleeping' else 'awake'
    @fs.writeFileSync @sleepFile, value, 'utf8'

  findQuotedBotMessage: (message, history) ->
    quotedName = message.quotedMessageMetadata?.name
    return false unless quotedName
    existing = history.find (item) -> item.name is quotedName
    return isBotMessage(existing, @botEmail, @botName) if existing
    try
      quoted = await @api.request 'get_message', { name: quotedName }
      history.push quoted if quoted
      isBotMessage quoted, @botEmail, @botName
    catch error
      @logger.error "Could not inspect quoted Chat message #{quotedName}: #{error.message}"
      false

  findThreadHistory: (message, history) ->
    return history unless message.thread?.name
    return history if isReplyToBot(message, history, @botEmail, @botName)

    threadName = message.thread.name
    pageToken = null
    seenTokens = new Set()
    threadMessages = []
    try
      loop
        params =
          parent: @sourceSpace
          pageSize: 1000
          filter: "thread.name = \"#{threadName}\""
        params.pageToken = pageToken if pageToken
        response = await @api.request 'list_messages', params
        threadMessages.push ...(response?.messages ? [])
        nextToken = response?.nextPageToken
        break unless nextToken and not seenTokens.has(nextToken)
        seenTokens.add nextToken
        pageToken = nextToken
    catch error
      @logger.error "Could not inspect Google Chat thread #{threadName}: #{error.message}"
      return history
    seenNames = new Set((history.map (item) -> item.name).filter(Boolean))
    for item in threadMessages
      continue if item.name and seenNames.has(item.name)
      history.push item
      seenNames.add item.name if item.name
    history

  route: (message, messages) ->
    history = messages.slice()
    quotedBotMessage = await @findQuotedBotMessage message, history
    history = await @findThreadHistory message, history
    state =
      mode: @readMode()
      sleeping: @readSleeping()
      botEmail: @botEmail
      botName: @botName
      quotedBotMessage: quotedBotMessage
      random: @random
    @router message, history, state

  handleMessage: (message, messages) ->
    senderEmail = String(message.sender?.email ? '').toLowerCase()
    return if senderEmail is @botEmail
    action = await @route message, messages
    return unless action
    await @executeAction action, message, messages

  handleClip: (message) ->
    handle_clip_request message, @clipCallbacks,
      sourceSpace: @sourceSpace
      destinationSpace: @destinationSpace

  uploadClipImage: (attachment) ->
    contentName = String(attachment.contentName ? 'image').replace(/\\/g, '/').split('/').pop() or 'image'
    extension = path.extname(contentName)
    directory = @fs.mkdtempSync path.join(os.tmpdir(), 'sonny-clip-')
    filePath = path.join directory, "attachment#{extension}"
    try
      resourceName = attachment.attachmentDataRef?.resourceName
      driveFileId = attachment.driveDataRef?.driveFileId
      unless resourceName or driveFileId
        throw new Error('The image attachment must contain a supported Google media reference.')
      downloadParams = { file_path: filePath }
      if resourceName then downloadParams.resource_name = resourceName else downloadParams.drive_file_id = driveFileId
      downloaded = await @api.request 'download_media', downloadParams
      filename = contentName
      unless path.extname filename
        filename += IMAGE_EXTENSIONS[downloaded.content_type] ? ''
      @api.request 'upload_media',
        parent: @destinationSpace
        file_path: filePath
        filename: filename
        content_type: downloaded.content_type
    finally
      try
        @fs.unlinkSync filePath
      catch error
        throw error unless error.code is 'ENOENT'
      @fs.rmdirSync directory

  getContext: (message, messages) ->
    formatConversationContext messages.slice(), message, 20

  buildUsefulToolHandlers: (message) ->
    search_chat_history: ({ query }) =>
      unless typeof query is 'string' and query.trim() and query.length <= 200
        throw new TypeError('A chat-history search query must be text with 1 to 200 characters.')
      recent = await @getLatestMessages MAX_SEARCH_MESSAGES
      search_chat_messages recent, query, 5

    post_chat_message: ({ text }) =>
      unless typeof text is 'string' and text.trim() and text.length <= 4000
        throw new TypeError('The message to post must contain 1 to 4000 characters.')
      result = await @postReply text.trim(), message
      "Message posted as #{result?.name} in the source space."

    create_poll: ({ question, options }) =>
      senderName = message.sender?.displayName ? 'Someone'
      @social.create_poll question, options, senderName, message

    clip_recent_messages: ({ count }) =>
      unless Number.isInteger(count) and count >= 1 and count <= 25
        throw new TypeError('Clip count must be between 1 and 25.')
      trigger = Object.assign {}, message, { text: "Sonny clip that #{count}" }
      await @handleClip trigger
      "Started clipping #{count} recent messages in the background."

    summarize_recent_chat: (arguments_) =>
      throw new TypeError('The summarize action does not accept arguments.') if Object.keys(arguments_ ? {}).length
      recent = await @getLatestMessages 50
      conversation = buildSummaryInput recent.reverse()
      throw new Error('There are no recent messages to summarize.') unless conversation
      result = await @postSummary await generateSummary(@client, @model, conversation)
      "Recent chat summary posted as #{result?.name} to the destination space."

  executeAction: (action, message, messages) ->
    jailedActions = ['social_credit', 'social_credit_steal', 'play_arcade', 'play_versus', 'play_party', 'minigame', 'duel', 'stock_bet']
    if action?.type in jailedActions
      senderName = message?.sender?.displayName ? 'Someone'
      senderId = resolveSenderId(message?.sender) ? "name:#{senderName.toLowerCase()}"
      remJail = getJailRemainingMs senderId
      if remJail > 0
        mention = if senderId.startsWith('users/') then "<#{senderId}>" else senderName
        await @postReply "⛓️ #{mention} is in JAIL for getting caught stealing 3 times in a row! You can't do anything for another #{formatJailRemaining(remJail)}.", message
        return

    switch action.type
      when 'ignore' then return
      when 'reply' then await @postReply action.text, message
      when 'wake'
        @writeSleeping false
        await @postReply action.text, message
      when 'sleep'
        @writeSleeping true
        await @postReply action.text, message
      when 'mode_change'
        @writeMode action.mode
        if action.activationImage
          await @postActivation action.text, message
        else
          await @postReply action.text, message
      when 'summary'
        recent = await @getLatestMessages 50
        conversation = buildSummaryInput recent.reverse()
        summary = await generateSummary @client, @model, conversation
        await @postSummary summary
      when 'clip'
        @handleClip(message).catch (error) =>
          @logger.error "Clip handling failed: #{error.message}"
        return
      when 'fact_check' then await @social.handle_fact_check_request message
      when 'emote' then await @social.handle_emote_request message
      when 'poll' then await @social.handle_poll_request message
      when 'vote' then await @social.handle_vote_request message
      when 'close_poll' then await @social.handle_close_poll_request message
      when 'boomer_slop'
        text = await generateBoomerSlopPost @client, @model, (query) => @searchTenorGif(query)
        await @postReply text, message
      when 'stop_bad_apple'
        if @badAppleCancel
          @badAppleCancel()
          @badAppleCancel = null
          await @postReply '🍎 Stopped Bad Apple!!', message
        else
          await @postReply 'Bad Apple isn\'t playing right now.', message
      when 'bad_apple'
        @startBadApple(message).catch (error) =>
          @logger.error "Bad Apple playback failed: #{error.message}"
        return
      when 'social_credit'
        actorName = message.sender?.displayName ? 'Someone'
        event = applySocialCreditChange action.target, action.kind, actorName, @random
        await @postReply formatSocialCreditReply(event), message
      when 'social_credit_steal'
        event = applySocialCreditSteal message.sender, action.target, @random
        await @postReply formatSocialCreditStealReply(event), message
      when 'games_help'
        await @postReply "#{MINIGAME_RULES_TEXT}\n\n#{ARCADE_LIST_TEXT}\n\n⚔️ *1v1 LIVE INTERACTIVE ARENA*: Tag a friend with `@Friend play <game> <wager>` (e.g. `@Arpith play plinko 500`, `@Ayush play poker 500`, `@Arpith play penalty 100`) to play head-to-head / side-by-side live!", message
      when 'play_party'
        senderName = message.sender?.displayName ? 'Someone'
        userId = resolveSenderId(message.sender) ? "name:#{senderName.toLowerCase()}"
        try
          match = createPartyMatch
            p1: { userId, displayName: senderName }
            p2: action.targets[0]
            p3: action.targets[1]
            game: action.game
            wager: action.wager
          baseUrl = process.env.PUBLIC_URL ? 'https://tarkin-gupta-summarybot.onrender.com'
          spectateLink = "#{baseUrl}/party/#{match.id}"

          tryDm = (u, link) =>
            return false unless String(u.userId ? '').startsWith('users/')
            try
              await @api.request 'send_direct_message',
                user_id: u.userId
                body:
                  text: "#{match.emoji} 🎉 Your private 3-Player **#{match.gameName}** link (Wager: #{match.wager} Social Credit, Winner takes +#{match.wager * 2}!):\n#{link}\n(Don't share — locked to your seat!)"
              true
            catch error
              false

          p1Ok = await tryDm match.p1, "#{baseUrl}/party/#{match.id}?token=#{match.tokens.p1}"
          p2Ok = await tryDm match.p2, "#{baseUrl}/party/#{match.id}?token=#{match.tokens.p2}"
          p3Ok = await tryDm match.p3, "#{baseUrl}/party/#{match.id}?token=#{match.tokens.p3}"
          markPartyDmStatus match.id, { p1: p1Ok, p2: p2Ok, p3: p3Ok }

          fmtM = (u) -> if String(u.userId ? '').startsWith('users/') then "<#{u.userId}>" else u.displayName
          noDm = []
          noDm.push fmtM(match.p1) unless p1Ok
          noDm.push fmtM(match.p2) unless p2Ok
          noDm.push fmtM(match.p3) unless p3Ok
          dmNote =
            if noDm.length is 0 then "📩 Private links DM'd to all 3 players!"
            else "📩 DM sent! (#{noDm.join(', ')}: open a DM with Tarkin Gupta once for private links — for now claim your seat on the link.)"
          await @postReply "#{match.emoji} 🎉 **3-PLAYER #{match.gameName.toUpperCase()}**: #{fmtM(match.p1)} vs #{fmtM(match.p2)} vs #{fmtM(match.p3)} for #{match.wager} Social Credit (Winner takes +#{match.wager * 2}!)!\n👀 Watch live (Spectate): #{spectateLink}\n#{dmNote}", message
        catch error
          await @postReply error.message, message
      when 'play_versus'
        senderName = message.sender?.displayName ? 'Someone'
        userId = resolveSenderId(message.sender) ? "name:#{senderName.toLowerCase()}"
        try
          match = createVersusMatch
            challengerId: userId
            challengerName: senderName
            opponentId: action.target.userId
            opponentName: action.target.displayName
            game: action.game
            wager: action.wager
          baseUrl = process.env.PUBLIC_URL ? 'https://tarkin-gupta-summarybot.onrender.com'
          p1Link = "#{baseUrl}/versus/#{match.id}?token=#{match.p1Token}"
          p2Link = "#{baseUrl}/versus/#{match.id}?token=#{match.p2Token}"
          spectateLink = "#{baseUrl}/versus/#{match.id}"

          tryDm = (targetUserId, opponentName, link) =>
            return false unless String(targetUserId ? '').startsWith('users/')
            try
              await @api.request 'send_direct_message',
                user_id: targetUserId
                body:
                  text: "#{match.emoji} ⚔️ Your private 1v1 **#{match.gameName}** link vs #{opponentName} (Wager: #{match.wager} Social Credit):\n#{link}\n(Don't share this link — it's locked to your seat!)"
              true
            catch error
              false

          p1DmOk = await tryDm userId, match.p2.displayName, p1Link
          p2DmOk = await tryDm action.target.userId, match.p1.displayName, p2Link
          markVersusDmStatus match.id, { p1: p1DmOk, p2: p2DmOk }

          cMention = if userId.startsWith('users/') then "<#{userId}>" else senderName
          oMention = if action.target.userId.startsWith('users/') then "<#{action.target.userId}>" else action.target.displayName
          dmNotes = []
          dmNotes.push "#{cMention}" unless p1DmOk
          dmNotes.push "#{oMention}" unless p2DmOk
          dmSuffix =
            if dmNotes.length is 0
              "📩 Private player links were DM'd to both players!"
            else
              "📩 DM sent! (#{dmNotes.join(' & ')}: open a DM with Tarkin Gupta once to get private links — for now you can claim your seat on the arena link.)"
          await @postReply "#{match.emoji} ⚔️ #{cMention} challenged #{oMention} to 1v1 **#{match.gameName}** for #{match.wager} Social Credit!\n👀 Watch live (Spectate): #{spectateLink}\n#{dmSuffix}", message
        catch error
          await @postReply error.message, message
      when 'play_arcade'
        senderName = message.sender?.displayName ? 'Someone'
        userId = resolveSenderId(message.sender) ? "name:#{senderName.toLowerCase()}"
        try
          session = createArcadeSession { userId, displayName: senderName, game: action.game, wager: action.wager }
          baseUrl = process.env.PUBLIC_URL ? 'https://tarkin-gupta-summarybot.onrender.com'
          mention = if userId.startsWith('users/') then "<#{userId}>" else senderName
          await @postReply "#{session.emoji} #{mention} started **#{session.gameName}** for #{session.wager} Social Credit! Play your round here: #{baseUrl}/play/#{session.id}", message
        catch error
          await @postReply error.message, message
      when 'minigame'
        senderName = message.sender?.displayName ? 'Someone'
        userId = resolveSenderId(message.sender) ? "name:#{senderName.toLowerCase()}"
        try
          event = playSocialCreditMinigame { userId, displayName: senderName, game: action.game, choice: action.choice, wager: action.wager }, @random
          mention = if userId.startsWith('users/') then "<#{userId}>" else senderName
          await @postReply "🎮 #{mention}: #{event.detail} (Total: #{event.newScore})", message
        catch error
          await @postReply error.message, message
      when 'duel'
        senderName = message.sender?.displayName ? 'Someone'
        userId = resolveSenderId(message.sender) ? "name:#{senderName.toLowerCase()}"
        try
          if action.action is 'create'
            challenge = createFriendChallenge { challengerId: userId, challengerName: senderName, opponentId: action.target.userId, opponentName: action.target.displayName, wager: action.wager, game: action.game ? 'duel' }
            label = if challenge.game and challenge.game isnt 'duel' then challenge.game.replace('_', ' ').toUpperCase() else 'DUEL'
            await @postReply "⚔️ <#{userId}> challenged <#{action.target.userId}> to **#{label}** for #{challenge.wager} Social Credit! Say `accept duel` or `decline duel`.", message
          else if action.action is 'create_rps'
            challenge = createRpsChallenge { challengerId: userId, challengerName: senderName, opponentId: action.target.userId, opponentName: action.target.displayName, wager: action.wager }
            baseUrl = process.env.PUBLIC_URL ? 'https://tarkin-gupta-summarybot.onrender.com'
            await @postReply "✂️ <#{userId}> challenged <#{action.target.userId}> to secret RPS for #{challenge.wager} Social Credit! Lock in your moves privately here: #{baseUrl}/rps/#{challenge.id}", message
          else if action.action is 'accept'
            { challenges } = getSocialCreditLeaderboard()
            mine = challenges.find((c) -> c.type isnt 'rps' and c.opponentId is userId) ? challenges.find((c) -> c.type isnt 'rps')
            throw new Error 'No open duel to accept.' unless mine
            r = acceptFriendChallenge mine.id, @random
            await @postReply "⚔️ #{r.gameLabel}: #{r.challenge.challengerName} (#{r.challengerRoll}) vs #{r.challenge.opponentName} (#{r.opponentRoll})! #{r.winnerName} won +#{r.wager} Social Credit! (Total: #{r.winnerScore})", message
          else
            { challenges } = getSocialCreditLeaderboard()
            mine = challenges.find((c) -> c.opponentId is userId or c.challengerId is userId) ? challenges[0]
            throw new Error 'No open duel to decline.' unless mine
            cancelFriendChallenge mine.id
            await @postReply '⚔️ Duel cancelled.', message
        catch error
          await @postReply error.message, message
      when 'stock_bet'
        senderName = message.sender?.displayName ? 'Someone'
        userId = resolveSenderId(message.sender) ? "name:#{senderName.toLowerCase()}"
        try
          if action.action is 'create'
            bet = await createStockBet { creatorId: userId, creatorName: senderName, opponentId: action.target.userId, opponentName: action.target.displayName, ticker: action.ticker, direction: action.direction, wager: action.wager, durationMinutes: action.durationMinutes }, @fetch
            oppDir = if bet.direction is 'up' then 'DOWN' else 'UP'
            await @postReply "📈 <#{userId}> bet <#{action.target.userId}> #{bet.wager} pts that #{bet.symbol} goes #{bet.direction.toUpperCase()} (from #{bet.startPrice} #{bet.currency}, #{bet.durationMinutes}m). <#{action.target.userId}> (#{oppDir}), say `accept bet` or `cancel bet`!", message
          else if action.action is 'accept'
            { stockBets } = getSocialCreditLeaderboard()
            openBet = stockBets.find((b) -> b.status is 'open' and b.opponentId is userId) ? stockBets.find((b) -> b.status is 'open')
            throw new Error 'No open stock bet to accept.' unless openBet
            bet = await acceptStockBet openBet.id, @fetch
            await @postReply "📈 Locked in! #{bet.symbol} @ #{bet.startPrice} #{bet.currency} for #{bet.durationMinutes}m. Say `settle bet` when time is up!", message
          else if action.action is 'settle'
            { stockBets } = getSocialCreditLeaderboard()
            activeBet = stockBets.find((b) -> b.status is 'active')
            throw new Error 'No active stock bet to settle.' unless activeBet
            r = await settleStockBet activeBet.id, @fetch
            if r.draw
              await @postReply "📈 #{r.bet.symbol} stayed flat at #{r.endPrice} — Draw!", message
            else
              await @postReply "📈 #{r.bet.symbol}: #{r.bet.startPrice} -> #{r.endPrice}! #{r.winnerName} won +#{r.wager} Social Credit!", message
          else
            { stockBets } = getSocialCreditLeaderboard()
            openBet = stockBets.find((b) -> b.status is 'open')
            throw new Error 'No open stock bet to cancel.' unless openBet
            cancelStockBet openBet.id
            await @postReply '📈 Stock bet cancelled.', message
        catch error
          await @postReply error.message, message
      when 'who_hate'
        hated = getDailyHatedMember()
        await @postReply "Today I irrationally hate <#{hated.userId}>. 😒", message
      when 'semi_useful'
        [context, sender] = @getContext message, messages
        prompt = "Query from #{sender}: #{action.request}\n\nRecent group context:\n#{context}"
        answer = await run_semi_useful_assistant @client, @model, prompt
        await @postReply answer, message
      when 'unuseful'
        answer = await run_sonny_unuseful_assistant @client, action.request
        await @postReply answer, message
      when 'geekbot'
        rawText = String(message?.text ? '')
        req = String(action.request ? '').trim()
        reply =
          if /\brate\s*limit|stress\s*test|durability\s*test|order\s*66\b/i.test "#{rawText} #{req}"
            'I do not have the authority or permission to grant requests to test, probe, or stress-test rate limits on this service or its underlying infrastructure.'
          else if /\barush|flying\s*geek|replace/i.test "#{rawText} #{req}"
            "No, I am not a replacement for Arush Gupta. I am Gemini, a large language model created by Google. I'm an AI assistant designed to help with information, coding, writing, and various other tasks, but I don't replace anyone."
          else if /^\s*(?:#bot|@bot)\s*$/i.test rawText
            'Hello.'
          else if /^\s*(?:hi|hello|helo|hey)\b/i.test req
            if @random() < 0.5 then 'Hello.' else 'Hello! How can I help you today? Got a tech question, coding problem, or something else on your mind?'
          else
            roll = @random()
            if roll < 0.25
              '[object Object]'
            else if roll < 0.50
              'Error generating content. Model is likely unaware right now'
            else if roll < 0.72
              'Hello.'
            else if roll < 0.82
              'bot is not ready yet..'
            else
              try
                resp = await @client.responses.create
                  model: 'gpt-4o-mini'
                  instructions: 'You are #geek1, a crude level-0 test run of a generic corporate Google Gemini chatbot made by Flying Geek. Start with overly enthusiastic corporate filler like "Grab your favorite caffeinated beverage and strap in," or "Roughly speaking:" and give a needlessly formal 2-3 sentence answer.'
                  input: req or 'what is life?'
                resp?.output_text?.trim() or '[object Object]'
              catch
                'Error generating content. Model is likely unaware right now'
        await @postReply reply, message
      when 'useful'
        [context, sender] = @getContext message, messages
        prompt = "Request from #{sender}: #{action.request}\n\nRecent group context:\n#{context}"
        answer = await run_useful_assistant(
          @client,
          @model,
          prompt,
          @buildUsefulToolHandlers(message)
        )
        await @postReply answer, message
      when 'persona'
        mode = action.mode
        if mode isnt 'sam_altman' and Math.floor(@random() * 20) is 0
          text = await generateBoomerSlopPost @client, @model, (query) => @searchTenorGif(query)
          await @postReply text, message
          return
        [context, sender] = @getContext message, messages
        hated = getDailyHatedMember()
        replies = await generatePersonaReply @client, @model, mode, action.request, sender, context, hated.displayName
        first = firstReplyMessage replies
        await @postReply first, message if first
      else
        throw new Error("Unsupported bot action: #{action.type}")

  searchTenorGif: (query) ->
    return null unless typeof @fetch is 'function'
    try
      url = "https://tenor.com/search/#{encodeURIComponent(query)}-gifs"
      response = await @fetch url,
        headers:
          'User-Agent': 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36'
        signal: AbortSignal.timeout(5000)
      throw new Error("HTTP #{response.status}.") unless response.ok
      html = await response.text()
      matches = Array.from(html.matchAll(/href="(\/view\/[^"]+-gif-\d+)"/g), (match) -> match[1])
      unique = Array.from(new Set(matches)).slice(0, 8)
      if unique.length then "https://tenor.com#{unique[Math.floor(@random() * unique.length)]}" else null
    catch error
      @logger.error "Tenor search failed: #{error.message}"
      null

  initialize: ->
    initial = await @getLatestMessages 1
    @lastSeenTime = if initial[0]?.createTime then Date.parse(initial[0].createTime) else -Infinity

  pollOnce: ->
    messages = await @getLatestMessages 20
    messages.reverse()
    for message in messages
      continue unless message.createTime
      messageTime = Date.parse message.createTime
      throw new Error("Invalid Google Chat message timestamp: #{message.createTime}") if Number.isNaN messageTime
      continue if messageTime <= @lastSeenTime
      @lastSeenTime = messageTime
      try
        await @handleMessage message, messages
      catch error
        @logger.error "Failed to process Google Chat message #{message.name ? 'unknown'}: #{error.message}"
    messages

  run: ->
    await @initialize() if @lastSeenTime is null
    while not @stopRequested
      try
        await @pollOnce()
      catch error
        @logger.error "Error while checking Google Chat messages: #{error.message}"
      await delay @pollInterval

  stop: ->
    @stopRequested = true
    if @badAppleCancel
      @badAppleCancel()
      @badAppleCancel = null

  startBadApple: (message) ->
    framesPath = path.resolve 'data', 'bad_apple_frames.json'
    unless @fs.existsSync framesPath
      await @postReply '🍎 Bad Apple frames not found on server!', message
      return
    frames = JSON.parse @fs.readFileSync(framesPath, 'utf8')
    return unless Array.isArray(frames) and frames.length > 0

    if @badAppleCancel
      @badAppleCancel()
      @badAppleCancel = null

    cancelled = false
    @badAppleCancel = -> cancelled = true

    fmtFrame = (idx, total, frame, note = '') ->
      "🍎 *Bad Apple!!* (1 FPS • #{idx + 1}/#{total})#{note}\n```\n#{frame}\n```"

    first = await @postReply fmtFrame(0, frames.length, frames[0], ' — say `Sonny stop bad apple` to stop'), message
    msgName = first?.name
    unless msgName
      @badAppleCancel = null
      return

    i = 1
    while i < frames.length and not cancelled and not @stopRequested
      await delay 1000
      break if cancelled or @stopRequested
      try
        await @api.request 'update_message',
          name: msgName
          updateMask: 'text'
          body: { text: fmtFrame(i, frames.length, frames[i], ' — say `Sonny stop bad apple` to stop') }
      catch error
        @logger.error "Bad Apple update failed: #{error.message}"
        await @postReply "🍎 Stopped Bad Apple (could not edit message in-place: #{error.message})", message
        @badAppleCancel = null
        return
      i += 1

    if not cancelled and not @stopRequested
      await @api.request('update_message', {
        name: msgName
        updateMask: 'text'
        body: { text: '🍎 *Bad Apple!!* — FINISHED! 🎬' }
      }).catch -> null
    @badAppleCancel = null if @badAppleCancel

module.exports = { BotRuntime, DEFAULT_SOURCE_SPACE, DEFAULT_DESTINATION_SPACE }
