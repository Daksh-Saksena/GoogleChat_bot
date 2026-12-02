{ deepStrictEqual, ok, strictEqual } = require 'node:assert'
{ test } = require 'node:test'
{ handle_clip_request, post_clip_to_highlights } = require '../../src/coffee/clip_service'

test 'handle_clip_request posts selected messages in chronological order', ->
  created = []
  replies = []
  callbacks =
    readMessage: -> throw new Error 'unexpected read'
    listMessages: ->
      messages: [
        {
          name: 'spaces/source/messages/newer'
          createTime: '2026-12-02T18:00:00Z'
          sender: displayName: 'Newer'
          text: 'Newer message'
        }
        {
          name: 'spaces/source/messages/older'
          createTime: '2026-12-02T17:00:00Z'
          sender: displayName: 'Older'
          text: 'Older message'
        }
      ]
    uploadImage: -> throw new Error 'unexpected upload'
    createDestinationMessage: (space, body) ->
      created.push { space, body }
      name: 'spaces/highlights/messages/clip'
    replyToTrigger: (text, trigger, space) ->
      replies.push { text, trigger, space }

  result = await handle_clip_request(
    { name: 'spaces/source/messages/trigger', text: 'Sonny clip 2', createTime: '2026-12-02T19:00:00Z' },
    callbacks,
    sourceSpace: 'spaces/source'
    destinationSpace: 'spaces/highlights'
  )

  strictEqual result, true
  strictEqual created.length, 1
  strictEqual created[0].space, 'spaces/highlights'
  ok created[0].body.text.indexOf('Older message') < created[0].body.text.indexOf('Newer message')
  ok created[0].body.text.includes('02 Dec 2026, 05:00 PM UTC')
  deepStrictEqual replies.map(({ text }) -> text), ['Clipped 2 messages to Highlights! 📌']

test 'clip post uploads each image and sends Delphi-built post body', ->
  attachments = [
    { contentName: 'one.gif' }
    { contentName: 'two.png' }
  ]
  uploaded = []
  created = []
  callbacks =
    uploadImage: (attachment) ->
      uploaded.push attachment
      attachmentUploadToken: attachment.contentName
    createDestinationMessage: (space, body) ->
      created.push { space, body }
      name: "spaces/highlights/messages/#{created.length}"

  name = await post_clip_to_highlights(
    'A clipped image quote',
    attachments,
    callbacks,
    destinationSpace: 'spaces/highlights'
  )

  strictEqual name, 'spaces/highlights/messages/1'
  deepStrictEqual uploaded, attachments
  strictEqual created.length, 1
  strictEqual created[0].space, 'spaces/highlights'
  deepStrictEqual created[0].body,
    text: 'A clipped image quote'
    attachment: [
      { attachmentUploadToken: 'one.gif' }
      { attachmentUploadToken: 'two.png' }
    ]

test 'empty history replies that no earlier messages were found', ->
  replies = []
  callbacks =
    readMessage: -> null
    listMessages: -> messages: []
    uploadImage: -> null
    createDestinationMessage: -> null
    replyToTrigger: (text) -> replies.push text

  result = await handle_clip_request text: 'Sonny clip', callbacks

  strictEqual result, false
  deepStrictEqual replies, ["I couldn't find any earlier messages to clip."]

test 'upload or posting failures receive a bounded error reply', ->
  replies = []
  callbacks =
    readMessage: -> null
    listMessages: -> messages: [
      name: 'spaces/source/messages/one'
      createTime: '2026-12-02T17:00:00Z'
      attachment: [contentName: 'photo.png']
    ]
    uploadImage: -> throw new Error 'upload failed'
    createDestinationMessage: -> throw new Error 'unexpected post'
    replyToTrigger: (text) -> replies.push text

  result = await handle_clip_request(
    { name: 'spaces/source/messages/trigger', text: 'Sonny clip' },
    callbacks
  )

  strictEqual result, false
  deepStrictEqual replies, ["I couldn't complete the clip: upload failed"]
