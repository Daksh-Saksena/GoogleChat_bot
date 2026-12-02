MAX_REPLY_WORDS = 60
MAX_REPLY_MESSAGES = 3

REPLY_OUTPUT_FORMAT =
  format:
    type: 'json_schema'
    name: 'chat_reply'
    strict: true
    schema:
      type: 'object'
      properties:
        messages:
          type: 'array'
          items:
            type: 'string'
      required: ['messages']
      additionalProperties: false

parseReplyMessages = (outputText) ->
  try
    payload = JSON.parse outputText
  catch
    throw new Error 'The generated chat reply was not valid JSON.'

  messages = payload?.messages
  unless Array.isArray(messages) and messages.length >= 1 and messages.length <= MAX_REPLY_MESSAGES
    throw new Error "A reply must contain 1 to #{MAX_REPLY_MESSAGES} messages."
  unless messages.every((message) -> typeof message is 'string' and message.trim().length > 0)
    throw new Error 'Each generated chat message must be a non-empty string.'

  cleanedMessages = messages.map (message) -> message.trim()
  wordCount = (cleanedMessages.join(' ').match(/[\p{L}\p{N}_'-]+/gu) ? []).length
  if wordCount > MAX_REPLY_WORDS
    throw new Error "The generated chat reply exceeded the #{MAX_REPLY_WORDS}-word limit (#{wordCount} words)."

  cleanedMessages

firstReplyMessage = (messages) ->
  if messages?.length then messages[0] else null

module.exports = {
  MAX_REPLY_MESSAGES
  MAX_REPLY_WORDS
  REPLY_OUTPUT_FORMAT
  firstReplyMessage
  parseReplyMessages
}
