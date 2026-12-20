{ deepStrictEqual, ok, strictEqual } = require 'node:assert'
{ test } = require 'node:test'
{ PassThrough } = require 'node:stream'
{
  formatKeptMessageText
  handleCleanseRequest
  serializeMessage
} = require '../../src/coffee/cleanse_server'

makeMockResponse = ->
  chunks = []
  res = new PassThrough()
  res.statusCode = null
  res.headers = {}
  res.writeHead = (code, headers) ->
    res.statusCode = code
    res.headers = headers ? {}
  origEnd = res.end.bind(res)
  res.end = (data) ->
    chunks.push(Buffer.from(data)) if data
    origEnd()
  res.bodyText = -> Buffer.concat(chunks).toString('utf8')
  res

test 'serializeMessage extracts sender, text, and image preview URLs', ->
  serialized = serializeMessage
    name: 'spaces/AAQAZRUbksc/messages/123'
    createTime: '2026-12-01T10:00:00Z'
    sender: displayName: 'Arpith Rajeev'
    text: 'crazyy'
    attachment: [
      {
        name: 'spaces/AAQAZRUbksc/messages/123/attachments/1'
        contentName: 'meme.png'
        contentType: 'image/png'
        attachmentDataRef: resourceName: 'media/abc/meme.png'
      }
    ]
  strictEqual serialized.senderName, 'Arpith Rajeev'
  strictEqual serialized.text, 'crazyy'
  strictEqual serialized.attachments.length, 1
  strictEqual serialized.attachments[0].isImage, true
  strictEqual serialized.attachments[0].previewUrl, '/api/cleanse/media?resource_name=media%2Fabc%2Fmeme.png'

test 'formatKeptMessageText preserves Tarkin clips and attributes regular messages', ->
  tarkinText = formatKeptMessageText
    senderName: 'Tarkin Gupta'
    text: '_"hello"_\n- Daksh, 01 Dec 2026'
    createTime: '2026-12-01T10:00:00Z'
  strictEqual tarkinText, '_"hello"_\n- Daksh, 01 Dec 2026'

  userText = formatKeptMessageText
    senderName: 'Flying Geek'
    text: 'bruh'
    createTime: '2026-12-01T10:00:00Z'
  ok userText.startsWith('_bruh_\n- Flying Geek, ')

test 'handleCleanseRequest serves /cleanse and /cleanse-bg.jpg', ->
  resHtml = makeMockResponse()
  handledHtml = await handleCleanseRequest { method: 'GET', url: '/cleanse' }, resHtml, {}
  strictEqual handledHtml, true
  strictEqual resHtml.statusCode, 200
  ok resHtml.bodyText().includes('Highlights Cleanse')

  resImg = makeMockResponse()
  handledImg = await handleCleanseRequest { method: 'GET', url: '/cleanse-bg.jpg' }, resImg, {}
  strictEqual handledImg, true
  strictEqual resImg.statusCode, 200
