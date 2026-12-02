fsDefault = require 'node:fs'

FACT_CHECK_PROMPT = """You are a rigorous, witty fact-checker for a high school group chat.
Analyze the factual claim made in the recent 2-3 messages provided.
Determine if the claim is TRUE or FALSE:
- If the statement is false, a lie, fake news, or total cap:
  set is_true = false, identify who made the false claim in liar_name, and provide a 2-4 word search query for a dramatic liar/cap/busted reaction GIF (e.g. 'caught in 4k', 'you sit on a throne of lies', 'stop the cap', 'liar liar').
- If the statement is accurate, true, or harmless casual banter/greeting:
  set is_true = true, set liar_name = "", and provide a 2-4 word search query for an approving/nodding/fact reaction GIF (e.g. 'facts nodding', 'leonardo dicaprio cheers', 'approved nod').

Return ONLY a JSON object:
{"is_true": boolean, "liar_name": string, "gif_query": string}"""

EMOTE_PROMPT = """
You are an 14-year-old internet degenerate immersed in TikTok brainrot, Instagram reels shitposting, cursed memes, and Gen Alpha culture.
ABSOLUTELY NO MILLENNIAL HUMOR. NO Minions, NO Friends/Office sitcom clips, NO generic cartoon smirks, NO boring reaction faces.

Your job is to match the recent conversation to a RAW BRAINROT / UNHINGED reaction meme.
Categories of memes to draw from:
- True Brainrot & Streamer rage: "caseoh rage screaming", "ishowspeed barking", "subway surfers gameplay", "family guy clip funny moments", "kai cenat screaming", "skibidi toilet bop", "mewing jawline bye bye", "mogging smile"
- Existential dread & dark shitposts: "kurt angle 1000 yard stare", "low tier god lightning", "walt collapses to the ground", "homelander blank stare mirror", "patrick bateman phonk walk", "spinning skull disintegrating in fire", "willem dafoe looking up sky", "spongebob burning paper"
- Cursed & surreal internet garbage: "oiia oiia spinning cat", "cursed cat screaming at 3am", "indian serial dramatic zoom shock", "stare into camera awkward silence", "metal pipe falling sound", "shaking hamster scared"

Output ONLY the exact 2 to 4 word search query (e.g. "caseoh rage screaming" or "kurt angle staring" or "walt collapses ground" or "low tier god lightning").
Do NOT write any quotes, punctuation, or explanation.
"""

POLL_PROMPT = """
Extract the poll title/question and the options from the user's message.
Respond ONLY with a JSON object in this format:
{
  "question": "Clear, concise poll question?",
  "options": ["Option 1", "Option 2"]
}
If options are not explicitly stated, generate standard sensible choices (e.g. ["Yes", "No"]).
Limit options to between 2 and 6 choices.
Output NOTHING else except valid JSON.
"""

YES_GIF = 'https://tenor.com/view/nod-yes-agree-thumbs-up-gif-20597148'
LIAR_GIF = 'https://tenor.com/view/liar-liar-pants-on-fire-throne-of-lies-elf-gif-19760777'
EMOTE_GIF = 'https://tenor.com/view/ram-kapoor-shocked-shocker-indian-serial-drama-dramatic-shock-value-gif-14742098796951955312'
NUMBER_EMOJIS = ['1️⃣', '2️⃣', '3️⃣', '4️⃣', '5️⃣', '6️⃣', '7️⃣', '8️⃣', '9️⃣', '🔟']

is_fact_check_request = (message) ->
  String(message?.text ? '').toLowerCase().includes('fact check')

is_emote_request = (message) ->
  String(message?.text ? '').toLowerCase().includes('emote')

is_poll_request = (message) ->
  text = String(message?.text ? '').toLowerCase()
  text.includes('poll') and not text.includes('close') and not text.includes('end')

is_vote_request = (message) ->
  /\b(cast|vote)\b/i.test(String(message?.text ? ''))

is_close_poll_request = (message) ->
  text = String(message?.text ? '').toLowerCase()
  text.includes('close poll') or text.includes('end poll')

parseModelJson = (text, label) ->
  throw new TypeError("#{label} response must be text.") unless typeof text is 'string'
  cleaned = text.trim()
  if cleaned.startsWith('```')
    cleaned = cleaned.replace(/^```(?:json)?\s*/i, '').replace(/\s*```$/, '')
  try
    data = JSON.parse(cleaned)
  catch error
    throw new Error("#{label} response was not valid JSON: #{error.message}")
  unless data and typeof data is 'object' and not Array.isArray(data)
    throw new TypeError("#{label} response must be a JSON object.")
  data

validateFactCheck = (data) ->
  unless typeof data.is_true is 'boolean'
    throw new TypeError('Fact check response is missing a boolean is_true.')
  unless typeof data.liar_name is 'string'
    throw new TypeError('Fact check response is missing a string liar_name.')
  unless typeof data.gif_query is 'string'
    throw new TypeError('Fact check response is missing a string gif_query.')
  data

