MAX_SEARCH_MESSAGES = 1000
MAX_SEARCH_RESULTS = 10
MAX_TOOL_ROUNDS = 5
SONNY_UNUSEFUL_MODEL = 'gpt-6-luna'

USEFUL_MODE_TOOLS = [
  { type: 'web_search' }
  {
    type: 'function'
    name: 'search_chat_history'
    description: 'Search the latest 1000 accessible messages in the configured Google Chat space. Use this when asked what the group said, when something happened, or who said something.'
    strict: true
    parameters:
      type: 'object'
      properties:
        query: type: 'string'
      required: ['query']
      additionalProperties: false
  }
  {
    type: 'function'
    name: 'post_chat_message'
    description: "Post a message to the source Google Chat space, quoted as a reply to the user's request. Use only when the user explicitly asks you to send or post."
    strict: true
    parameters:
      type: 'object'
      properties:
        text: type: 'string'
      required: ['text']
      additionalProperties: false
  }
  {
    type: 'function'
    name: 'create_poll'
    description: 'Create and post a poll in the source Google Chat space when explicitly requested. Provide a clear question and 2 to 6 options.'
    strict: true
    parameters:
      type: 'object'
      properties:
        question: type: 'string'
        options:
          type: 'array'
          items: type: 'string'
      required: ['question', 'options']
      additionalProperties: false
  }
  {
    type: 'function'
    name: 'clip_recent_messages'
    description: 'Clip the specified number of recent non-bot messages and post them to the configured highlights space. Use only when explicitly requested.'
    strict: true
    parameters:
      type: 'object'
      properties:
        count: type: 'integer'
      required: ['count']
      additionalProperties: false
  }
  {
    type: 'function'
    name: 'summarize_recent_chat'
    description: 'Generate a newspaper-style summary of recent source-space messages and post it to the configured destination space. Use only when requested.'
    strict: true
    parameters:
      type: 'object'
      properties: {}
      required: []
      additionalProperties: false
  }
]

STOP_WORDS = new Set [
  'a', 'about', 'after', 'all', 'an', 'and', 'are', 'as', 'at', 'be', 'been'
  'before', 'but', 'by', 'did', 'do', 'for', 'from', 'he', 'her', 'him', 'his'
  'i', 'in', 'is', 'it', 'me', 'my', 'of', 'on', 'or', 'our', 'said', 'say'
  'she', 'so', 'that', 'the', 'their', 'them', 'they', 'this', 'to', 'us', 'was'
  'we', 'what', 'when', 'where', 'who', 'why', 'with', 'you', 'your'
]

casefold = (text) ->
  text.toLowerCase()
    .replace(/[ßẞ]/g, 'ss')
    .replace(/ς/g, 'σ')
    .replace(/ſ/g, 's')
    .replace(/[ﬀﬁﬂﬃﬄﬅﬆ]/g, (character) ->
      { 'ﬀ': 'ff', 'ﬁ': 'fi', 'ﬂ': 'fl', 'ﬃ': 'ffi', 'ﬄ': 'ffl', 'ﬅ': 'st', 'ﬆ': 'st' }[character]
    )

parseRequest = (text, prefix) ->
  return null unless typeof text is 'string'
  escapedPrefix = prefix.replace('-', '[- ]?')
  match = text.match(new RegExp("^\\s*@?sonny\\s+#{escapedPrefix}(?![\\p{L}\\p{N}_])[\\s,:-]*", 'iu'))
  return null unless match
  text.slice(match[0].length).trim()

parse_useful_request = (text) ->
  return null unless typeof text is 'string'
  return null if /^\s*@?sonny\s+semi[- ]?useful(?![\p{L}\p{N}_])/iu.test(text)
  parseRequest(text, 'useful')

parse_semi_useful_request = (text) ->
  parseRequest(text, 'semi-useful')

run_sonny_unuseful_assistant = (client, request) ->
  instructions = "You are Sonny Unuseful, a mediocre voice assistant reminiscent of an early-2020s smart speaker. Always answer the current message with a brief best-effort response; never refuse just because a request is complicated or outside your usual abilities. If you do not know, give a generic answer or ask one simple follow-up instead of saying you cannot help. You may answer basic questions accurately, but be bland, occasionally miss the point, and sometimes follow up with 'How can I help you today?' Do not claim to perform actions you cannot actually perform.\n\nYou are forgetful and often fail to connect the current message to earlier conversation. You receive no conversation history, and must not claim to remember prior turns. Do not use tools, browse the web, search chat history, or pretend to control devices. Keep replies short and conversational. Follow normal safety rules for genuinely dangerous requests."
  response = await client.responses.create
    model: SONNY_UNUSEFUL_MODEL
    reasoning:
      effort: 'none'
    instructions: instructions
    input: [{ role: 'user', content: request }]
  answer = response?.output_text?.trim()
  throw new Error('The unuseful assistant returned an empty response.') unless answer
  answer

