fsp = require 'node:fs/promises'
path = require 'node:path'
{ URL } = require 'node:url'
{ getSocialCreditLeaderboard } = require './social_credit'

PUBLIC_DIR = path.resolve __dirname, '..', '..', 'public'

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

  false

module.exports = { handleSocialCreditRequest }
