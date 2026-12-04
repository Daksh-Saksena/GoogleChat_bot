{ deepStrictEqual, ok, strictEqual, throws } = require 'node:assert'
{ test } = require 'node:test'
{
  MAX_CLIP_MESSAGE_BYTES
  build_clip_post_bodies
  get_clip_count
  get_replied_clip_message
  has_clip_content
  image_attachments
  image_download_url
  is_clip_request
  is_single_message_clip_request
  select_previous_clip_messages
  split_clip_text
} = require '../../src/coffee/chat_clips'

test 'clip request count and force variants retain existing behavior', ->
  strictEqual get_clip_count(text: 'Sonny clip 1000'), 1000
  strictEqual get_clip_count(text: 'Sonny clip --force 1000'), 1000
  strictEqual get_clip_count(text: 'Sonny clip that --force 1000'), 1000
  strictEqual get_clip_count(text: 'Sonny clip 1000 --forced'), 1000
  strictEqual get_clip_count(text: 'Sonny clip'), 1
  for text in ['Sonny clip 20', 'Sonny clip --force 20', 'Sonny clip 20 --force']
    ok is_clip_request(text: text)
  ok is_single_message_clip_request(text: '@Sonny, CLIP THIS please')
  strictEqual is_single_message_clip_request(text: 'Sonny clip 5'), false

test 'quoted target resolution fetches the reply and validates its content', ->
  target =
    name: 'spaces/test/messages/target'
    text: 'look at this'
  calls = []
  service =
    spaces: ->
      messages: ->
        get: (request) ->
          calls.push request
          execute: ({ num_retries }) ->
            strictEqual num_retries, 5
            target

  resolved = await get_replied_clip_message(
    { quotedMessageMetadata: name: 'spaces/test/messages/target' },
    service
  )
  strictEqual resolved, target
  deepStrictEqual calls, [name: 'spaces/test/messages/target']

test 'quoted target rejects self replies and contentless messages', ->
  triggerName = 'spaces/test/messages/command'
  cases = [
    {
      target: name: triggerName, text: 'self'
      trigger: name: triggerName, quotedMessageMetadata: name: triggerName
      pattern: /cannot be its own reply target/
    }
    {
      target: attachments: [contentType: 'application/pdf']
      trigger: quotedMessageMetadata: name: 'spaces/test/messages/target'
      pattern: /no text or supported images/
    }
  ]
  for caseData in cases
    { target, trigger, pattern } = caseData
    service =
      spaces: ->
        messages: ->
          get: -> execute: -> target
    try
      await get_replied_clip_message trigger, service
      ok false, 'expected clip target rejection'
    catch error
      ok pattern.test(error.message), error.message

test 'thread resolution selects the first clip-capable non-trigger message', ->
  root =
    name: 'spaces/test/messages/root'
    text: 'message from ten messages ago'
  triggerName = 'spaces/test/messages/clip-command'
  requests = []
  service =
    spaces: ->
      messages: ->
        list: (request) ->
          requests.push request
          execute: -> messages: [root, name: triggerName, text: 'Sonny clip this']

  resolved = await get_replied_clip_message(
    {
      name: triggerName
      text: 'Sonny clip this'
      thread: name: 'spaces/test/threads/root'
    },
    service
  )
  strictEqual resolved, root
  deepStrictEqual requests, [
    parent: 'spaces/test'
    filter: 'thread.name = spaces/test/threads/root'
    pageSize: 1000
    orderBy: 'createTime asc'
  ]

test 'missing thread reply target is rejected', ->
  try
    await get_replied_clip_message { text: 'Sonny clip this' }, {}
    ok false, 'expected missing target rejection'
  catch error
    ok /Reply directly to it/.test(error.message), error.message

test 'image attachments support singular fields, precedence, MIME, and filenames', ->
  uploaded = contentType: 'image/png', contentName: 'uploaded.png'
  legacy = contentType: 'image/gif', contentName: 'legacy.gif'
  deepStrictEqual image_attachments(
    attachment: uploaded
    attachments: [legacy]
  ), [uploaded]
  deepStrictEqual image_attachments(
    attachment:
      contentName: 'reaction.gif'
      contentType: 'image/gif'
  ), [
    contentName: 'reaction.gif'
    contentType: 'image/gif'
  ]
  deepStrictEqual image_attachments(
    attachment: [contentName: 'photo.png']
  ), [contentName: 'photo.png']
  strictEqual has_clip_content(attachments: [contentType: 'application/pdf']), false
  strictEqual has_clip_content(text: '  '), false
  strictEqual has_clip_content(text: 'hello'), true

test 'Chat and Drive image downloads preserve URL encoding', ->
  strictEqual image_download_url(
    attachmentDataRef: resourceName: 'upload/photo'
  ), 'https://chat.googleapis.com/v1/media/upload/photo?alt=media'
  strictEqual image_download_url(
    driveDataRef: driveFileId: 'file id/with-reserved'
  ), 'https://www.googleapis.com/drive/v3/files/file%20id%2Fwith-reserved?alt=media&supportsAllDrives=true'
  throws(
    -> image_download_url(contentType: 'image/png')
    /neither a Chat media resource/
  )

test 'previous clip selection skips trigger, newer and contentless messages', ->
  trigger =
    name: 'spaces/test/messages/clip-command'
    createTime: '2026-11-10T10:00:00Z'
  messages = [
    trigger
  ,
    name: 'spaces/test/messages/newer'
    createTime: '2026-11-10T10:01:00Z'
    text: 'Newer'
  ,
    name: 'spaces/test/messages/earlier'
    createTime: '2026-11-10T09:00:00Z'
    text: 'Earlier'
  ,
    name: 'spaces/test/messages/pdf'
    createTime: '2026-11-10T09:01:00Z'
    attachments: [contentType: 'application/pdf']
  ,
    name: 'spaces/test/messages/image'
    createTime: '2026-11-10T09:02:00Z'
    attachment: [contentName: 'photo.png']
  ]
  selected = select_previous_clip_messages messages, 20, trigger
  deepStrictEqual selected.map((message) -> message.name), [
    'spaces/test/messages/earlier'
    'spaces/test/messages/image'
  ]

test 'Delphi helper splits UTF-8 text and preserves the byte limit', ->
  text = Array(300001).join('🙂') + Array(1000001).join('a')
  chunks = split_clip_text text
  ok chunks.length > 1
  strictEqual chunks.join(''), text
  ok chunks.every((chunk) -> Buffer.byteLength(chunk, 'utf8') <= MAX_CLIP_MESSAGE_BYTES)

test 'Delphi helper prefers paragraph boundaries', ->
  first = Array(13).join('a')
  second = Array(13).join('b')
  deepStrictEqual split_clip_text(first + "\n\n" + second, 16),
    [first + "\n\n", second]

test 'Delphi helper builds post bodies and preserves every attachment', ->
  uploaded = Array.from { length: 25 }, (_, index) ->
    attachmentDataRef: attachmentUploadToken: "gif-#{index}"
  bodies = build_clip_post_bodies 'Clip of GIFs', uploaded
  strictEqual bodies.length, 2
  deepStrictEqual bodies[0].attachment, uploaded.slice(0, 20)
  deepStrictEqual bodies[1].attachment, uploaded.slice(20)
  strictEqual bodies.reduce(((sum, body) -> sum + (body.attachment?.length ? 0)), 0), 25
