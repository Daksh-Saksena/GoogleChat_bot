BOOMER_FALLBACK_TEMPLATES = Object.freeze [
  Object.freeze [
    "🌹✨ 'LIFE IS LIKE A CUP OF COFFEE... IT'S ALL ABOUT HOW YOU MAKE IT!!' ☕❤️ Kids today will NEVER understand winding a cassette tape with a pencil! 😂🚜 TYPE AMEN TO CLAIM THIS BLESSING!! 🙏✝️ SHARE IF YOU AGREE!! 🇺🇸🦅"
    'minion good morning'
  ]
  Object.freeze [
    'Good morning to everyone EXCEPT people who don\'t return shopping carts!! 🛒😡 Remember when we drank water straight from the garden hose and TURNED OUT FINE?! 🌸🌼 Drop a heart ❤️ if you survived childhood without an iPad! AMEN! 🙏'
    'boomer facebook minion'
  ]
  Object.freeze [
    "☕ 'BEFORE YOU DRINK YOUR MORNING COFFEE, REMEMBER TO COUNT YOUR BLESSINGS AND NOT YOUR PROBLEMS!!' 🌅🕊️ No GPS back in 1974, just pure common sense and road maps!! 🗺️🚗 SHARE TO SPREAD SUNSHINE!! 🌻☀️"
    'good morning flowers blessed'
  ]
  Object.freeze [
    "👵 DO NOT LET THE WORLD STEAL YOUR JOY TODAY!! 💖🌟 The devil saw me wake up this morning and said 'OH CRAP SHE'S UP'!! 😈😂 Type AMEN if God woke you up today!! ✝️🙏💐"
    'minion laughing funny'
  ]
  Object.freeze [
    'DIAGNOSED WITH: Too Blessed To Be Stressed!! 🌺🙏 Kids nowadays can\'t even read CURSIVE writing or dial a rotary phone!! ☎️🤦‍♂️ Put this on your wall if you still believe in HUGS and HARD WORK!! 💪🌾❤️'
    'inspirational quote sunset'
  ]
  Object.freeze [
    "☕ 'MAY YOUR COFFEE BE STRONG AND YOUR FAITH STRONGER!!' ✝️✨ If you love Jesus and your grandkids, give this a BIG SHARE!! 👵👶 Don't scroll without saying GOOD MORNING!! 🌅🌹"
    'coffee morning blessings'
  ]
  Object.freeze [
    '🦅 FREEDOM ISN\'T FREE!! 🇺🇸 Just a reminder that we used to leave the front door unlocked and play outside until the streetlights came on! 🚲🏡 Who misses the GOOD OLD DAYS?! Share if you remember!! 👏❤️'
    'blessed day gif'
  ]
  Object.freeze [
    '🌸✨ A warm cup of tea and a prayer for anyone fighting a battle nobody knows about!! 🫖💐 You are stronger than your storm!! Drop an AMEN if you needed this reminder today!! 🙏🌈💖'
    'glitter roses good morning'
  ]
]

BOOMER_GIF_QUERIES = Object.freeze [
  'minion good morning'
  'boomer facebook minion'
  'good morning flowers blessed'
  'minion laughing funny'
  'inspirational quote sunset'
  'coffee morning blessings'
  'blessed day gif'
  'glitter roses good morning'
  'minion coffee meme'
  'happy sunday blessings'
]

BOOMER_PROMPT = """You generate unhinged, authentic Facebook boomer inspirational quotes and AI slop.
Think:
- Excessive random emojis (☕, 🌹, 🌸, 🙏, 😂, 🦅, 🇺🇸, ✝️, 🚜, 👵, 🌻).
- ALL CAPS on random words or whole sentences.
- Terrible font/inspirational meme vibes: fake-deep life advice, nostalgia for cassette tapes / rotary phones / garden hoses / drinking water outside, hating phones/technology/kids today, aggressive blessings, and "SHARE IF YOU AGREE!!", "AMEN!!", "TYPE AMEN TO CLAIM THIS BLESSING", "DON'T SCROLL WITHOUT SAYING GOOD MORNING!!".
- Keep it under 2-3 short punchy sentences."""

BOOMER_USER_PROMPT = 'Generate a Facebook boomer inspirational quote / AI slop meme text right now.'
DEFAULT_GIF_URL = 'https://tenor.com/view/morning-vec50-gif-22247715'
REQUEST_PATTERNS = [
  /\bboomer\s*(quote|slop|meme)?\b/i
  /\bfacebook\s*(quote|post|slop|meme)?\b/i
  /\bshitpost\b/i
  /\binspirational\s*quote\b/i
  /\bai\s*slop\b/i
]

isBoomerSlopRequest = (message) ->
  return false unless message?
  text = if typeof message is 'object' and not Array.isArray(message) then message.text ? '' else String(message)
  text = String(text).toLowerCase()
  REQUEST_PATTERNS.some (pattern) -> pattern.test(text)

generateBoomerSlopPost = (client = null, model = null, searchGifFn = null) ->
  quoteText = null
  chosenQuery = BOOMER_GIF_QUERIES[Math.floor(Math.random() * BOOMER_GIF_QUERIES.length)]

  if client
    try
      targetModel = model or process.env.OPENAI_MODEL or 'gpt-4o-mini'
      response = await client.chat.completions.create
        model: targetModel
        messages: [
          { role: 'system', content: BOOMER_PROMPT }
          { role: 'user', content: BOOMER_USER_PROMPT }
        ]
        max_tokens: 120
        temperature: 1.0
      generated = response.choices[0].message.content.trim()
      quoteText = generated if generated
    catch error
      console.log "Error generating boomer quote via LLM: #{error}"

  unless quoteText
    [quoteText, chosenQuery] = BOOMER_FALLBACK_TEMPLATES[Math.floor(Math.random() * BOOMER_FALLBACK_TEMPLATES.length)]

  gifUrl = null
  if searchGifFn
    try
      gifUrl = await searchGifFn(chosenQuery)
    catch error
      console.log "Error searching GIF for boomer post: #{error}"

  gifUrl = DEFAULT_GIF_URL unless gifUrl
  "#{quoteText}\n\n#{gifUrl}"

module.exports = {
  BOOMER_FALLBACK_TEMPLATES
  BOOMER_GIF_QUERIES
  BOOMER_PROMPT
  BOOMER_USER_PROMPT
  DEFAULT_GIF_URL
  generateBoomerSlopPost
  isBoomerSlopRequest
}
