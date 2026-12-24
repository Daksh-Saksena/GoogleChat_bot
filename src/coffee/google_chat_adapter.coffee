fsDefault = require 'node:fs'
{ pipeline } = require 'node:stream/promises'
{ Transform } = require 'node:stream'
os = require 'node:os'
path = require 'node:path'
{ google: googleDefault } = require 'googleapis'

USER_SCOPES = [
  'https://www.googleapis.com/auth/chat.messages.readonly'
  'https://www.googleapis.com/auth/chat.spaces.readonly'
  'https://www.googleapis.com/auth/drive.readonly'
]

BOT_SCOPES = [
  'https://www.googleapis.com/auth/chat.messages.create'
  'https://www.googleapis.com/auth/chat.spaces.readonly'
]

MAX_IMAGE_BYTES = 200_000_000

parseCredentials = (text, source) ->
  credentials = JSON.parse text
  unless credentials and typeof credentials is 'object' and not Array.isArray(credentials)
    throw new TypeError "#{source} must contain a JSON object."

  missing = ['client_id', 'client_secret', 'refresh_token'].filter (key) ->
    typeof credentials[key] isnt 'string' or not credentials[key].trim()
  if missing.length
    throw new TypeError "#{source} is missing required OAuth fields: #{missing.join(', ')}."
  credentials

loadGoogleCredentials = (filename, envName, environ = process.env, fileSystem = fsDefault) ->
  envToken = environ[envName]
  envError = null
  if envToken
    try
      return parseCredentials envToken, envName
    catch error
      envError = error

  filePath = path.resolve filename
  if fileSystem.existsSync filePath
    try
      return parseCredentials fileSystem.readFileSync(filePath, 'utf8'), filename
    catch error
      throw new Error "Could not load Google credentials from #{filename}: #{error.message}"

  detail = if envError then " The #{envName} value was invalid: #{envError.message}." else ''
  throw new Error "Could not load Google credentials. Neither #{envName} nor #{filename} was found.#{detail}"

createOAuthClient = (google, filename, envName, environ, fileSystem) ->
  credentials = loadGoogleCredentials filename, envName, environ, fileSystem
  client = new google.auth.OAuth2 credentials.client_id, credentials.client_secret
  client.setCredentials normalizeTokenCredentials(credentials)
  client

normalizeTokenCredentials = (credentials) ->
  normalized =
    access_token: credentials.access_token ? credentials.token
    refresh_token: credentials.refresh_token
    token_type: credentials.token_type
    scope: credentials.scope ? (if Array.isArray(credentials.scopes) then credentials.scopes.join(' ') else credentials.scopes)

  expiryDate = if credentials.expiry_date? then Number(credentials.expiry_date) else NaN
  expiryDate = Date.parse(credentials.expiry) if not Number.isFinite(expiryDate) and credentials.expiry
  normalized.expiry_date = expiryDate if Number.isFinite expiryDate

  Object.fromEntries Object.entries(normalized).filter ([key, value]) ->
    value isnt undefined and value isnt null

normalizeOAuthCredentials = (tokens, client) ->
  unless tokens?.refresh_token
    throw new Error 'Google did not return a refresh token. Revoke this app in your Google account and retry.'
  Object.assign {}, tokens,
    type: 'authorized_user'
    client_id: client.client_id
    client_secret: client.client_secret
    token_uri: 'https://oauth2.googleapis.com/token'

allowedParams = (request, allowed) ->
  unknown = Object.keys(request).filter (key) ->
    key isnt 'operation' and not allowed.includes(key)
  if unknown.length
    throw new TypeError "Unsupported parameters: #{unknown.sort().join(', ')}"
  Object.fromEntries allowed.filter((key) -> Object.hasOwn(request, key)).map (key) ->
    [key, request[key]]

requireParams = (params, required...) ->
  missing = required.filter (key) -> not Object.hasOwn params, key
  if missing.length
    throw new TypeError "Missing required parameters: #{missing.join(', ')}"

tempFilePath = (filename, tempDirectory) ->
  resolvedRoot = path.resolve tempDirectory
  resolvedFile = path.resolve filename
  relative = path.relative resolvedRoot, resolvedFile
  if relative is '..' or relative.startsWith("..#{path.sep}") or path.isAbsolute(relative)
    throw new TypeError 'Downloaded media must be stored in the system temp directory.'
  resolvedFile

headerValue = (headers, name) ->
  return headers.get(name) if typeof headers.get is 'function'
  headers[name.toLowerCase()]

