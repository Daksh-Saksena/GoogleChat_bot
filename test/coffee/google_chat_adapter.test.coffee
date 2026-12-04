{ deepStrictEqual, rejects, strictEqual, throws } = require 'node:assert'
fs = require 'node:fs/promises'
os = require 'node:os'
path = require 'node:path'
{ Readable } = require 'node:stream'
{ test } = require 'node:test'
{
  BOT_SCOPES
  GoogleChatAdapter
  USER_SCOPES
  createOAuthClient
  loadGoogleCredentials
  normalizeOAuthCredentials
  normalizeTokenCredentials
} = require '../../src/coffee/google_chat_adapter'

makeAdapter = (options = {}) ->
  userCalls = []
  botCalls = []
  userChat =
    spaces:
      messages:
        list: (params) ->
          userCalls.push { operation: 'list', params }
          Promise.resolve data: { messages: [{ name: 'spaces/a/messages/1' }] }
        get: (params) ->
          userCalls.push { operation: 'get', params }
          Promise.resolve data: { name: params.name }
  botChat =
    spaces:
      messages:
        create: (params) ->
          botCalls.push { operation: 'create', params }
          Promise.resolve data: { name: 'spaces/a/messages/created' }
    media:
      upload: (params, retryOptions) ->
        botCalls.push { operation: 'upload', params, retryOptions }
        Promise.resolve data: { attachmentDataRef: { resourceName: 'upload/ref' } }
  adapter = new GoogleChatAdapter Object.assign({
    userAuth: {}
    botAuth: {}
    userChat
    botChat
  }, options)
  { adapter, userCalls, botCalls }

test 'loads valid credentials from environment and falls back to the token file', (t) ->
  directory = await fs.mkdtemp path.join(os.tmpdir(), 'gcbot-auth-')
  t.after -> fs.rm directory, recursive: true, force: true
  tokenPath = path.join directory, 'token.json'
  credentials = { client_id: 'id', client_secret: 'secret', refresh_token: 'refresh' }
  await fs.writeFile tokenPath, JSON.stringify(credentials)

  fromEnvironment = loadGoogleCredentials tokenPath, 'USER_TOKEN',
    { USER_TOKEN: JSON.stringify(credentials) }
  fromFile = loadGoogleCredentials tokenPath, 'USER_TOKEN',
    { USER_TOKEN: 'not-json' }

  deepStrictEqual fromEnvironment, credentials
  deepStrictEqual fromFile, credentials
  strictEqual USER_SCOPES.length, 3
  strictEqual BOT_SCOPES.length, 2

test 'rejects unavailable credentials with a useful error', ->
  throws ->
    loadGoogleCredentials 'missing-token.json', 'USER_TOKEN', {}
  , /Neither USER_TOKEN nor missing-token\.json was found/

test 'creates Google OAuth clients from the configured user token', ->
  calls = []
  class FakeOAuth2
    constructor: (clientId, clientSecret) ->
      calls.push { clientId, clientSecret }
    setCredentials: (credentials) ->
      calls.push { credentials }
  token = { client_id: 'client', client_secret: 'secret', refresh_token: 'refresh' }
  fakeGoogle = auth: OAuth2: FakeOAuth2

  client = createOAuthClient fakeGoogle, 'token.json', 'USER_TOKEN',
    { USER_TOKEN: JSON.stringify(token) }

  deepStrictEqual calls,
    [
      { clientId: 'client', clientSecret: 'secret' }
      { credentials: { refresh_token: 'refresh' } }
    ]
  strictEqual client instanceof FakeOAuth2, true

test 'normalizes Google OAuth token fields from existing credential files', ->
  expiry = '2026-12-04T10:00:00Z'
  normalized = normalizeTokenCredentials
    token: 'access'
    refresh_token: 'refresh'
    token_type: 'Bearer'
    scopes: ['scope-a', 'scope-b']
    expiry: expiry

  deepStrictEqual normalized,
    access_token: 'access'
    refresh_token: 'refresh'
    token_type: 'Bearer'
    scope: 'scope-a scope-b'
    expiry_date: Date.parse(expiry)

test 'stores refreshable authorized-user credentials for runtime use', ->
  tokens = { access_token: 'access', refresh_token: 'refresh' }
  client = { client_id: 'client', client_secret: 'secret' }
  credentials = normalizeOAuthCredentials tokens, client

  strictEqual credentials.type, 'authorized_user'
  strictEqual credentials.client_id, 'client'
  strictEqual credentials.client_secret, 'secret'
  strictEqual credentials.token_uri, 'https://oauth2.googleapis.com/token'

