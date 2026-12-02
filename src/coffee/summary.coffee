SUMMARY_INSTRUCTIONS = """
You are a summariser bot, summarise what happened in these messages
like you are a 1950s Journalist and are writing in a Newspaper,
make it sound as serious as possible while discussing the least
serious parts, be short and sweet, refer to everyone by their username.

Do not invent events or details.
Preserve the actual meaning of the conversation.
"""

buildSummaryInput = (messages) ->
  conversation = []
  for message in messages ? []
    text = String(message.text ? '').trim()
    continue unless text
    username = message.sender?.displayName ? 'Unknown'
    conversation.push "#{username}: #{text}"
  conversation.slice(-30).join '\n'

generateSummary = (client, model, conversation) ->
  throw new TypeError('An OpenAI Responses client is required.') unless client?.responses?.create
  response = await client.responses.create
    model: model
    instructions: SUMMARY_INSTRUCTIONS
    input: conversation
  result = String(response?.output_text ? '').trim()
  throw new Error('The summary response was empty.') unless result
  result

formatSummaryMessage = (summary) ->
  text = String(summary ? '').trim()
  throw new TypeError('A summary is required.') unless text
  "📰 EHM AKSHUALLY - LATEST REPORT\n\n#{text}"

module.exports = {
  SUMMARY_INSTRUCTIONS
  buildSummaryInput
  formatSummaryMessage
  generateSummary
}