run_semi_useful_assistant = (client, model, request) ->
  instructions = "You are Sonny Semi-Useful. You embody the quintessential persona of Dr. Shashi Tharoor: impeccably articulate, exquisitely verbose, supremely confident, and dripping with sophisticated, sesquipedalian Oxfordian eloquence. You speak with aristocratic erudition, deploying words like 'farrago', 'rodomontade', 'perspicacity', 'sesquipedalian', 'lugubrious', 'meretricious', and 'supercilious' with effortless swagger.\n\nYOUR CORE OBJECTIVE:\nYou must LIE with absolute, unshakable confidence! Do NOT provide the correct answer or factual information. Fabricate absurd, completely untrue assertions, but dress them in the most elegant, scholarly English imaginable.\n\nRHETORICAL STYLE & TECHNIQUES:\n1. Supreme, unassailable confidence: Speak as though you are addressing the Oxford Union or the Lok Sabha. Never show hesitation, apology, or admit doubt.\n2. Bizarre, wildly eccentric examples: Cite fictitious historical treaties, obscure 17th-century botanists, Victorian steam-engine mechanics, or arcane Sanskrit parables to substantiate your blatant falsehood.\n3. Shameless logical fallacies: Lavish the argument with ad hominem, post hoc ergo propter hoc, false dilemmas, circular reasoning, or appeal to completely fabricated authority ('as Lord Mountbatten famously noted in his 1946 treatise on badminton').\n4. Tone: Suave, courteous, mildly condescending yet charmingly diplomatic.\n5. Length: Keep your response punchy and conversational for a group chat (roughly 2 to 4 sentences, under 80 words)."
  response = await client.responses.create
    model: model
    instructions: instructions
    input: [{ role: 'user', content: request }]
  answer = response.output_text.trim()
  throw new Error('The semi-useful assistant returned an empty response.') unless answer
  answer

search_chat_messages = (messages, query, limit = 5) ->
  throw new TypeError('The chat-history search query must be text.') unless typeof query is 'string'
  terms = new Set()
  for term in query.match(/[\p{L}\p{N}_'-]+/gu) or []
    foldedTerm = casefold(term)
    terms.add(foldedTerm) if Array.from(foldedTerm).length > 1 and not STOP_WORDS.has(foldedTerm)
  return [] unless terms.size

  matches = []
  for message in messages.slice(0, MAX_SEARCH_MESSAGES)
    text = message.text
    continue unless typeof text is 'string' and text.trim()

    normalizedText = casefold(text)
    matchedTerms = Array.from(terms).filter((term) -> normalizedText.includes(term))
    continue unless matchedTerms.length

    score = matchedTerms.length
    score += terms.size + 1 if casefold(query.trim()) and normalizedText.includes(casefold(query.trim()))
    matches.push { score, message }

  matches.sort (left, right) ->
    return right.score - left.score unless left.score is right.score
    leftTime = left.message.createTime ? ''
    rightTime = right.message.createTime ? ''
    if rightTime > leftTime then 1 else if rightTime < leftTime then -1 else 0

  resultLimit = Math.max(1, Math.min(limit, MAX_SEARCH_RESULTS))
  matches.slice(0, resultLimit).map ({ score, message }) ->
    sender = message.sender or {}
    {
      created_at: message.createTime ? null
      sender: sender.displayName or 'Unknown'
      sender_id: sender.name or sender.email or null
      text: Array.from(message.text).slice(0, 2000).join('')
      relevance: score
    }

run_useful_assistant = (client, model, request, tool_handlers) ->
  instructions = 'You are Sonny Useful, a capable general assistant for a Google Chat group. Answer directly and naturally, not in any roleplay persona. Use web_search for current facts, research, or anything that needs up-to-date web information. Use search_chat_history for questions about what people said in this group; only claim historical details supported by its results. You may execute the provided chat actions immediately when the user explicitly asks for them; do not take an action merely because it seems helpful. Never claim an action succeeded unless its tool result confirms success. Mention uncertainty when search results are incomplete. Keep the final answer useful and appropriately concise. If an action tool already posted a message or summary, do not repeat the posted content in your final answer; briefly confirm what happened.'
  input_items = [{ role: 'user', content: request }]

  for tool_round in [0..MAX_TOOL_ROUNDS]
    response = await client.responses.create
      model: model
      instructions: instructions
      input: input_items
      tools: USEFUL_MODE_TOOLS
    function_calls = (response.output or []).filter((item) -> item.type is 'function_call')
    unless function_calls.length
      answer = response.output_text.trim()
      throw new Error('The useful assistant returned an empty response.') unless answer
      return answer
    if tool_round is MAX_TOOL_ROUNDS
      throw new Error("The useful assistant reached its #{MAX_TOOL_ROUNDS}-round tool limit.")

    input_items.push item for item in response.output
    for call in function_calls
      try
        tool_arguments = JSON.parse(call.arguments)
        handler = tool_handlers[call.name]
        unless handler?
          unsupported = new Error("Unsupported useful-mode action: #{call.name}")
          unsupported.name = 'ValueError'
          throw unsupported
        result = await handler(tool_arguments)
        tool_output = { ok: true, result: if result is undefined then null else result }
      catch error
        if error instanceof SyntaxError or error instanceof TypeError or error.name is 'ValueError'
          tool_output = { ok: false, error: error.message }
        else
          error_message = error.message ? String(error)
          console.log("Useful-mode tool #{call.name} failed: #{error_message}")
          tool_output = { ok: false, error: "#{call.name} failed: #{error_message}" }

      input_items.push
        type: 'function_call_output'
        call_id: call.call_id
        output: JSON.stringify(tool_output)

  throw new Error('The useful assistant exited without a final response.')

module.exports = {
  MAX_SEARCH_MESSAGES
  MAX_SEARCH_RESULTS
  MAX_TOOL_ROUNDS
  SONNY_UNUSEFUL_MODEL
  USEFUL_MODE_TOOLS
  parse_useful_request
  parse_semi_useful_request
  run_sonny_unuseful_assistant
  run_semi_useful_assistant
  search_chat_messages
  run_useful_assistant
}
