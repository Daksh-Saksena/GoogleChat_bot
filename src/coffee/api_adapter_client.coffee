class ApiAdapterClient
  constructor: (options = {}) ->
    @adapter = options.adapter
    @adapterFactory = options.adapterFactory
    @adapterOptions = Object.assign {}, options
    delete @adapterOptions.adapter
    delete @adapterOptions.adapterFactory

  request: (operation, params = {}) ->
    @getAdapter().dispatch Object.assign {}, params, { operation }

  getAdapter: ->
    return @adapter if @adapter
    if @adapterFactory
      @adapter = @adapterFactory()
    else
      { GoogleChatAdapter } = require './google_chat_adapter'
      @adapter = new GoogleChatAdapter @adapterOptions
    @adapter

  close: ->
    @adapter?.close?()

module.exports = { ApiAdapterClient }
