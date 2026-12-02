DAKSH_REPLY_TEXTS = Object.freeze [
  'meet me after 3 over there'
  'ill get back to you tomorrow'
]

chooseDakshReply = (random = Math.random) ->
  index = Math.floor(random() * DAKSH_REPLY_TEXTS.length)
  DAKSH_REPLY_TEXTS[index]

module.exports = { DAKSH_REPLY_TEXTS, chooseDakshReply }
