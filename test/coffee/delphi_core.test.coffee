{ deepStrictEqual, throws } = require 'node:assert'
{ test } = require 'node:test'
{ runDelphiCore } = require '../../src/coffee/delphi_core'

test 'Delphi helper splits at valid UTF-8 boundaries', ->
  response = runDelphiCore
    operation: 'splitClipText'
    text: 'a😊bc'
    maxBytes: 4

  deepStrictEqual response.chunks, ['a', '😊', 'bc']

test 'Delphi helper keeps paragraph boundaries when splitting', ->
  response = runDelphiCore
    operation: 'splitClipText'
    text: 'abc\n\ndef'
    maxBytes: 6

  deepStrictEqual response.chunks, ['abc\n\n', 'def']

test 'Delphi helper rejects byte limits too small for UTF-8', ->
  throws(
    -> runDelphiCore { operation: 'splitClipText', text: 'x', maxBytes: 3 }
    /at least 4/
  )

test 'Delphi helper distributes attachments and labels split clip bodies', ->
  attachments = [{ id: 'one' }, { id: 'two' }, { id: 'three' }]
  response = runDelphiCore
    operation: 'buildClipPostBodies'
    clipMessage: 'clip text'
    uploadedAttachments: attachments
    maxAttachments: 2

  deepStrictEqual response.bodies, [
    { text: 'Clip part 1/2\nclip text', attachment: attachments.slice(0, 2) }
    { text: 'Clip part 2/2\n', attachment: attachments.slice(2) }
  ]

test 'Delphi helper rejects a non-positive attachment limit', ->
  throws(
    ->
      runDelphiCore
        operation: 'buildClipPostBodies'
        clipMessage: 'clip'
        uploadedAttachments: []
        maxAttachments: 0
    /must be positive/
  )
