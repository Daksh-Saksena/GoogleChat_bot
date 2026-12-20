fs = require 'node:fs'
fsp = require 'node:fs/promises'
os = require 'node:os'
path = require 'node:path'
{ pipeline } = require 'node:stream/promises'
{ URL } = require 'node:url'
{ image_attachments } = require './chat_clips'

PUBLIC_DIR = path.resolve __dirname, '..', '..', 'public'
STATE_FILE = path.resolve 'cleanse_state.json'
HIGHLIGHTS_SPACE = process.env.DESTINATION_SPACE ? 'spaces/AAQAZRUbksc'
CLEANSED_SPACE = process.env.CLEANSED_SPACE ? 'spaces/AAQAF538ZSA'
BOT_NAME = process.env.BOT_NAME ? 'Tarkin Gupta'

sendJson = (response, statusCode, payload) ->
  body = JSON.stringify payload
  response.writeHead statusCode,
    'Content-Type': 'application/json; charset=utf-8'
    'Cache-Control': 'no-store'
  response.end body

sendFile = (response, filePath, contentType) ->
  try
    data = await fsp.readFile filePath
    response.writeHead 200,
      'Content-Type': contentType
      'Cache-Control': if contentType.startsWith('image/') then 'public, max-age=3600' else 'no-cache'
    response.end data
  catch error
    response.writeHead 404, 'Content-Type': 'text/plain'
    response.end 'Not found\n'

readJsonBody = (request) ->
  new Promise (resolve, reject) ->
    chunks = []
    total = 0
    request.on 'data', (chunk) ->
      total += chunk.length
      if total > 1_000_000
        reject new Error 'Request body too large.'
        request.destroy()
        return
      chunks.push chunk
    request.on 'end', ->
      try
        raw = Buffer.concat(chunks).toString 'utf8'
        resolve if raw then JSON.parse(raw) else {}
      catch error
        reject new Error 'Invalid JSON body.'
    request.on 'error', reject

loadState = ->
  try
    if fs.existsSync STATE_FILE
      parsed = JSON.parse fs.readFileSync(STATE_FILE, 'utf8')
      return parsed if parsed and typeof parsed is 'object'
  catch error
    console.error "Could not load cleanse state: #{error.message}"
  { targetSpace: CLEANSED_SPACE, decisions: {} }

saveState = (state) ->
  try
    fs.writeFileSync STATE_FILE, JSON.stringify(state, null, 2), 'utf8'
  catch error
    console.error "Could not save cleanse state: #{error.message}"

formatTimestamp = (isoString) ->
  return 'Unknown time' unless isoString
  date = new Date isoString
  return 'Unknown time' if Number.isNaN date.getTime()
  date.toUTCString().replace('GMT', 'UTC')

formatKeptMessageText = (message) ->
  rawText = String(message?.text ? '').trim()
  senderName = String(message?.senderName ? 'Unknown').trim()
  if senderName.toLowerCase() is BOT_NAME.toLowerCase() or senderName.toLowerCase() is 'tarkin gupta'
    return rawText if rawText
    return "📷 Highlight from #{formatTimestamp(message?.createTime)}"

  lines = if rawText then rawText.split(/\r?\n/) else []
  formattedLines = lines.map (line) -> if line.trim() then "_#{line}_" else ''
  body = formattedLines.join('\n').trim()
  attribution = "- #{senderName}, #{formatTimestamp(message?.createTime)}"
  if body then "#{body}\n#{attribution}" else attribution

serializeAttachment = (attachment) ->
  resourceName = attachment?.attachmentDataRef?.resourceName ? null
  driveFileId = attachment?.driveDataRef?.driveFileId ? null
  contentType = String(attachment?.contentType ? '')
  contentName = String(attachment?.contentName ? 'Attachment')
  isImage = image_attachments(attachment: [attachment]).length > 0
  previewUrl = null
  if isImage and resourceName
    previewUrl = "/api/cleanse/media?resource_name=#{encodeURIComponent(resourceName)}"
  else if isImage and driveFileId
    previewUrl = "/api/cleanse/media?drive_file_id=#{encodeURIComponent(driveFileId)}"
  {
    name: attachment?.name ? null
    contentName
    contentType
    resourceName
    driveFileId
    isImage
    previewUrl
  }