class GoogleChatAdapter
  constructor: (options = {}) ->
    @fs = options.fs ? fsDefault
    @tempDirectory = options.tempDirectory ? os.tmpdir()
    @google = options.google ? googleDefault
    @userAuth = options.userAuth ? createOAuthClient(
      @google,
      'token.json',
      'GOOGLE_USER_TOKEN_JSON',
      options.environ ? process.env,
      @fs
    )
    @botAuth = options.botAuth ? createOAuthClient(
      @google,
      'bot_token.json',
      'GOOGLE_BOT_TOKEN_JSON',
      options.environ ? process.env,
      @fs
    )
    @userChat = options.userChat ? @google.chat version: 'v1', auth: @userAuth
    @botChat = options.botChat ? @google.chat version: 'v1', auth: @botAuth

  dispatch: (request) ->
    unless request and typeof request is 'object' and not Array.isArray(request)
      throw new TypeError 'Each request must be a JSON object.'

    switch request.operation
      when 'list_messages'
        params = allowedParams request, ['parent', 'pageSize', 'pageToken', 'orderBy', 'filter', 'showDeleted']
        requireParams params, 'parent'
        response = await @userChat.spaces.messages.list params
        response.data
      when 'get_message'
        params = allowedParams request, ['name']
        requireParams params, 'name'
        response = await @userChat.spaces.messages.get params
        response.data
      when 'create_message'
        params = allowedParams request, ['parent', 'body', 'messageReplyOption', 'requestId']
        requireParams params, 'parent', 'body'
        { body, ...messageParams } = params
        messageParams.requestBody = body
        response = await @botChat.spaces.messages.create messageParams
        response.data
      when 'update_message'
        params = allowedParams request, ['name', 'body', 'updateMask']
        requireParams params, 'name', 'body'
        response = await @botChat.spaces.messages.patch
          name: params.name
          updateMask: params.updateMask ? 'text'
          requestBody: params.body
        response.data
      when 'send_direct_message'
        params = allowedParams request, ['user_id', 'body']
        requireParams params, 'user_id', 'body'
        dmSpace = await @botChat.spaces.findDirectMessage { name: params.user_id }
        spaceName = dmSpace?.data?.name
        throw new Error "No direct message space found for #{params.user_id}." unless spaceName
        response = await @botChat.spaces.messages.create
          parent: spaceName
          requestBody: params.body
        { ok: true, space: spaceName, message: response.data }
      when 'upload_media'
        params = allowedParams request, ['parent', 'file_path', 'filename', 'content_type']
        requireParams params, 'parent', 'file_path', 'filename'
        contentType = params.content_type ? 'image/jpeg'
        unless contentType.toLowerCase().startsWith 'image/'
          throw new TypeError 'Only image files can be uploaded.'
        unless @fs.existsSync params.file_path
          throw new Error "Image file does not exist: #{params.file_path}"
        uploadParams =
          parent: params.parent
          requestBody: filename: params.filename
          media:
            mimeType: contentType
            body: @fs.createReadStream(params.file_path)
        response = await @botChat.media.upload uploadParams,
          retry: true
          retryConfig: retry: 5
        unless response.data?.attachmentDataRef
          throw new Error 'Google Chat did not return an uploaded image reference.'
        response.data
      when 'download_media'
        params = allowedParams request, ['resource_name', 'drive_file_id', 'file_path']
        requireParams params, 'file_path'
        hasChatResource = Boolean params.resource_name
        hasDriveFile = Boolean params.drive_file_id
        if hasChatResource is hasDriveFile
          throw new TypeError 'Provide exactly one Chat resource name or Drive file ID.'

        filePath = tempFilePath params.file_path, @tempDirectory
        if hasChatResource
          resourceName = encodeURIComponent(params.resource_name).replace(/%2F/gi, '/')
          url = "https://chat.googleapis.com/v1/media/#{resourceName}?alt=media"
        else
          driveFileId = encodeURIComponent params.drive_file_id
          url = "https://www.googleapis.com/drive/v3/files/#{driveFileId}?alt=media&supportsAllDrives=true"
        await @_downloadImage url, filePath
      else
        throw new TypeError 'Unsupported operation.'

  _downloadImage: (url, filePath) ->
    requestOptions =
      url: url
      responseType: 'stream'
      timeout: 60_000
    response = await @userAuth.request requestOptions

    contentType = String(headerValue(response.headers, 'content-type') ? '')
      .split(';', 1)[0]
      .trim()
      .toLowerCase()
    unless contentType.startsWith 'image/'
      response.data.destroy?()
      throw new TypeError 'Google returned a non-image attachment.'

    totalBytes = 0
    limiter = new Transform
      transform: (chunk, encoding, callback) ->
        totalBytes += chunk.length
        if totalBytes > MAX_IMAGE_BYTES
          callback new RangeError "An image attachment exceeds Google Chat's 200 MB limit."
        else
          callback null, chunk

    try
      await pipeline response.data, limiter, @fs.createWriteStream(filePath)
      if totalBytes is 0
        throw new Error 'Google returned an empty image attachment.'
      expectedBytes = Number headerValue(response.headers, 'content-length')
      contentEncoding = String(headerValue(response.headers, 'content-encoding') ? 'identity').toLowerCase()
      if expectedBytes and contentEncoding is 'identity' and totalBytes isnt expectedBytes
        throw new Error "Downloaded #{totalBytes} of #{expectedBytes} image bytes."
    catch error
      try
        await @fs.promises.unlink filePath
      catch cleanupError
        if cleanupError.code isnt 'ENOENT'
          throw new AggregateError [error, cleanupError], 'Image download failed and its partial file could not be removed.'
      throw error

    { file_path: filePath, content_type: contentType, size: totalBytes }

module.exports = {
  BOT_SCOPES
  GoogleChatAdapter
  USER_SCOPES
  createOAuthClient
  loadGoogleCredentials
  normalizeOAuthCredentials
  normalizeTokenCredentials
}
