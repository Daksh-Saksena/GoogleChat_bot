{ deepStrictEqual, ok, throws } = require 'node:assert'
{ test } = require 'node:test'
{
  buildQuotedReplyBody
  formatConversationContext
  isReplyToBot
  quotedMessageMetadata
} = require '../../src/coffee/conversation_memory'

test 'quoted metadata prefers latest update time and falls back to create time', ->
  deepStrictEqual quotedMessageMetadata(
    name: 'spaces/space/messages/123'
    createTime: '2026-11-02T10:00:00Z'
    lastUpdateTime: '2026-11-02T10:05:00Z'
  ),
    name: 'spaces/space/messages/123'
    lastUpdateTime: '2026-11-02T10:05:00Z'

  deepStrictEqual quotedMessageMetadata(
    name: 'spaces/space/messages/123'
    createTime: '2026-11-02T10:00:00Z'
  ),
    name: 'spaces/space/messages/123'
    lastUpdateTime: '2026-11-02T10:00:00Z'

test 'quoted metadata rejects missing resource name or timestamp', ->
  throws(
    -> quotedMessageMetadata { name: 'spaces/space/messages/123' }
    /without its resource name and create\/update time/
  )

test 'quoted reply body does not start a thread', ->
  body = buildQuotedReplyBody 'ok sonny',
    name: 'spaces/space/messages/123'
    createTime: '2026-11-02T10:00:00Z'

  deepStrictEqual body,
    text: 'ok sonny'
    quotedMessageMetadata:
      name: 'spaces/space/messages/123'
      lastUpdateTime: '2026-11-02T10:00:00Z'
  ok not Object.hasOwn(body, 'thread')

test 'reply detection handles bot threads and quoted messages', ->
  botMessage =
    name: 'spaces/space/messages/bot'
    sender:
      name: 'users/bot@example.com'
      email: 'bot@example.com'
      displayName: 'Tarkin Gupta'
    thread:
      name: 'spaces/space/threads/bot'
  userReply =
    name: 'spaces/space/messages/reply'
    sender:
      name: 'users/1'
      displayName: 'Alex'
    thread:
      name: 'spaces/space/threads/bot'
    text: 'yeah exactly'

  ok isReplyToBot userReply, [botMessage], 'bot@example.com', 'Tarkin Gupta'

  delete botMessage.thread
  userReply.quotedMessageMetadata = name: botMessage.name
  ok isReplyToBot userReply, [botMessage], 'bot@example.com', 'Tarkin Gupta'

test 'reply detection ignores another sender and self message', ->
  otherMessage =
    name: 'spaces/space/messages/other'
    sender:
      name: 'users/2'
      displayName: 'Sam'
    thread:
      name: 'spaces/space/threads/other'
  userReply =
    name: 'spaces/space/messages/reply'
    sender:
      name: 'users/1'
      displayName: 'Alex'
    thread:
      name: 'spaces/space/threads/other'

  ok not isReplyToBot userReply, [otherMessage], 'bot@example.com', 'Tarkin Gupta'
  ok not isReplyToBot otherMessage, [otherMessage], 'bot@example.com', 'Tarkin Gupta'

test 'conversation labels distinguish people with identical display names', ->
  messages = [
    name: 'spaces/space/messages/1'
    sender: name: 'users/1', displayName: 'Alex'
    text: 'first person'
  ,
    name: 'spaces/space/messages/2'
    sender: name: 'users/2', displayName: 'Alex'
    text: 'second person'
  ]
  currentMessage =
    name: 'spaces/space/messages/3'
    sender: name: 'users/1', displayName: 'Alex'

  [context, sender] = formatConversationContext messages, currentMessage

  ok context.includes 'Person 1 (Alex): first person'
  ok context.includes 'Person 2 (Alex): second person'
  deepStrictEqual sender, 'Person 1 (Alex)'

test 'conversation context prefers explicit threads, marks quotes, and limits history', ->
  messages = [
    name: 'spaces/space/messages/1'
    sender: name: 'users/1', displayName: 'Alex'
    thread: name: 'spaces/space/threads/one'
    text: 'same thread'
  ,
    name: 'spaces/space/messages/2'
    sender: name: 'users/2', displayName: 'Sam'
    thread: name: 'spaces/space/threads/two'
    text: 'unrelated thread'
  ]
  currentMessage =
    name: 'spaces/space/messages/3'
    sender: name: 'users/2', displayName: 'Sam'
    thread: name: 'spaces/space/threads/one'
    quotedMessageMetadata: name: 'spaces/space/messages/1'

  [context] = formatConversationContext messages, currentMessage
  ok context.includes 'same explicit Google Chat thread'
  ok context.includes '[reply target]'
  ok not context.includes 'unrelated thread'

  numberedMessages = Array.from { length: 25 }, (_, index) ->
    name: "spaces/space/messages/#{index}"
    sender: name: 'users/1', displayName: 'Alex'
    text: "message #{index}"
  currentMessage =
    name: 'spaces/space/messages/current'
    sender: name: 'users/2', displayName: 'Sam'

  [limitedContext] = formatConversationContext numberedMessages, currentMessage, 20
  ok not limitedContext.includes 'message 4\n'
  ok limitedContext.includes 'message 5'
  ok limitedContext.includes 'message 24'

test 'conversation context excludes the current message', ->
  currentMessage =
    name: 'spaces/space/messages/current'
    sender: name: 'users/1', displayName: 'Alex'
    text: 'latest message'

  [context] = formatConversationContext [currentMessage], currentMessage

  ok not context.includes 'latest message'