validatePoll = (data) ->
  unless typeof data.question is 'string' and data.question.trim()
    throw new TypeError('Poll response must include a non-empty question.')
  unless Array.isArray(data.options) and data.options.length >= 2 and data.options.length <= 6
    throw new TypeError('Poll response must include between 2 and 6 options.')
  unless data.options.every((option) -> typeof option is 'string' and option.trim())
    throw new TypeError('Poll response options must all be non-empty strings.')
  data

create_social_commands = ({
  client
  model
  get_latest_messages
  post_reply_to_source
  search_tenor_gif
  poll_storage_path = 'active_poll.json'
  fs = fsDefault
  bot_email = 'tarkingupta@gmail.com'
  bot_name = 'Tarkin Gupta'
  now = -> new Date()
} = {}) ->
  requiredDependencies = { client, model, get_latest_messages, post_reply_to_source, search_tenor_gif }
  for name, dependency of requiredDependencies
    throw new TypeError("#{name} dependency is required.") unless dependency?
  unless typeof client.responses?.create is 'function'
    throw new TypeError('client must provide responses.create.')
  for name in ['get_latest_messages', 'post_reply_to_source', 'search_tenor_gif']
    throw new TypeError("#{name} dependency must be a function.") unless typeof requiredDependencies[name] is 'function'

  post = (text, sourceMessage) -> post_reply_to_source(text, sourceMessage)
  getSender = (message) -> message.sender or {}
  getRecentConversation = (triggerMessage, messages, limit, skipFactCommands = false, takeLast = true) ->
    triggerName = triggerMessage.name
    output = []
    for message in messages
      continue if message.name is triggerName
      text = String(message.text ? '').trim()
      continue unless text
      sender = getSender(message)
      continue if String(sender.email ? '').toLowerCase() is bot_email.toLowerCase()
      continue if skipFactCommands and is_fact_check_request(message)
      output.push "#{sender.displayName or 'Unknown'}: #{text}"
    if takeLast then output.slice(-limit) else output.slice(0, limit)

  read_poll = ->
    return null unless fs.existsSync(poll_storage_path)
    JSON.parse(fs.readFileSync(poll_storage_path, 'utf8'))

  save_poll = (poll) ->
    fs.writeFileSync(poll_storage_path, JSON.stringify(poll, null, 2), 'utf8')
    true

  clear_poll = ->
    fs.unlinkSync(poll_storage_path) if fs.existsSync(poll_storage_path)

  generate_poll_data = (prompt) ->
    response = await client.responses.create
      model: model
      instructions: POLL_PROMPT
      input: prompt
    validatePoll(parseModelJson(response.output_text, 'Poll'))

  create_active_poll = (question, options, senderName, sourceMessage) ->
    poll =
      question: question
      creator: senderName
      options: options
      votes: {}
      created_at: now().toISOString()
    save_poll(poll)
    lines = [
      "📊 *POLL: #{question}*"
      "_Created by #{senderName}_\n"
    ]
    for option, index in options
      emoji = NUMBER_EMOJIS[index] ? "#{index + 1}."
      lines.push "#{emoji} #{option}  `(0 votes)`"
    lines.push "\n_To vote, mention me:_ `@Tarkin Gupta cast 1` _or_ `@Tarkin Gupta vote Yes`"
    lines.push '_To close & announce results:_ `@Tarkin Gupta close poll`'
    resultName = await post(lines.join('\n'), sourceMessage)
    "Poll created and posted as #{resultName}."

  create_poll = (question, options, senderName, sourceMessage) ->
    data = validatePoll { question, options }
    cleanQuestion = data.question.trim()
    cleanOptions = data.options.map (option) -> option.trim()
    throw new Error('Poll question cannot exceed 300 characters.') if cleanQuestion.length > 300
    throw new Error('Poll options cannot exceed 100 characters.') if cleanOptions.some (option) -> option.length > 100
    create_active_poll cleanQuestion, cleanOptions, senderName, sourceMessage

  handle_fact_check_request = (triggerMessage) ->
    messages = await get_latest_messages(15)
    recentMessages = getRecentConversation(triggerMessage, messages, 3, true, false)
    unless recentMessages.length
      await post("YES\n#{YES_GIF}", triggerMessage)
      return
    conversationContext = recentMessages.reverse().join('\n')
    response = await client.responses.create
      model: model
      instructions: FACT_CHECK_PROMPT
      input: conversationContext
    data = validateFactCheck(parseModelJson(response.output_text, 'Fact check'))
    liarName = data.liar_name.trim()
    if data.is_true
      gifUrl = await search_tenor_gif(data.gif_query or 'approved nod') or YES_GIF
      reply = "YES\n#{gifUrl}"
    else
      liarName = 'SOMEONE' unless liarName
      gifUrl = await search_tenor_gif(data.gif_query or 'stop the cap liar') or LIAR_GIF
      reply = "NO #{liarName.toUpperCase()} IS A LIAR\n#{gifUrl}"
    await post(reply, triggerMessage)

  handle_emote_request = (triggerMessage) ->
    messages = await get_latest_messages(30)
    conversation = getRecentConversation(triggerMessage, messages.reverse(), 20).join('\n')
    conversation = 'awkward silence crickets' unless conversation
    response = await client.responses.create
      model: model
      instructions: EMOTE_PROMPT
      input: conversation
    query = response.output_text.trim().replace(/[".']/g, '')
    gifUrl = await search_tenor_gif(query)
    unless gifUrl
      gifUrl = await search_tenor_gif('shocked dramatic reaction') or EMOTE_GIF
    await post(gifUrl, triggerMessage)

  handle_poll_request = (triggerMessage) ->
    sender = getSender(triggerMessage)
    senderName = sender.displayName or sender.name or 'Someone'
    cleanedText = String(triggerMessage.text ? '')
    for annotation in triggerMessage.annotations or []
      if annotation.type is 'USER_MENTION'
        name = annotation.userMention?.user?.displayName or ''
        if name
          cleanedText = cleanedText.replaceAll("@#{name}", '').replaceAll(name, '')
    cleanedText = cleanedText.replaceAll("@#{bot_name}", '').replaceAll(bot_name, '').trim()
    pollData = await generate_poll_data(cleanedText)
    await create_active_poll(pollData.question, pollData.options, senderName, triggerMessage)

  handle_vote_request = (triggerMessage) ->
    poll = read_poll()
    unless poll
      await post('There is no active poll right now! Start one with `@Tarkin Gupta make a poll ...`', triggerMessage)
      return
    sender = getSender(triggerMessage)
    senderId = sender.name or sender.displayName or 'Someone'
    senderDisplay = sender.displayName or 'Voter'
    rawText = String(triggerMessage.text ? '').toLowerCase()
    options = poll.options or []
    chosenIndex = null
    numMatch = rawText.match(/\b(cast|vote)\s+(\d+)\b/)
    if numMatch
      index = Number(numMatch[2]) - 1
      chosenIndex = index if index >= 0 and index < options.length
    if chosenIndex is null
      for option, index in options
        if rawText.includes(option.toLowerCase())
          chosenIndex = index
          break
    unless chosenIndex?
      optionList = options.map((option, index) -> "#{index + 1}. #{option}").join(', ')
      await post("@#{senderDisplay} Please specify a valid option number or name! Options are: #{optionList}", triggerMessage)
      return
    poll.votes ?= {}
    poll.votes[senderId] = chosenIndex
    save_poll(poll)
    tally = Array(options.length).fill(0)
    tally[index] += 1 for voter, index of poll.votes when index >= 0 and index < tally.length
    totalVotes = Object.keys(poll.votes).length
    lines = [
      "🗳️ *Vote recorded from #{senderDisplay}!*"
      "📊 *Current Tally for:* #{poll.question}\n"
    ]
    for option, index in options
      emoji = NUMBER_EMOJIS[index] ? "#{index + 1}."
      count = tally[index]
      percentage = if totalVotes > 0 then Math.floor(count / totalVotes * 100) else 0
      lines.push "#{emoji} #{option}: *#{count} votes* (#{percentage}%)"
    lines.push "\n_Total votes: #{totalVotes}. Say `@Tarkin Gupta close poll` to finalize results._"
    await post(lines.join('\n'), triggerMessage)

  handle_close_poll_request = (triggerMessage) ->
    poll = read_poll()
    unless poll
      await post('There is no active poll to close!', triggerMessage)
      return
    options = poll.options or []
    votes = poll.votes or {}
    totalVotes = Object.keys(votes).length
    tally = Array(options.length).fill(0)
    tally[index] += 1 for voter, index of votes when index >= 0 and index < tally.length
    maxVotes = Math.max(0, ...tally)
    winners = options.filter((option, index) -> tally[index] is maxVotes and maxVotes > 0)
    if not winners.length or totalVotes is 0
      headline = '🏆 *POLL CLOSED: No votes were cast!*'
    else if winners.length is 1
      headline = "🏆 *POLL CLOSED: Winner is '#{winners[0]}'!*"
    else
      headline = "🤝 *POLL CLOSED: It's a tie between: #{winners.join(', ')}!*"
    lines = [
      headline
      "❓ *Question:* #{poll.question}\n"
      '*Final Results:*'
    ]
    for option, index in options
      emoji = NUMBER_EMOJIS[index] ? "#{index + 1}."
      count = tally[index]
      percentage = if totalVotes > 0 then Math.floor(count / totalVotes * 100) else 0
      lines.push "#{emoji} #{option}: *#{count} votes* (#{percentage}%)"
    lines.push "\n_Total votes recorded: #{totalVotes}._"
    clear_poll()
    await post(lines.join('\n'), triggerMessage)

  {
    handle_fact_check_request
    handle_emote_request
    handle_poll_request
    handle_vote_request
    handle_close_poll_request
    create_poll
    generate_poll_data
    read_poll
    save_poll
    clear_poll
  }

module.exports = {
  FACT_CHECK_PROMPT
  EMOTE_PROMPT
  POLL_PROMPT
  is_fact_check_request
  is_emote_request
  is_poll_request
  is_vote_request
  is_close_poll_request
  create_social_commands
}
