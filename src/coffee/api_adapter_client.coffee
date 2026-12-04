{ GoogleChatAdapter } = require './google_chat_adapter'

class ApiAdapterClient
  constructor: (options = {}) ->
    @adapter = options.adapter ? new GoogleChatAdapter options

  request: (operation, params = {}) ->
    @adapter.dispatch Object.assign {}, params, { operation }

  close: ->
    @adapter.close?()

module.exports = { ApiAdapterClient }