serializeMessage = (message) ->
  rawAttachments = message?.attachment ? message?.attachments ? []
  rawAttachments = [rawAttachments] unless Array.isArray rawAttachments
  attachments = rawAttachments.map serializeAttachment
  {
    name: message.name
    senderName: message?.sender?.displayName ? message?.sender?.name ? 'Unknown'
    createTime: message.createTime ? null
    text: String(message.text ? '')
    attachments
  }

fetchAllHighlightsMessages = (adapter, space = HIGHLIGHTS_SPACE) ->
  allMessages = []
  pageToken = null
  seenTokens = new Set()
  loop
    params =
      parent: space
      pageSize: 100
      orderBy: 'createTime asc'
    params.pageToken = pageToken if pageToken
    response = await adapter.dispatch Object.assign({ operation: 'list_messages' }, params)
    allMessages.push ...(response?.messages ? [])
    nextToken = response?.nextPageToken
    break unless nextToken and not seenTokens.has(nextToken)
    seenTokens.add nextToken
    pageToken = nextToken
  allMessages.map serializeMessage

postKeptMessageToSpace = (adapter, message, targetSpace) ->
  unless typeof targetSpace is 'string' and /^spaces\/[A-Za-z0-9_-]+$/.test targetSpace
    throw new Error 'Please select a valid target Google Chat space first.'

  imageAttachments = (message?.attachments ? []).filter (att) ->
    att?.isImage and (att.resourceName or att.driveFileId)

  uploadedAttachments = []
  tempDir = null
  try
    if imageAttachments.length > 0
      tempDir = await fsp.mkdtemp path.join(os.tmpdir(), 'cleanse-media-')
      for att, idx in imageAttachments
        safeName = path.basename(String(att.contentName ? "image-#{idx + 1}.png")).replace(/[^\w.-]+/g, '_')
        tempPath = path.join tempDir, "#{idx}-#{safeName}"
        mediaUrl =
          if att.resourceName
            "https://chat.googleapis.com/v1/media/#{encodeURIComponent(att.resourceName).replace(/%2F/gi, '/')}?alt=media"
          else
            "https://www.googleapis.com/drive/v3/files/#{encodeURIComponent(att.driveFileId)}?alt=media&supportsAllDrives=true"
        mediaResp = await adapter.userAuth.request
          url: mediaUrl
          responseType: 'stream'
          timeout: 60_000
        await pipeline mediaResp.data, fs.createWriteStream(tempPath)
        respType = String(mediaResp.headers['content-type'] ? mediaResp.headers.get?('content-type') ? '')
          .split(';', 1)[0].trim().toLowerCase()
        uploadType = if respType.startsWith('image/') then respType else (att.contentType or 'image/png')
        uploaded = await adapter.dispatch
          operation: 'upload_media'
          parent: targetSpace
          file_path: tempPath
          filename: safeName
          content_type: uploadType
        uploadedAttachments.push uploaded
  finally
    if tempDir
      await fsp.rm(tempDir, { recursive: true, force: true }).catch -> null

  body = {}
  text = formatKeptMessageText message
  body.text = text if text
  body.attachment = uploadedAttachments if uploadedAttachments.length > 0
  unless body.text or body.attachment
    body.text = "(Empty message from #{message?.senderName ? 'Unknown'})"

  await adapter.dispatch
    operation: 'create_message'
    parent: targetSpace
    body: body

