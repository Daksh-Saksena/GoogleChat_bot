{ runDelphiCore } = require './delphi_core'

MAX_CLIP_MESSAGE_BYTES = 24000

is_clip_request = (message) ->
  text = if typeof message is 'object' and message? then message.text ? '' else ''
  /\bclip(?:\s+(?:that|this|--force|\d+))*\b/i.test String(text)

is_single_message_clip_request = (message) ->
  text = if typeof message is 'object' and message? then message.text ? '' else ''
  /\bclip\s+this\b/i.test String(text)

is_image_attachment = (attachment) ->
  return false unless attachment and typeof attachment is 'object'
  contentType = String(attachment.contentType ? '').split(';')[0].trim().toLowerCase()
  return true if contentType.startsWith 'image/'

  contentName = String attachment.contentName ? ''
  /\.(png|jpe?g|gif|bmp|webp|tiff?|heic|heif|avif|svg|ico)$/i.test contentName

image_attachments = (message) ->
  singular = message?.attachment
  plural = message?.attachments
  attachments =
    if singular isnt undefined and singular isnt null
      singular
    else if plural isnt undefined and plural isnt null
      plural
    else
      []
  attachments = [attachments] unless Array.isArray attachments
  attachments.filter is_image_attachment

image_download_url = (attachment) ->
  dataRef = attachment?.attachmentDataRef ? {}
  resourceName = dataRef.resourceName
  if resourceName
    return "https://chat.googleapis.com/v1/media/#{encodeURIComponent(resourceName).replace(/%2F/g, '/')}?alt=media"

  driveRef = attachment?.driveDataRef ? {}
  driveFileId = driveRef.driveFileId
  if driveFileId
    return "https://www.googleapis.com/drive/v3/files/#{encodeURIComponent(driveFileId)}?alt=media&supportsAllDrives=true"

  throw new Error 'The image attachment has neither a Chat media resource nor a Drive file ID.'

has_clip_content = (message) ->
  Boolean(String(message?.text ? '').trim()) or image_attachments(message).length > 0

get_replied_clip_message = (triggerMessage, service) ->
  quotedName = (triggerMessage?.quotedMessageMetadata ? {}).name
  if quotedName
    message = await service.spaces().messages().get(name: quotedName).execute(num_retries: 5)
    triggerName = triggerMessage?.name
    if triggerName and message?.name is triggerName
      throw new Error 'The clip command cannot be its own reply target.'
    unless has_clip_content message
      throw new Error 'The message you replied to has no text or supported images.'
    return message

  threadName = (triggerMessage?.thread ? {}).name
  if threadName
    pageToken = null
    threadMessages = []
    loop
      request =
        parent: threadName.split('/threads/', 1)[0]
        filter: "thread.name = #{threadName}"
        pageSize: 1000
        orderBy: 'createTime asc'
      request.pageToken = pageToken if pageToken
      response = await service.spaces().messages().list(request).execute(num_retries: 5)
      threadMessages.push ...(response.messages ? [])
      nextPageToken = response.nextPageToken
      break unless nextPageToken and nextPageToken isnt pageToken
      pageToken = nextPageToken

    triggerName = triggerMessage?.name
    for message in threadMessages
      if message?.name isnt triggerName and has_clip_content message
        return message

  throw new Error "I couldn't identify the message you replied to. Reply directly to it, then say 'Sonny clip this'."

parse_timestamp = (value) ->
  return null unless value
  timestamp = Date.parse String(value).replace(/Z$/, '+00:00')
  throw new Error 'Invalid ISO timestamp.' if Number.isNaN timestamp
  timestamp

select_previous_clip_messages = (messages, count, triggerMessage) ->
  count = 1 if not Number.isFinite(count) or count < 1
  count = Math.floor count
  triggerName = triggerMessage?.name
  triggerTime = parse_timestamp triggerMessage?.createTime

  selected = []
  for message in messages
    continue if message?.name is triggerName
    messageTime = parse_timestamp message?.createTime
    continue if triggerTime and (not messageTime or messageTime >= triggerTime)
    if has_clip_content message
      selected.push message
      break if selected.length >= count

  selected

get_clip_count = (message) ->
  text = if typeof message is 'object' and message? then message.text ? '' else ''
  match = String(text).match(/\bclip(?:\s+(?:that|this))?(?:\s+--force)?\s+(\d+)\b/i)
  return 1 unless match
  count = Number.parseInt match[1], 10
  if Number.isNaN(count) then 1 else Math.max(1, count)

split_clip_text = (text, maxBytes = MAX_CLIP_MESSAGE_BYTES) ->
  response = runDelphiCore
    operation: 'splitClipText'
    text: String text
    maxBytes: maxBytes
  response.chunks

build_clip_post_bodies = (clipMessage, uploadedAttachments, maxAttachments = 20) ->
  response = runDelphiCore
    operation: 'buildClipPostBodies'
    clipMessage: String clipMessage
    uploadedAttachments: uploadedAttachments ? []
    maxAttachments: maxAttachments
  response.bodies

module.exports = {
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
}
