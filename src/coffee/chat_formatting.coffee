MEMBER_NAME_TO_USER_ID =
  'eshant sonhar': 'users/106475513799107614379'
  eshant: 'users/106475513799107614379'
  'arpith rajeev': 'users/117783847086614296267'
  arpith: 'users/117783847086614296267'
  'daksh saksena': 'users/108674968642475738151'
  daksh: 'users/108674968642475738151'
  'flying geek': 'users/111710115907275336708'
  'aarush rajesh': 'users/108231325290639098422'
  aarush: 'users/108231325290639098422'
  'advaith sanoop': 'users/102867590603828823534'
  advaith: 'users/102867590603828823534'
  'soham majumder': 'users/113292712703934446865'
  soham: 'users/113292712703934446865'
  'pratyush brahmachari': 'users/110441734986992103236'
  pratyush: 'users/110441734986992103236'
  'shally gupta': 'users/106960177633224314596'
  shally: 'users/106960177633224314596'
  'ayush mehrotra': 'users/118397439127186570510'
  ayush: 'users/118397439127186570510'

PING_NAMES = Object.keys(MEMBER_NAME_TO_USER_ID).sort (left, right) -> right.length - left.length
PING_PATTERN = new RegExp("@(#{PING_NAMES.map((name) -> name.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')).join('|')})\\b", 'gi')

formatPings = (text) ->
  return text unless text
  String(text).replace PING_PATTERN, (match, name) ->
    "<#{MEMBER_NAME_TO_USER_ID[name.toLowerCase()]}>"

module.exports = { MEMBER_NAME_TO_USER_ID, formatPings }
