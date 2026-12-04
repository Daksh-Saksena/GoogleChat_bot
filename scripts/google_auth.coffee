fs = require 'node:fs/promises'
http = require 'node:http'
path = require 'node:path'
{ randomBytes } = require 'node:crypto'
{ google } = require 'googleapis'
{ normalizeOAuthCredentials } = require '../src/coffee/google_chat_adapter'

SCOPES =
  user: [
    'https://www.googleapis.com/auth/chat.messages.readonly'
    'https://www.googleapis.com/auth/chat.spaces.readonly'
    'https://www.googleapis.com/auth/drive.readonly'
  ]
  bot: [
    'https://www.googleapis.com/auth/chat.messages.create'
    'https://www.googleapis.com/auth/chat.spaces.readonly'
  ]

OUTPUTS =
  user: 'token.json'
  bot: 'bot_token.json'

run = ->
  kind = process.argv[2]
  unless Object.hasOwn(SCOPES, kind)
    throw new Error 'Choose an OAuth token type: user or bot.'

  credentials = JSON.parse await fs.readFile 'credentials.json', 'utf8'
  client = credentials.installed ? credentials.web
  unless client?.client_id and client?.client_secret
    throw new Error 'credentials.json must contain an installed or web OAuth client.'

  state = randomBytes(32).toString 'hex'
  server = http.createServer (request, response) ->
    url = new URL request.url, 'http://localhost'
    if url.pathname isnt '/oauth2callback'
      response.writeHead 404
      response.end 'Not found'
      return

    unless url.searchParams.get('state') is state
      response.writeHead 400, 'Content-Type': 'text/plain'
      response.end 'Authorization state did not match. You can close this tab.'
      server.close()
      console.error 'Google authorization state did not match.'
      process.exitCode = 1
      return

    error = url.searchParams.get 'error'
    if error
      response.writeHead 400, 'Content-Type': 'text/plain'
      response.end 'Google authorization was not completed. You can close this tab.'
      server.close()
      console.error "Google authorization failed: #{error}"
      process.exitCode = 1
      return

    code = url.searchParams.get 'code'
    unless code
      response.writeHead 400, 'Content-Type': 'text/plain'
      response.end 'Authorization code was missing. You can close this tab.'
      server.close()
      console.error 'Google authorization returned no code.'
      process.exitCode = 1
      return

    response.writeHead 200, 'Content-Type': 'text/plain'
    response.end 'Authorization complete. You can close this tab.'
    server.close()
    try
      { tokens } = await oauth.getToken code
      storedCredentials = normalizeOAuthCredentials tokens, client
      await fs.writeFile OUTPUTS[kind], JSON.stringify(storedCredentials, null, 2),
        encoding: 'utf8'
        mode: 0o600
      console.log "Saved Google #{kind} token to #{path.resolve(OUTPUTS[kind])}."
    catch tokenError
      console.error "Could not save Google #{kind} token: #{tokenError.message}"
      process.exitCode = 1

  await new Promise (resolve, reject) ->
    server.once 'error', reject
    server.listen 0, 'localhost', resolve

  address = server.address()
  redirectUri = "http://localhost:#{address.port}/oauth2callback"
  oauth = new google.auth.OAuth2 client.client_id, client.client_secret, redirectUri
  authUrl = oauth.generateAuthUrl
    access_type: 'offline'
    prompt: 'consent'
    state: state
    scope: SCOPES[kind]

  console.log 'Open this URL in a browser to authorize the bot:'
  console.log authUrl
  console.log 'Waiting for Google authorization...'

run().catch (error) ->
  console.error error.message
  process.exitCode = 1
