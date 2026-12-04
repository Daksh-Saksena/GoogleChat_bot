require('dotenv').config()
http = require 'node:http'
{ OpenAI } = require 'openai'
{ ApiAdapterClient } = require './api_adapter_client'
{ BotRuntime } = require './bot_runtime'

port = Number process.env.PORT ? 10000
api = new ApiAdapterClient()
client = new OpenAI apiKey: process.env.OPENAI_API_KEY
runtime = new BotRuntime { api, client }

server = http.createServer (request, response) ->
  if request.url is '/' or request.url is '/health'
    response.writeHead 200, 'Content-Type': 'text/plain'
    response.end 'Tarkin Gupta SummaryBot is running 24/7!\n'
  else
    response.writeHead 404, 'Content-Type': 'text/plain'
    response.end 'Not found\n'

stop = ->
  runtime.stop()
  api.close()
  server.close()

process.once 'SIGINT', stop
process.once 'SIGTERM', stop

startRuntime = ->
  runtime.run().catch (error) ->
    console.error "Bot runtime stopped: #{error.stack ? error.message}"
    stop()
    process.exitCode = 1

server.listen port, '0.0.0.0', ->
  console.log "Health check HTTP server listening on port #{port}..."
  setImmediate startRuntime
