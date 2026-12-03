const zodiacSigns=[
  'Capricorn','Aquarius','Pisces','Aries','Taurus','Gemini',
  'Cancer','Leo','Virgo','Libra','Scorpio','Sagittarius','Capricorn',
]
const recognizedZodiacSigns=new Set(zodiacSigns)
const zodiacStartDays=[20,19,21,21,21,21,23,23,23,23,22,22]
const zodiacElements={
  Aries:'fire',
  Leo:'fire',
  Sagittarius:'fire',
  Taurus:'earth',
  Virgo:'earth',
  Capricorn:'earth',
  Gemini:'air',
  Libra:'air',
  Aquarius:'air',
  Cancer:'water',
  Scorpio:'water',
  Pisces:'water',
}
const elementPairingPoints={
  complementary:50,
  same:45,
  neutral:25,
  friction:15,
}

export function getZodiacSign(birthDate){
  if(typeof birthDate!=='string'||!/^\d{4}-\d{2}-\d{2}$/.test(birthDate))return null
  const [year,month,day]=birthDate.split('-').map(Number)
  const date=new Date(Date.UTC(year,month-1,day))
  if(!year||date.getUTCFullYear()!==year||date.getUTCMonth()!==month-1||date.getUTCDate()!==day)return null
  return zodiacSigns[month-1+(day>=zodiacStartDays[month-1]?1:0)]
}

function getPersonalitySet(profile){
  const labels=[
    ...(Array.isArray(profile.hangout_personality)?profile.hangout_personality:[]),
    ...(typeof profile.custom_hangout_personality==='string'
      ?profile.custom_hangout_personality.split(',')
      :[]),
  ]
  return new Set(labels
    .filter((label)=>typeof label==='string')
    .map((label)=>label.trim().toLowerCase())
    .filter(Boolean))
}

function getZodiacElementPairingPoints(firstSign,secondSign){
  const firstElement=zodiacElements[firstSign]
  const secondElement=zodiacElements[secondSign]
  if(!firstElement||!secondElement)return null
  if(firstElement===secondElement)return elementPairingPoints.same

  const pair=[firstElement,secondElement].sort().join(':')
  if(pair==='air:fire'||pair==='earth:water')return elementPairingPoints.complementary
  if(pair==='earth:fire'||pair==='air:water')return elementPairingPoints.neutral
  return elementPairingPoints.friction
}

export function calculateCompatibilityScore(viewer,candidate){
  const viewerSign=getZodiacSign(viewer.birth_date)
  const candidateSign=candidate.zodiac_sign
  if(!viewerSign||typeof candidateSign!=='string'||!recognizedZodiacSigns.has(candidateSign))return null

  const viewerPersonalities=getPersonalitySet(viewer)
  const candidatePersonalities=getPersonalitySet(candidate)
  const personalityUnion=new Set([...viewerPersonalities,...candidatePersonalities])
  const personalityMatches=[...viewerPersonalities].filter((label)=>candidatePersonalities.has(label)).length
  const personalitySimilarity=personalityUnion.size
    ?personalityMatches/personalityUnion.size
    :0
  const sharedPlaceIds=new Set(
    Array.isArray(candidate.shared_places)
      ?candidate.shared_places.map((place)=>place?.id).filter((id)=>typeof id==='string')
      :[],
  )
  const sharedPlaceScore=Math.min(sharedPlaceIds.size,2)/2
  const zodiacElementPoints=getZodiacElementPairingPoints(viewerSign,candidateSign)
  if(zodiacElementPoints===null)return null
  const intentionScore=viewer.dating_intention&&candidate.dating_intention
    &&viewer.dating_intention===candidate.dating_intention?1:0

  return Math.round(
    personalitySimilarity*45
    +intentionScore*15
    +sharedPlaceScore*10
    +zodiacElementPoints*(30/elementPairingPoints.complementary),
  )
}
