fsp = require 'node:fs/promises'
path = require 'node:path'
{ URL } = require 'node:url'
{
  acceptFriendChallenge
  acceptStockBet
  cancelFriendChallenge
  cancelStockBet
  createFriendChallenge
  createStockBet
  getRpsChallenge
  getSocialCreditLeaderboard
  playSocialCreditMinigame
  resetSocialCreditState
  settleStockBet
  submitRpsMove
} = require './social_credit'
{ finishArcadeSession, getArcadeSession } = require './arcade_games'
{ getVersusMatchView, submitVersusAction } = require './versus_games'
{ getPartyMatchView, submitPartyAction } = require './party_games'

PUBLIC_DIR = path.resolve __dirname, '..', '..', 'public'
SOURCE_SPACE = process.env.SOURCE_SPACE ? 'spaces/AAQAwjqNQNY'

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

handleSocialCreditRequest = (request, response, stateFile, api = null) ->
  url = new URL request.url, 'http://localhost'
  pathname = url.pathname

  if request.method is 'GET' and pathname is '/arcade2d.js'
    try
      data = await fsp.readFile path.join(PUBLIC_DIR, 'arcade2d.js')
      response.writeHead 200,
        'Content-Type': 'application/javascript; charset=utf-8'
        'Cache-Control': 'no-cache'
      response.end data
    catch error
      response.writeHead 404, 'Content-Type': 'text/plain'
      response.end 'Not found\n'
    return true

  if request.method is 'GET' and /^\/party\/[^/]+$/.test pathname
    await sendHtml response, path.join(PUBLIC_DIR, 'party.html')
    return true

  if request.method is 'GET' and m = pathname.match /^\/api\/party\/([^/]+)$/
    role = url.searchParams.get('role') ? 'spectator'
    token = url.searchParams.get('token') ? null
    view = getPartyMatchView decodeURIComponent(m[1]), role, undefined, stateFile, Date.now(), token
    unless view
      sendJson response, 404, { error: '3-player match not found or expired.' }
      return true
    sendJson response, 200, view
    return true

  if request.method is 'POST' and m = pathname.match /^\/api\/party\/([^/]+)\/action$/
    try
      payload = await readJsonBody request
      res = submitPartyAction decodeURIComponent(m[1]), payload?.role, payload, undefined, stateFile
      if res.settledNow and api and res.match?.result
        r = res.match.result
        msgText =
          if not r.winnerNames or r.winnerNames.length is 0
            "#{res.match.emoji} 🎉 **3P #{res.match.gameName}** TIE! #{r.summary} (0 Social Credit changed)"
          else
            "#{res.match.emoji} 🎉 **3P #{res.match.gameName}**: #{r.summary} — 🏆 #{r.winnerNames.join(' & ')} won +#{r.payout} Social Credit!"
        await api.request('create_message', { parent: SOURCE_SPACE, body: { text: msgText } }).catch -> null
      sendJson response, 200, { ok: true, view: res.view }
    catch error
      sendJson response, 400, { error: error.message }
    return true

  if request.method is 'GET' and /^\/versus\/[^/]+$/.test pathname
    await sendHtml response, path.join(PUBLIC_DIR, 'versus.html')
    return true

  if request.method is 'GET' and m = pathname.match /^\/api\/versus\/([^/]+)$/
    role = url.searchParams.get('role') ? 'spectator'
    token = url.searchParams.get('token') ? null
    view = getVersusMatchView decodeURIComponent(m[1]), role, undefined, stateFile, Date.now(), token
    unless view
      sendJson response, 404, { error: '1v1 match not found or expired.' }
      return true
    sendJson response, 200, view
    return true

  if request.method is 'POST' and m = pathname.match /^\/api\/versus\/([^/]+)\/action$/
    try
      payload = await readJsonBody request
      res = submitVersusAction decodeURIComponent(m[1]), payload?.role, payload, undefined, stateFile
      if res.settledNow and api and res.match?.result
        r = res.match.result
        msgText =
          if r.winnerRole is 'tie'
            "#{res.match.emoji} ⚔️ **1v1 #{res.match.gameName}** TIE! #{r.summary} (0 Social Credit changed)"
          else
            wMention = if String(r.winnerId ? '').startsWith('users/') then "<#{r.winnerId}>" else r.winnerName
            "#{res.match.emoji} ⚔️ **1v1 #{res.match.gameName}**: #{r.summary} — #{wMention} won +#{r.wager} Social Credit! (Total: #{r.winnerScore})"
        await api.request('create_message', { parent: SOURCE_SPACE, body: { text: msgText } }).catch -> null
      sendJson response, 200, { ok: true, view: res.view }
    catch error
      sendJson response, 400, { error: error.message }
    return true

  if request.method is 'GET' and /^\/play\/[^/]+$/.test pathname
    await sendHtml response, path.join(PUBLIC_DIR, 'play.html')
    return true

  if request.method is 'GET' and m = pathname.match /^\/api\/play\/([^/]+)$/
    session = getArcadeSession decodeURIComponent(m[1])
    unless session
      sendJson response, 404, { error: 'Game session not found or expired.' }
      return true
    sendJson response, 200, session
    return true

  if request.method is 'POST' and m = pathname.match /^\/api\/play\/([^/]+)\/finish$/
    try
      payload = await readJsonBody request
      result = finishArcadeSession decodeURIComponent(m[1]), payload, undefined, stateFile
      if api
        sign = if result.delta > 0 then '+' else ''
        mention = if result.session.userId.startsWith('users/') then "<#{result.session.userId}>" else result.session.displayName
        msgText = "#{result.session.emoji} #{mention} finished **#{result.session.gameName}**: #{result.summary} (#{sign}#{result.delta} Social Credit • Total: #{result.newScore})"
        await api.request('create_message', { parent: SOURCE_SPACE, body: { text: msgText } }).catch -> null
      sendJson response, 200, { ok: true, delta: result.delta, newScore: result.newScore, summary: result.summary }
    catch error
      sendJson response, 400, { error: error.message }
    return true

  if request.method is 'GET' and /^\/rps\/[^/]+$/.test pathname
    await sendHtml response, path.join(PUBLIC_DIR, 'rps.html')
    return true

  if request.method is 'GET' and m = pathname.match /^\/api\/rps\/([^/]+)$/
    match = getRpsChallenge decodeURIComponent(m[1]), stateFile
    unless match
      sendJson response, 404, { error: 'RPS match not found or already finished.' }
      return true
    sendJson response, 200, match
    return true

  if request.method is 'POST' and m = pathname.match /^\/api\/rps\/([^/]+)\/move$/
    try
      payload = await readJsonBody request
      result = submitRpsMove decodeURIComponent(m[1]), payload?.userId, payload?.move, stateFile
      if result.resolved and api
        msgText =
          if result.tie
            "✂️ Tie! #{result.challengerName} and #{result.opponentName} both picked #{result.cMove} — 0 Social Credit changed."
          else
            "✂️ #{result.challengerName} (#{result.cMove}) vs #{result.opponentName} (#{result.oMove})! #{result.winnerName} won +#{result.wager} Social Credit! (Total: #{result.winnerScore})"
        await api.request('create_message', { parent: SOURCE_SPACE, body: { text: msgText } }).catch -> null
      sendJson response, 200, { ok: true, result }
    catch error
      sendJson response, 400, { error: error.message }
    return true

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

  if request.method is 'POST' and pathname is '/api/social-credit/challenge'
    try
      payload = await readJsonBody request
      challenge = createFriendChallenge payload, stateFile
      sendJson response, 200, { ok: true, challenge }
    catch error
      sendJson response, 400, { error: error.message }
    return true

  if request.method is 'POST' and pathname is '/api/social-credit/challenge/accept'
    try
      payload = await readJsonBody request
      result = acceptFriendChallenge payload?.challengeId, Math.random, stateFile
      sendJson response, 200, { ok: true, result }
    catch error
      sendJson response, 400, { error: error.message }
    return true

  if request.method is 'POST' and pathname is '/api/social-credit/challenge/cancel'
    try
      payload = await readJsonBody request
      removed = cancelFriendChallenge payload?.challengeId, stateFile
      sendJson response, 200, { ok: true, removed }
    catch error
      sendJson response, 400, { error: error.message }
    return true

  if request.method is 'POST' and pathname is '/api/social-credit/stock-bet'
    try
      payload = await readJsonBody request
      stockBet = await createStockBet payload, fetch, stateFile
      sendJson response, 200, { ok: true, stockBet }
    catch error
      sendJson response, 400, { error: error.message }
    return true

  if request.method is 'POST' and pathname is '/api/social-credit/stock-bet/accept'
    try
      payload = await readJsonBody request
      stockBet = await acceptStockBet payload?.betId, fetch, stateFile
      sendJson response, 200, { ok: true, stockBet }
    catch error
      sendJson response, 400, { error: error.message }
    return true

  if request.method is 'POST' and pathname is '/api/social-credit/stock-bet/settle'
    try
      payload = await readJsonBody request
      result = await settleStockBet payload?.betId, fetch, stateFile
      sendJson response, 200, { ok: true, result }
    catch error
      sendJson response, 400, { error: error.message }
    return true

  if request.method is 'POST' and pathname is '/api/social-credit/stock-bet/cancel'
    try
      payload = await readJsonBody request
      removed = cancelStockBet payload?.betId, stateFile
      sendJson response, 200, { ok: true, removed }
    catch error
      sendJson response, 400, { error: error.message }
    return true

  if request.method is 'POST' and pathname is '/api/social-credit/reset'
    resetSocialCreditState stateFile
    sendJson response, 200, { ok: true }
    return true

  false

module.exports = { handleSocialCreditRequest }
