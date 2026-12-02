senderKey = (message) ->
  sender = message.sender ? {}
  sender.name or sender.email or "message:#{message.name or 'unknown'}"

senderDisplayName = (message) ->
  sender = message.sender ? {}
  sender.displayName or sender.name or 'Unknown'

threadName = (message) ->
  (message.thread ? {}).name

quotedMessageMetadata = (message) ->
  messageName = message.name
  lastUpdateTime = message.lastUpdateTime or message.createTime
  unless messageName and lastUpdateTime
    throw new Error 'Cannot quote a message without its resource name and create/update time.'

  name: messageName
  lastUpdateTime: lastUpdateTime

buildQuotedReplyBody = (text, sourceMessage) ->
  text: text
  quotedMessageMetadata: quotedMessageMetadata(sourceMessage)

isBotMessage = (message, botEmail, botName) ->
  sender = message.sender ? {}
  email = String(sender.email ? '').toLowerCase()
  displayName = String(sender.displayName ? '').toLowerCase()
  senderName = String(sender.name ? '').toLowerCase()
  email is botEmail.toLowerCase() or
    displayName is botName.toLowerCase() or
    senderName is "users/#{botEmail}".toLowerCase()

isReplyToBot = (message, history, botEmail, botName) ->
  messageId = message.name
  quotedMessageId = (message.quotedMessageMetadata ? {}).name

  for previousMessage in history
    continue if previousMessage.name is messageId
    if quotedMessageId and previousMessage.name is quotedMessageId
      return isBotMessage previousMessage, botEmail, botName

  currentThread = threadName message
  return false unless currentThread

  history.some (previousMessage) ->
    previousMessage.name isnt messageId and
      threadName(previousMessage) is currentThread and
      isBotMessage(previousMessage, botEmail, botName)

formatConversationContext = (messages, currentMessage, limit = 20) ->
  currentMessageId = currentMessage.name
  history = messages.filter (message) ->
    message.name isnt currentMessageId and
      typeof message.text is 'string' and
      message.text.trim().length > 0
  history = if limit > 0 then history.slice(-limit) else []

  currentThread = threadName currentMessage
  threadHistory = history.filter (message) ->
    threadName(message) is currentThread
  explicitThreadMatch = Boolean(currentThread and threadHistory.length)
  history = threadHistory if explicitThreadMatch

  quotedMessageId = (currentMessage.quotedMessageMetadata ? {}).name
  quotedMessageFound = history.some (message) ->
    message.name is quotedMessageId

  participantLabels = new Map()
  participantLabel = (message) ->
    key = senderKey message
    unless participantLabels.has key
      participantNumber = participantLabels.size + 1
      participantLabels.set key, "Person #{participantNumber} (#{senderDisplayName(message)})"
    participantLabels.get key

  lines = history.map (message) ->
    marker = if message.name is quotedMessageId then ' [reply target]' else ''
    timeLabel = if message.createTime then "[#{message.createTime}] " else ''
    "#{timeLabel}#{participantLabel(message)}#{marker}: #{message.text.trim()}"

  currentSender = participantLabel currentMessage
  if explicitThreadMatch
    contextType = 'These messages are from the same explicit Google Chat thread.'
  else if quotedMessageFound
    contextType = 'The current message quotes one of these messages.'
  else
    contextType = 'These are recent group chat messages. Infer whether the current message ' +
      'continues a prior exchange from its wording and conversational flow, even ' +
      'when it has no explicit reply metadata. Follow the most relevant exchange ' +
      'when the connection is clear; otherwise answer the current message directly.'

  context = lines.join '\n'
  [
    "#{contextType}\n" +
      'Participant labels identify distinct Google Chat accounts; identical display ' +
      "names do not necessarily mean the same person.\n#{context}",
    currentSender
  ]

module.exports = {
  buildQuotedReplyBody
  formatConversationContext
  isBotMessage
  isReplyToBot
  quotedMessageMetadata
}
