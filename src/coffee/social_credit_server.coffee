fsp = require 'node:fs/promises'
path = require 'node:path'
{ URL } = require 'node:url'
{
  getSocialCreditLeaderboard
  playSocialCreditMinigame
  resetSocialCreditState
} = require './social_credit'

PUBLIC_DIR = path.resolve __dirname, '..', '..', 'public'

readJsonBody = (request) ->
  new Promise (resolve, reject) ->
    chunks = []
    total = 0
    request.on 'data', (chunk) ->
      total += chunk.length
      if total > 100_000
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

sendJson = (response, statusCode, payload) ->
  response.writeHead statusCode,
    'Content-Type': 'application/json; charset=utf-8'
    'Cache-Control': 'no-store'
  response.end JSON.stringify(payload)

sendHtml = (response, filePath) ->
  try
    data = await fsp.readFile filePath
    response.writeHead 200,
      'Content-Type': 'text/html; charset=utf-8'
      'Cache-Control': 'no-cache'
    response.end data
  catch error
    response.writeHead 404, 'Content-Type': 'text/plain'
    response.end 'Not found\n'

handleSocialCreditRequest = (request, response, stateFile) ->
  url = new URL request.url, 'http://localhost'
  pathname = url.pathname

  if request.method is 'GET' and (pathname is '/social-credit' or pathname is '/social-credit/')
    await sendHtml response, path.join(PUBLIC_DIR, 'social_credit.html')
    return true

  if request.method is 'GET' and pathname is '/api/social-credit'
    data = getSocialCreditLeaderboard stateFile
    sendJson response, 200, data
    return true

  if request.method is 'POST' and pathname is '/api/social-credit/minigame'
    try
      payload = await readJsonBody request
      event = playSocialCreditMinigame payload, Math.random, stateFile
      sendJson response, 200, { ok: true, event }
    catch error
      status = if /Slow down/.test(error.message) then 429 else 400
      sendJson response, status, { error: error.message }
    return true

  if request.method is 'POST' and pathname is '/api/social-credit/reset'
    resetSocialCreditState stateFile
    sendJson response, 200, { ok: true }
    return true

  false

module.exports = { handleSocialCreditRequest }
