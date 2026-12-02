{
  build_clip_post_bodies
  get_clip_count
  get_replied_clip_message
  image_attachments
  is_single_message_clip_request
  select_previous_clip_messages
} = require './chat_clips'

DEFAULT_SOURCE_SPACE = 'spaces/AAQAwjqNQNY'
DEFAULT_DESTINATION_SPACE = 'spaces/AAQAZRUbksc'
MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec']

requireCallbacks = (callbacks, names) ->
  for name in names
    unless typeof callbacks?[name] is 'function'
      throw new TypeError "A #{name} callback is required."

makeMessageService = (callbacks) ->
  spaces: ->
    messages: ->
      get: (request) ->
        execute: -> callbacks.readMessage request.name
      list: (request) ->
        execute: -> callbacks.listMessages request

formatClipTime = (timestamp) ->
  return 'Unknown time' unless timestamp
  date = new Date timestamp
  throw new Error 'Invalid ISO timestamp.' if Number.isNaN date.getTime()
  hour = date.getUTCHours()
  hour12 = hour % 12 or 12
  minute = String(date.getUTCMinutes()).padStart 2, '0'
  day = String(date.getUTCDate()).padStart 2, '0'
  month = MONTHS[date.getUTCMonth()]
  year = date.getUTCFullYear()
  meridiem = if hour < 12 then 'AM' else 'PM'
  "#{day} #{month} #{year}, #{String(hour12).padStart(2, '0')}:#{minute} #{meridiem} UTC"

getPreviousClipMessages = (count, triggerMessage, callbacks, sourceSpace) ->
  collected = []
  seenNames = new Set()
  seenTokens = new Set()
  pageToken = null

  while collected.length < count
    request =
      parent: sourceSpace
      pageSize: 1000
      orderBy: 'createTime desc'
    request.pageToken = pageToken if pageToken
    response = await callbacks.listMessages request

    for message in select_previous_clip_messages(
      response?.messages ? [],
      count - collected.length,
      triggerMessage
    )
      name = message.name
      continue if name and seenNames.has name
      seenNames.add name if name
      collected.push message
      break if collected.length >= count

    nextToken = response?.nextPageToken
    break if collected.length >= count or not nextToken or seenTokens.has(nextToken)
    seenTokens.add nextToken
    pageToken = nextToken

  collected

post_clip_to_highlights = (clipMessage, attachments, callbacks, options = {}) ->
  requireCallbacks callbacks, ['uploadImage', 'createDestinationMessage']
  destinationSpace = options.destinationSpace ? DEFAULT_DESTINATION_SPACE
  uploaded = []
  for attachment in attachments ? []
    uploaded.push await callbacks.uploadImage attachment

  postBodies = build_clip_post_bodies clipMessage, uploaded
  resultNames = []
  for body in postBodies
    result = await callbacks.createDestinationMessage destinationSpace, body
    unless result?.name
      throw new Error 'Google Chat did not return a name for a clip part.'
    resultNames.push result.name
  resultNames[0]

handle_clip_request = (triggerMessage, callbacks, options = {}) ->
  destinationSpace = options.destinationSpace ? DEFAULT_DESTINATION_SPACE
  sourceSpace = options.sourceSpace ? DEFAULT_SOURCE_SPACE

  try
    requireCallbacks callbacks, [
      'readMessage'
      'listMessages'
      'uploadImage'
      'createDestinationMessage'
      'replyToTrigger'
    ]

    count = get_clip_count triggerMessage
    if is_single_message_clip_request triggerMessage
      service = makeMessageService callbacks
      messages = [await get_replied_clip_message(triggerMessage, service)]
    else
      messages = await getPreviousClipMessages count, triggerMessage, callbacks, sourceSpace

    unless messages.length
      await callbacks.replyToTrigger(
        "I couldn't find any earlier messages to clip.",
        triggerMessage,
        destinationSpace
      )
      return false

    messages.reverse()
    entries = []
    images = []
    for message in messages
      quoteText = String(message.text ? '').trim()
      messageImages = image_attachments message
      images.push ...messageImages
      senderName = message.sender?.displayName or 'Unknown'
      lines = quoteText.split(/\r\n|\n|\r/)
      lines.push "📷 #{image.contentName or 'Image'}" for image in messageImages
      formattedText = if lines.length is 1
        "_\"#{lines[0]}\"_"
      else
        lines.map((line) -> "_#{line}_").join '\n'
      entries.push "#{formattedText}\n- #{senderName}, #{formatClipTime(message.createTime)}"

    finalClipMessage = entries.join '\n\n'
    resultName = await post_clip_to_highlights finalClipMessage, images, callbacks, options
    if resultName
      await callbacks.replyToTrigger(
        "Clipped #{entries.length} messages to Highlights! 📌",
        triggerMessage,
        destinationSpace
      )
    Boolean resultName
  catch error
    await callbacks.replyToTrigger(
      "I couldn't complete the clip: #{String(error.message ? error).slice(0, 800)}",
      triggerMessage,
      destinationSpace
    )
    false

module.exports = {
  handle_clip_request
  post_clip_to_highlights
}