handleCleanseRequest = (request, response, api) ->
  url = new URL request.url, 'http://localhost'
  pathname = url.pathname

  if request.method is 'GET' and (pathname is '/cleanse' or pathname is '/cleanse/')
    await sendFile response, path.join(PUBLIC_DIR, 'cleanse.html'), 'text/html; charset=utf-8'
    return true

  if request.method is 'GET' and pathname is '/cleanse-bg.jpg'
    await sendFile response, path.join(PUBLIC_DIR, 'cleanse-bg.jpg'), 'image/jpeg'
    return true

  if request.method is 'GET' and pathname is '/api/cleanse/spaces'
    sendJson response, 200,
      highlightsSpace: HIGHLIGHTS_SPACE
      defaultTargetSpace: CLEANSED_SPACE
      spaces: [{ name: CLEANSED_SPACE, displayName: 'Cleansed Highlights' }]
    return true

  if request.method is 'GET' and pathname is '/api/cleanse/messages'
    try
      adapter = api.getAdapter()
      messages = await fetchAllHighlightsMessages adapter
      state = loadState()
      decisions = Object.assign {}, (state.decisions ? {})

      # Also sync already-posted messages from Cleansed Highlights so redeploys never lose kept items
      try
        cleansedMessages = await fetchAllHighlightsMessages adapter, CLEANSED_SPACE
        postedTexts = new Set(cleansedMessages.map((m) -> String(m.text ? '').trim()).filter(Boolean))
        for msg in messages
          continue if decisions[msg.name]
          formatted = formatKeptMessageText(msg).trim()
          if formatted and postedTexts.has(formatted)
            decisions[msg.name] = { decision: 'keep', postedTo: CLEANSED_SPACE }
      catch syncError
        console.error "Could not sync Cleansed Highlights space: #{syncError.message}"

      sendJson response, 200,
        total: messages.length
        highlightsSpace: HIGHLIGHTS_SPACE
        targetSpace: CLEANSED_SPACE
        decisions: decisions
        messages: messages
    catch error
      sendJson response, 500, { error: error.message }
    return true

  if request.method is 'GET' and pathname is '/api/cleanse/media'
    try
      adapter = api.getAdapter()
      resourceName = url.searchParams.get 'resource_name'
      driveFileId = url.searchParams.get 'drive_file_id'
      if not resourceName and not driveFileId
        sendJson response, 400, { error: 'Missing resource_name or drive_file_id.' }
        return true
      mediaUrl =
        if resourceName
          "https://chat.googleapis.com/v1/media/#{encodeURIComponent(resourceName).replace(/%2F/gi, '/')}?alt=media"
        else
          "https://www.googleapis.com/drive/v3/files/#{encodeURIComponent(driveFileId)}?alt=media&supportsAllDrives=true"
      mediaResp = await adapter.userAuth.request
        url: mediaUrl
        responseType: 'stream'
        timeout: 60_000
      contentType = String(mediaResp.headers['content-type'] ? mediaResp.headers.get?('content-type') ? 'application/octet-stream')
      response.writeHead 200,
        'Content-Type': contentType
        'Cache-Control': 'private, max-age=3600'
      mediaResp.data.pipe response
    catch error
      sendJson response, 502, { error: error.message }
    return true

  if request.method is 'POST' and pathname is '/api/cleanse/decision'
    try
      payload = await readJsonBody request
      message = payload?.message
      decision = payload?.decision
      targetSpace = CLEANSED_SPACE
      unless message?.name and decision in ['keep', 'discard']
        sendJson response, 400, { error: 'Invalid decision payload.' }
        return true

      state = loadState()
      state.targetSpace = targetSpace
      state.decisions ?= {}
      previous = state.decisions[message.name]

      posted = null
      if decision is 'keep'
        if previous?.decision is 'keep' and previous?.postedTo is targetSpace
          posted = { skipped: true, reason: 'Already posted to this space.' }
        else
          adapter = api.getAdapter()
          posted = await postKeptMessageToSpace adapter, message, targetSpace

      state.decisions[message.name] =
        decision: decision
        postedTo: if decision is 'keep' then targetSpace else null
        updatedAt: new Date().toISOString()
      saveState state

      sendJson response, 200, { ok: true, decision, posted }
    catch error
      sendJson response, 500, { error: error.message }
    return true

  if request.method is 'POST' and pathname is '/api/cleanse/reset'
    state = { targetSpace: '', decisions: {} }
    saveState state
    sendJson response, 200, { ok: true }
    return true

  false

module.exports = {
  handleCleanseRequest
  formatKeptMessageText
  serializeMessage
}