test 'message operations use the correct Google Chat clients', ->
  { adapter, userCalls, botCalls } = makeAdapter()
  listed = await adapter.dispatch operation: 'list_messages', parent: 'spaces/a', pageSize: 10
  fetched = await adapter.dispatch operation: 'get_message', name: 'spaces/a/messages/1'
  created = await adapter.dispatch
    operation: 'create_message'
    parent: 'spaces/a'
    body: { text: 'hello' }
    requestId: 'request-1'

  strictEqual listed.messages.length, 1
  strictEqual fetched.name, 'spaces/a/messages/1'
  strictEqual created.name, 'spaces/a/messages/created'
  deepStrictEqual userCalls[0],
    operation: 'list'
    params: { parent: 'spaces/a', pageSize: 10 }
  deepStrictEqual botCalls[0],
    operation: 'create'
    params:
      parent: 'spaces/a'
      requestId: 'request-1'
      requestBody: { text: 'hello' }

test 'uploads image attachments with metadata and retries', ->
  { adapter, botCalls } = makeAdapter()
  uploaded = await adapter.dispatch
    operation: 'upload_media'
    parent: 'spaces/a'
    file_path: __filename
    filename: 'photo.png'
    content_type: 'image/png'

  strictEqual uploaded.attachmentDataRef.resourceName, 'upload/ref'
  strictEqual botCalls[0].params.parent, 'spaces/a'
  deepStrictEqual botCalls[0].params.requestBody, { filename: 'photo.png' }
  strictEqual botCalls[0].params.media.mimeType, 'image/png'
  deepStrictEqual botCalls[0].retryOptions, { retry: true, retryConfig: { retry: 5 } }

test 'downloads authenticated Chat and Drive images to temp files', (t) ->
  directory = await fs.mkdtemp path.join(os.tmpdir(), 'gcbot-media-')
  t.after -> fs.rm directory, recursive: true, force: true
  requests = []
  userAuth =
    request: (options) ->
      requests.push options
      Promise.resolve
        headers:
          'content-type': 'image/png'
          'content-length': '6'
        data: Readable.from [Buffer.from('image!')]
  { adapter } = makeAdapter { userAuth, tempDirectory: os.tmpdir() }

  chatFile = path.join directory, 'chat.png'
  driveFile = path.join directory, 'drive.png'
  chatResult = await adapter.dispatch
    operation: 'download_media'
    resource_name: 'spaces/a/attachments/image 1'
    file_path: chatFile
  driveResult = await adapter.dispatch
    operation: 'download_media'
    drive_file_id: 'drive/id'
    file_path: driveFile

  strictEqual chatResult.content_type, 'image/png'
  strictEqual chatResult.size, 6
  strictEqual await fs.readFile(chatFile, 'utf8'), 'image!'
  strictEqual driveResult.size, 6
  strictEqual requests[0].url, 'https://chat.googleapis.com/v1/media/spaces/a/attachments/image%201?alt=media'
  strictEqual requests[1].url, 'https://www.googleapis.com/drive/v3/files/drive%2Fid?alt=media&supportsAllDrives=true'
  strictEqual requests[0].responseType, 'stream'

test 'rejects invalid adapter requests and bad media sources', ->
  { adapter } = makeAdapter()
  await rejects adapter.dispatch(null), /JSON object/
  await rejects adapter.dispatch(operation: 'unknown'), /Unsupported operation/
  await rejects adapter.dispatch(operation: 'get_message', name: 'x', body: 'extra'), /Unsupported parameters/
  await rejects adapter.dispatch(operation: 'download_media', file_path: 'x'), /exactly one/
  await rejects adapter.dispatch(
    operation: 'download_media'
    drive_file_id: 'x'
    file_path: path.join(os.tmpdir(), '..', 'outside.png')
  ), /temp directory/
  await rejects adapter.dispatch(
    operation: 'upload_media'
    parent: 'spaces/a'
    file_path: __filename
    filename: 'not-image.txt'
    content_type: 'text/plain'
  ), /Only image/

test 'rejects non-image and empty media responses', (t) ->
  directory = await fs.mkdtemp path.join(os.tmpdir(), 'gcbot-invalid-media-')
  t.after -> fs.rm directory, recursive: true, force: true
  responseHeaders = { 'content-type': 'text/plain' }
  userAuth =
    request: -> Promise.resolve
      headers: responseHeaders
      data: Readable.from [Buffer.from('bad')]
  { adapter } = makeAdapter { userAuth }

  await rejects adapter.dispatch(
    operation: 'download_media'
    drive_file_id: 'x'
    file_path: path.join(directory, 'bad.png')
  ), /non-image/

  responseHeaders = { 'content-type': 'image/png' }
  userAuth.request = -> Promise.resolve
    headers: responseHeaders
    data: Readable.from []
  await rejects adapter.dispatch(
    operation: 'download_media'
    drive_file_id: 'x'
    file_path: path.join(directory, 'empty.png')
  ), /empty image/
